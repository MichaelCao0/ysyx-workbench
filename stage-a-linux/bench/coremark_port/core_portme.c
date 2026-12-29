/*
 * EEMBC CoreMark 1.0 port for Stage A RV32IMAC + Sv32 Linux 6.6.75 user-space
 * Instruments exact 64-bit RISC-V hardware counters (rdcycle / rdinstret / rdtime).
 */
#include <stdio.h>
#include <stdlib.h>
#include <stdint.h>
#include "coremark.h"

#if VALIDATION_RUN
volatile ee_s32 seed1_volatile = 0x3415;
volatile ee_s32 seed2_volatile = 0x3415;
volatile ee_s32 seed3_volatile = 0x66;
#elif PERFORMANCE_RUN
volatile ee_s32 seed1_volatile = 0x0;
volatile ee_s32 seed2_volatile = 0x0;
volatile ee_s32 seed3_volatile = 0x66;
#elif PROFILE_RUN
volatile ee_s32 seed1_volatile = 0x8;
volatile ee_s32 seed2_volatile = 0x8;
volatile ee_s32 seed3_volatile = 0x8;
#else
volatile ee_s32 seed1_volatile = 0x0;
volatile ee_s32 seed2_volatile = 0x0;
volatile ee_s32 seed3_volatile = 0x66;
#endif
volatile ee_s32 seed4_volatile = ITERATIONS;
volatile ee_s32 seed5_volatile = 0;

/* Normalized 1 MHz clock base -> Iterations/Sec == exact CoreMark/MHz */
#define EE_TICKS_PER_SEC 1000000ULL

static inline uint64_t rv32_rdcycle(void) {
    uint32_t hi0, lo, hi1;
    do {
        __asm__ volatile ("rdcycleh %0" : "=r"(hi0));
        __asm__ volatile ("rdcycle  %0" : "=r"(lo));
        __asm__ volatile ("rdcycleh %0" : "=r"(hi1));
    } while (hi0 != hi1);
    return ((uint64_t)hi0 << 32) | (uint64_t)lo;
}

static inline uint64_t rv32_rdinstret(void) {
    uint32_t hi0, lo, hi1;
    do {
        __asm__ volatile ("rdinstreth %0" : "=r"(hi0));
        __asm__ volatile ("rdinstret  %0" : "=r"(lo));
        __asm__ volatile ("rdinstreth %0" : "=r"(hi1));
    } while (hi0 != hi1);
    return ((uint64_t)hi0 << 32) | (uint64_t)lo;
}

static inline uint64_t rv32_rdtime(void) {
    uint32_t hi0, lo, hi1;
    do {
        __asm__ volatile ("rdtimeh %0" : "=r"(hi0));
        __asm__ volatile ("rdtime  %0" : "=r"(lo));
        __asm__ volatile ("rdtimeh %0" : "=r"(hi1));
    } while (hi0 != hi1);
    return ((uint64_t)hi0 << 32) | (uint64_t)lo;
}

static uint64_t start_cycle_val = 0, stop_cycle_val = 0;
static uint64_t start_inst_val  = 0, stop_inst_val  = 0;
static uint64_t start_time_val  = 0, stop_time_val  = 0;

void start_time(void) {
    start_time_val  = rv32_rdtime();
    start_inst_val  = rv32_rdinstret();
    start_cycle_val = rv32_rdcycle();
}

void stop_time(void) {
    stop_cycle_val = rv32_rdcycle();
    stop_inst_val  = rv32_rdinstret();
    stop_time_val  = rv32_rdtime();
}

CORE_TICKS get_time(void) {
    return (CORE_TICKS)(stop_cycle_val - start_cycle_val);
}

secs_ret time_in_secs(CORE_TICKS ticks) {
    return ((secs_ret)ticks) / (secs_ret)EE_TICKS_PER_SEC;
}

ee_u32 default_num_contexts = 1;

void portable_init(core_portable *p, int *argc, char *argv[]) {
    if (argc && argv && *argc >= 2) {
        if (*argc == 2) {
            long iters = strtol(argv[1], NULL, 0);
            if (iters > 0) {
                seed4_volatile = (ee_s32)iters;
            }
        } else if (*argc >= 5) {
            seed1_volatile = (ee_s32)strtol(argv[1], NULL, 0);
            seed2_volatile = (ee_s32)strtol(argv[2], NULL, 0);
            seed3_volatile = (ee_s32)strtol(argv[3], NULL, 0);
            seed4_volatile = (ee_s32)strtol(argv[4], NULL, 0);
        }
    }
    if (sizeof(ee_ptr_int) < sizeof(ee_u8 *)) {
        ee_printf("ERROR! Please define ee_ptr_int to a type that holds a pointer!\n");
    }
    if (sizeof(ee_u32) != 4) {
        ee_printf("ERROR! Please define ee_u32 to a 32b unsigned type!\n");
    }
    p->portable_id = 1;
}

void portable_fini(core_portable *p) {
    uint64_t d_cyc  = stop_cycle_val - start_cycle_val;
    uint64_t d_inst = stop_inst_val  - start_inst_val;
    uint64_t d_time = stop_time_val  - start_time_val;
    uint32_t iters  = (uint32_t)seed4_volatile;
    double ipc      = (d_cyc > 0) ? ((double)d_inst / (double)d_cyc) : 0.0;
    double cm_mhz   = (d_cyc > 0) ? ((double)iters * 1.0e6 / (double)d_cyc) : 0.0;
    double cyc_iter = (iters > 0) ? ((double)d_cyc / (double)iters) : 0.0;
    double ins_iter = (iters > 0) ? ((double)d_inst / (double)iters) : 0.0;

    ee_printf("------------------------------------------------------------\n");
    ee_printf("[CoreMark RV32IMAC Linux HW-Counter Report]\n");
    ee_printf("  Iterations         : %u (1 MHz normalized tick base)\n", iters);
    ee_printf("  Delta Cycles       : %llu (rdcycle)\n", (unsigned long long)d_cyc);
    ee_printf("  Delta Insts        : %llu (rdinstret)\n", (unsigned long long)d_inst);
    ee_printf("  Delta CLINT Time   : %llu ticks @ 10 MHz\n", (unsigned long long)d_time);
    ee_printf("  IPC                : %.4f\n", ipc);
    ee_printf("  Cycles / Iter      : %.2f\n", cyc_iter);
    ee_printf("  Insts  / Iter      : %.2f\n", ins_iter);
    ee_printf("  CoreMark / MHz     : %.4f\n", cm_mhz);
    ee_printf("  Projected @106.0MHz: %.2f CoreMark (rv32imac 55nm MAX_125 syn, strict 20%% I/O)\n", cm_mhz * 106.0);
    ee_printf("  Projected @183.3MHz: %.2f CoreMark (rv32imac 55nm TYP_25 syn, strict 20%% I/O)\n", cm_mhz * 183.3);
    ee_printf("------------------------------------------------------------\n");
    p->portable_id = 0;
}
