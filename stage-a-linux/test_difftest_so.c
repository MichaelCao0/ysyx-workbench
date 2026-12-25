// Standalone verification harness for nemu/build/riscv32-linux-nemu-so
// Verifies dlopen ABI, RV32I + RV32M + RV32A (lr.w/sc.w/amoadd.w) + RV32C (16-bit)
// + M->S->U privilege transitions + Sv32 MMU translation + delegated ecall trap
// + NO spontaneous async IRQ during difftest_exec(1) when mip.STIP=1 && SIE=1
// + explicit difftest_raise_intr for S-mode (direct & vectored) and M-mode (direct & vectored).
#include <assert.h>
#include <dlfcn.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>

enum { DIFFTEST_TO_DUT = 0, DIFFTEST_TO_REF = 1 };

typedef struct {
  uint32_t gpr[32];
  uint32_t pc;
} DiffCPUState;

typedef void (*fn_memcpy_t)(uint32_t addr, void *buf, size_t n, bool dir);
typedef void (*fn_regcpy_t)(void *dut, bool dir);
typedef void (*fn_exec_t)(uint64_t n);
typedef void (*fn_raise_intr_t)(uint32_t no);
typedef void (*fn_init_t)(int port);

static void check_eq(const char *name, uint32_t got, uint32_t exp) {
  if (got != exp) {
    fprintf(stderr, "FAIL %s: got 0x%08x, expected 0x%08x\n", name, got, exp);
    assert(got == exp);
  }
}

// Minimal RV32I/Zicsr encoders for self-documenting Phase 2 interrupt tests
static inline uint32_t rv_lui(uint32_t rd, uint32_t imm20) {
  return ((imm20 & 0xfffffu) << 12) | ((rd & 31u) << 7) | 0x37u;
}
static inline uint32_t rv_addi(uint32_t rd, uint32_t rs1, int32_t imm12) {
  return (((uint32_t)imm12 & 0xfffu) << 20) | ((rs1 & 31u) << 15) | (0u << 12) | ((rd & 31u) << 7) | 0x13u;
}
static inline uint32_t rv_ori(uint32_t rd, uint32_t rs1, int32_t imm12) {
  return (((uint32_t)imm12 & 0xfffu) << 20) | ((rs1 & 31u) << 15) | (6u << 12) | ((rd & 31u) << 7) | 0x13u;
}
static inline uint32_t rv_add(uint32_t rd, uint32_t rs1, uint32_t rs2) {
  return ((rs2 & 31u) << 20) | ((rs1 & 31u) << 15) | (0u << 12) | ((rd & 31u) << 7) | 0x33u;
}
static inline uint32_t rv_csrw(uint32_t csr, uint32_t rs1) {
  return ((csr & 0xfffu) << 20) | ((rs1 & 31u) << 15) | (1u << 12) | (0u << 7) | 0x73u;
}
static inline uint32_t rv_csrr(uint32_t rd, uint32_t csr) {
  return ((csr & 0xfffu) << 20) | (0u << 15) | (2u << 12) | ((rd & 31u) << 7) | 0x73u;
}

#define RV_NOP  0x00000013u
#define RV_MRET 0x30200073u

#define REG_ZERO 0u
#define REG_T0   5u
#define REG_S0   8u
#define REG_S1   9u
#define REG_A0   10u
#define REG_A1   11u
#define REG_S2   18u
#define REG_S3   19u
#define REG_S4   20u
#define REG_S5   21u
#define REG_S6   22u
#define REG_S7   23u
#define REG_S8   24u
#define REG_S9   25u

#define CSR_SSTATUS 0x100u
#define CSR_STVEC   0x105u
#define CSR_SEPC    0x141u
#define CSR_SCAUSE  0x142u
#define CSR_MSTATUS 0x300u
#define CSR_MIDELEG 0x303u
#define CSR_MIE     0x304u
#define CSR_MTVEC   0x305u
#define CSR_MEPC    0x341u
#define CSR_MCAUSE  0x342u
#define CSR_MIP     0x344u

int main(int argc, char **argv) {
  const char *so_path = (argc > 1) ? argv[1] : "../nemu/build/riscv32-linux-nemu-so";
  void *handle = dlopen(so_path, RTLD_LAZY);
  if (!handle) {
    fprintf(stderr, "dlopen(%s) failed: %s\n", so_path, dlerror());
    return 1;
  }

  fn_init_t difftest_init = (fn_init_t)dlsym(handle, "difftest_init");
  fn_memcpy_t difftest_memcpy = (fn_memcpy_t)dlsym(handle, "difftest_memcpy");
  fn_regcpy_t difftest_regcpy = (fn_regcpy_t)dlsym(handle, "difftest_regcpy");
  fn_exec_t difftest_exec = (fn_exec_t)dlsym(handle, "difftest_exec");
  fn_raise_intr_t difftest_raise_intr = (fn_raise_intr_t)dlsym(handle, "difftest_raise_intr");
  assert(difftest_init && difftest_memcpy && difftest_regcpy && difftest_exec && difftest_raise_intr);

  // =========================================================================
  // Phase 1: RV32IMAC + Sv32 MMU + M->U mret + delegated S-mode ECALL_U trap
  // =========================================================================
  difftest_init(0);

  // Halfword stream at 0x8000_0000 testing 16-bit RVC alongside 32-bit RV32IMA & Sv32:
  //   +0x00: c.li a0, 10               -> a0 = 10
  //   +0x02: c.addi a0, 5              -> a0 = 15
  //   +0x04: mul a1, a0, a0            -> a1 = 225
  //   +0x08: lui t0, 0x80010           -> t0 = 0x8001_0000
  //   +0x0c: sw a1, 0(t0)              -> mem[0x8001_0000] = 225
  //   +0x10: lr.w a2, (t0)             -> a2 = 225, reserve 0x8001_0000
  //   +0x14: addi a3, a2, 100          -> a3 = 325
  //   +0x18: sc.w a4, a3, (t0)         -> mem = 325, a4 = 0 (success)
  //   +0x1c: amoadd.w a5, a0, (t0)     -> a5 = 325, mem = 340
  //   +0x20..+0x34: satp = Sv32(root=0x8002_0000); sfence.vma
  //   +0x38..+0x3c: medeleg = 0x100 (delegate EXC_ECALL_U to S-mode)
  //   +0x40..+0x48: stvec = 0x8040_0068 (S-mode U=0 alias of +0x68)
  //   +0x4c..+0x54: mepc  = 0x8000_005c (U-mode entry, U=1 superpage)
  //   +0x58:        mret (MPP=U -> enter U-mode with Sv32 active)
  //   +0x5c..+0x60: lw a6, 0(0x4001_0000) -> reads PA 0x8001_0000 (340) via Sv32 alias
  //   +0x64:        ecall -> delegated to S-mode handler at VA 0x8040_0068
  //   +0x68:        csrr a7, scause -> 8 (EXC_ECALL_U)
  //   +0x6c:        nop
  uint16_t code_hw[] = {
    0x4529,                         // +0x00: c.li a0, 10
    0x0515,                         // +0x02: c.addi a0, 5
    0x05b3, 0x02a5,                 // +0x04: mul a1, a0, a0
    0x02b7, 0x8001,                 // +0x08: lui t0, 0x80010
    0xa023, 0x00b2,                 // +0x0c: sw a1, 0(t0)
    0xa62f, 0x1002,                 // +0x10: lr.w a2, (t0)
    0x0693, 0x0646,                 // +0x14: addi a3, a2, 100
    0xa72f, 0x18d2,                 // +0x18: sc.w a4, a3, (t0)
    0xa7af, 0x00a2,                 // +0x1c: amoadd.w a5, a0, (t0)
    0x0337, 0x8002,                 // +0x20: lui t1, 0x80020
    0x5313, 0x00c3,                 // +0x24: srli t1, t1, 12
    0x03b7, 0x8000,                 // +0x28: lui t2, 0x80000
    0x6333, 0x0073,                 // +0x2c: or t1, t1, t2
    0x1073, 0x1803,                 // +0x30: csrw satp, t1
    0x0073, 0x1200,                 // +0x34: sfence.vma
    0x0313, 0x1000,                 // +0x38: addi t1, x0, 0x100 (ECALL_U bit 8)
    0x1073, 0x3023,                 // +0x3c: csrw medeleg, t1
    0x0337, 0x8040,                 // +0x40: lui t1, 0x80400 (S-mode U=0 alias of 0x80000000)
    0x0313, 0x0683,                 // +0x44: addi t1, t1, 0x68 -> 0x80400068 (S-mode trap handler)
    0x1073, 0x1053,                 // +0x48: csrw stvec, t1
    0x0317, 0x0000,                 // +0x4c: auipc t1, 0 (0x8000004c)
    0x0313, 0x0103,                 // +0x50: addi t1, t1, 0x10 -> 0x8000005c (U-mode code)
    0x1073, 0x3413,                 // +0x54: csrw mepc, t1
    0x0073, 0x3020,                 // +0x58: mret (MPP=0 -> U-mode with Sv32 active!)
    0x0337, 0x4001,                 // +0x5c: lui t1, 0x40010
    0x2803, 0x0003,                 // +0x60: lw a6(x16), 0(t1) -> must read 340 via Sv32!
    0x0073, 0x0000,                 // +0x64: ecall -> delegated to S-mode @ 0x80400068!
    0x28f3, 0x1420,                 // +0x68: csrr a7(x17), scause -> must be 8 (EXC_ECALL_U)!
    0x0013, 0x0000,                 // +0x6c: nop
  };

  difftest_memcpy(0x80000000u, code_hw, sizeof(code_hw), DIFFTEST_TO_REF);

  // Sv32 root page table at 0x8002_0000:
  //   VA 0x8000_0000 (VPN1=0x200) -> PA 0x8000_0000 (U=1, RWXAD) U-mode code
  //   VA 0x8040_0000 (VPN1=0x201) -> PA 0x8000_0000 (U=0, RWXAD) S-mode handler
  //   VA 0x4000_0000 (VPN1=0x100) -> PA 0x8000_0000 (U=1, RWAD)  U-mode aliased data
  uint32_t pte_u_code = (0x80000u << 10) | 0xdfu;
  uint32_t pte_s_code = (0x80000u << 10) | 0xcfu;
  uint32_t pte_u_data = (0x80000u << 10) | 0xd7u;
  difftest_memcpy(0x80020000u + 0x200u * 4u, &pte_u_code, 4, DIFFTEST_TO_REF);
  difftest_memcpy(0x80020000u + 0x201u * 4u, &pte_s_code, 4, DIFFTEST_TO_REF);
  difftest_memcpy(0x80020000u + 0x100u * 4u, &pte_u_data, 4, DIFFTEST_TO_REF);

  // Step 28 instructions through RVC + RV32M + RV32A + Sv32 U-mode + delegated S-mode ecall + csrr scause
  difftest_exec(28);

  DiffCPUState st;
  memset(&st, 0, sizeof(st));
  difftest_regcpy(&st, DIFFTEST_TO_DUT);

  check_eq("a0 (RVC c.li + c.addi)", st.gpr[10], 15u);
  check_eq("a1 (RV32M mul)", st.gpr[11], 225u);
  check_eq("a2 (RV32A lr.w)", st.gpr[12], 225u);
  check_eq("a3 (addi)", st.gpr[13], 325u);
  check_eq("a4 (RV32A sc.w success)", st.gpr[14], 0u);
  check_eq("a5 (RV32A amoadd.w old)", st.gpr[15], 325u);
  check_eq("a6 (Sv32 U-mode aliased VA 0x40010000)", st.gpr[16], 340u);
  check_eq("a7 (S-mode delegated scause == ECALL_U)", st.gpr[17], 8u);
  check_eq("pc (post-handler)", st.pc, 0x8040006cu);

  uint32_t mem_val = 0;
  difftest_memcpy(0x80010000u, &mem_val, 4, DIFFTEST_TO_DUT);
  check_eq("mem[0x80010000]", mem_val, 340u);

  // =========================================================================
  // Phase 2: DiffTest REF IRQ contract
  //   (a) difftest_exec(1) MUST NOT spontaneously fire async IRQ when mip.STIP=1 && SIE=1
  //   (b) difftest_raise_intr(IRQ_S_TIMER) -> delegated S-mode DIRECT vector (stvec=0x80002000)
  //   (c) difftest_raise_intr(IRQ_S_EXT)   -> delegated S-mode VECTORED (stvec=0x80003001 -> +0x24)
  //   (d) difftest_raise_intr(IRQ_M_TIMER) -> M-mode DIRECT vector (mtvec=0x80004000)
  //   (e) difftest_raise_intr(IRQ_M_EXT)   -> M-mode VECTORED (mtvec=0x80005001 -> +0x2c)
  // =========================================================================
  difftest_init(0);
  memset(&st, 0, sizeof(st));
  st.pc = 0x80000000u;
  difftest_regcpy(&st, DIFFTEST_TO_REF);

  uint32_t setup_code[] = {
    rv_lui(REG_T0, 0x80004u),           // +0x00: t0 = 0x8000_4000
    rv_csrw(CSR_MTVEC, REG_T0),         // +0x04: mtvec = 0x8000_4000 (Direct)
    rv_lui(REG_T0, 0x80002u),           // +0x08: t0 = 0x8000_2000
    rv_csrw(CSR_STVEC, REG_T0),         // +0x0c: stvec = 0x8000_2000 (Direct)
    rv_addi(REG_T0, REG_ZERO, 0x222),   // +0x10: SSIP | STIP | SEIP
    rv_csrw(CSR_MIDELEG, REG_T0),       // +0x14: delegate S-mode IRQs
    rv_csrw(CSR_MIE, REG_T0),           // +0x18: enable SSIP | STIP | SEIP
    rv_addi(REG_T0, REG_ZERO, 0x20),    // +0x1c: MIP_STIP (bit 5)
    rv_csrw(CSR_MIP, REG_T0),           // +0x20: arm mip.STIP = 1
    rv_addi(REG_T0, REG_ZERO, 0x400),   // +0x24: 0x400
    rv_add(REG_T0, REG_T0, REG_T0),     // +0x28: 0x800 (MPP = PRIV_S)
    rv_ori(REG_T0, REG_T0, 0x82),       // +0x2c: 0x882 (MPP=S | MPIE=1 | SIE=1)
    rv_csrw(CSR_MSTATUS, REG_T0),       // +0x30: mstatus = 0x882
    rv_lui(REG_T0, 0x80000u),           // +0x34: 0x8000_0000
    rv_addi(REG_T0, REG_T0, 0x100),     // +0x38: 0x8000_0100 (S-mode payload)
    rv_csrw(CSR_MEPC, REG_T0),          // +0x3c: mepc = 0x8000_0100
    RV_MRET,                            // +0x40: enter S-mode with mip.STIP=1, mie.STIP=1, SIE=1, MIE=1
  };
  uint32_t smode_payload[] = {
    rv_addi(REG_A0, REG_ZERO, 0x42),    // 0x8000_0100: must execute without spontaneous IRQ!
    rv_addi(REG_A1, REG_ZERO, 0x43),    // 0x8000_0104: interrupted here by difftest_raise_intr
  };
  uint32_t s_direct_handler[] = {
    rv_csrr(REG_S0, CSR_SCAUSE),        // 0x8000_2000: scause == 0x8000_0005 (IRQ_S_TIMER)
    rv_csrr(REG_S1, CSR_SEPC),          // 0x8000_2004: sepc   == 0x8000_0104
    rv_csrr(REG_S2, CSR_SSTATUS),       // 0x8000_2008: SPP=1, SPIE=1, SIE=0
    rv_lui(REG_T0, 0x80003u),           // 0x8000_200c: 0x8000_3000
    rv_ori(REG_T0, REG_T0, 1),          // 0x8000_2010: 0x8000_3001 (Vectored S-mode)
    rv_csrw(CSR_STVEC, REG_T0),         // 0x8000_2014: stvec = 0x8000_3001
    RV_NOP,                             // 0x8000_2018: interrupted here by IRQ_S_EXT
  };
  uint32_t s_vec_sext_handler[] = {
    rv_csrr(REG_S3, CSR_SCAUSE),        // 0x8000_3024: scause == 0x8000_0009 (IRQ_S_EXT)
    rv_csrr(REG_S4, CSR_SEPC),          // 0x8000_3028: sepc   == 0x8000_2018
    RV_NOP,                             // 0x8000_302c: interrupted here by IRQ_M_TIMER
  };
  uint32_t m_direct_handler[] = {
    rv_csrr(REG_S5, CSR_MCAUSE),        // 0x8000_4000: mcause == 0x8000_0007 (IRQ_M_TIMER)
    rv_csrr(REG_S6, CSR_MEPC),          // 0x8000_4004: mepc   == 0x8000_302c
    rv_csrr(REG_S7, CSR_MSTATUS),       // 0x8000_4008: MPP=S(1), MPIE=1, MIE=0
    rv_lui(REG_T0, 0x80005u),           // 0x8000_400c: 0x8000_5000
    rv_ori(REG_T0, REG_T0, 1),          // 0x8000_4010: 0x8000_5001 (Vectored M-mode)
    rv_csrw(CSR_MTVEC, REG_T0),         // 0x8000_4014: mtvec = 0x8000_5001
    RV_NOP,                             // 0x8000_4018: interrupted here by IRQ_M_EXT
  };
  uint32_t m_vec_mext_handler[] = {
    rv_csrr(REG_S8, CSR_MCAUSE),        // 0x8000_502c: mcause == 0x8000_000b (IRQ_M_EXT)
    rv_csrr(REG_S9, CSR_MEPC),          // 0x8000_5030: mepc   == 0x8000_4018
  };

  difftest_memcpy(0x80000000u, setup_code, sizeof(setup_code), DIFFTEST_TO_REF);
  difftest_memcpy(0x80000100u, smode_payload, sizeof(smode_payload), DIFFTEST_TO_REF);
  difftest_memcpy(0x80002000u, s_direct_handler, sizeof(s_direct_handler), DIFFTEST_TO_REF);
  difftest_memcpy(0x80003024u, s_vec_sext_handler, sizeof(s_vec_sext_handler), DIFFTEST_TO_REF);
  difftest_memcpy(0x80004000u, m_direct_handler, sizeof(m_direct_handler), DIFFTEST_TO_REF);
  difftest_memcpy(0x8000502cu, m_vec_mext_handler, sizeof(m_vec_mext_handler), DIFFTEST_TO_REF);

  // Run M-mode setup -> mret into S-mode @ 0x8000_0100
  difftest_exec(17);
  difftest_regcpy(&st, DIFFTEST_TO_DUT);
  check_eq("pc (entered S-mode with mip.STIP=1 && SIE=1)", st.pc, 0x80000100u);

  // (a) Step 1 instruction: MUST NOT spontaneously fire IRQ_S_TIMER!
  difftest_exec(1);
  difftest_regcpy(&st, DIFFTEST_TO_DUT);
  check_eq("pc (no spontaneous IRQ on difftest_exec(1))", st.pc, 0x80000104u);
  check_eq("a0 (executed S-mode addi without spontaneous IRQ)", st.gpr[REG_A0], 0x42u);

  // (b) Explicit S-mode DIRECT IRQ (IRQ_S_TIMER = 0x8000_0005)
  difftest_raise_intr(0x80000005u);
  difftest_regcpy(&st, DIFFTEST_TO_DUT);
  check_eq("pc (S-mode direct IRQ_S_TIMER)", st.pc, 0x80002000u);
  difftest_exec(6);
  difftest_regcpy(&st, DIFFTEST_TO_DUT);
  check_eq("s0 (scause == IRQ_S_TIMER)", st.gpr[REG_S0], 0x80000005u);
  check_eq("s1 (sepc == 0x80000104)", st.gpr[REG_S1], 0x80000104u);
  check_eq("s2 (sstatus SPP=1 SPIE=1 SIE=0)", st.gpr[REG_S2] & 0x122u, 0x120u);
  check_eq("pc (post S-direct setup)", st.pc, 0x80002018u);

  // (c) Explicit S-mode VECTORED IRQ (IRQ_S_EXT = 0x8000_0009 -> 0x80003000 + 9*4 = 0x80003024)
  difftest_raise_intr(0x80000009u);
  difftest_regcpy(&st, DIFFTEST_TO_DUT);
  check_eq("pc (S-mode vectored IRQ_S_EXT)", st.pc, 0x80003024u);
  difftest_exec(2);
  difftest_regcpy(&st, DIFFTEST_TO_DUT);
  check_eq("s3 (scause == IRQ_S_EXT)", st.gpr[REG_S3], 0x80000009u);
  check_eq("s4 (sepc == 0x80002018)", st.gpr[REG_S4], 0x80002018u);
  check_eq("pc (post S-vectored)", st.pc, 0x8000302cu);

  // (d) Explicit M-mode DIRECT IRQ (IRQ_M_TIMER = 0x8000_0007, non-delegated)
  difftest_raise_intr(0x80000007u);
  difftest_regcpy(&st, DIFFTEST_TO_DUT);
  check_eq("pc (M-mode direct IRQ_M_TIMER)", st.pc, 0x80004000u);
  difftest_exec(6);
  difftest_regcpy(&st, DIFFTEST_TO_DUT);
  check_eq("s5 (mcause == IRQ_M_TIMER)", st.gpr[REG_S5], 0x80000007u);
  check_eq("s6 (mepc == 0x8000302c)", st.gpr[REG_S6], 0x8000302cu);
  check_eq("s7 (mstatus MPP=S MPIE=1 MIE=0)", st.gpr[REG_S7] & 0x1888u, 0x0880u);
  check_eq("pc (post M-direct setup)", st.pc, 0x80004018u);

  // (e) Explicit M-mode VECTORED IRQ (IRQ_M_EXT = 0x8000_000b -> 0x80005000 + 11*4 = 0x8000502c)
  difftest_raise_intr(0x8000000bu);
  difftest_regcpy(&st, DIFFTEST_TO_DUT);
  check_eq("pc (M-mode vectored IRQ_M_EXT)", st.pc, 0x8000502cu);
  difftest_exec(2);
  difftest_regcpy(&st, DIFFTEST_TO_DUT);
  check_eq("s8 (mcause == IRQ_M_EXT)", st.gpr[REG_S8], 0x8000000bu);
  check_eq("s9 (mepc == 0x80004018)", st.gpr[REG_S9], 0x80004018u);
  check_eq("pc (post M-vectored)", st.pc, 0x80005034u);

  printf("DIFFTEST_SO_VERIFY PASS: Phase1(RV32IMAC+Sv32+ECALL_U) & Phase2(no-spontaneous-IRQ + S/M direct+vectored difftest_raise_intr) OK\n");
  dlclose(handle);
  return 0;
}
