#include <am.h>
#include <riscv/riscv.h>
#include <klib.h>

static Context* (*user_handler)(Event, Context*) = NULL;

Context* __am_irq_handle(Context *c) {
  if (user_handler) {
    Event ev = {0};
    switch (c->mcause) {
      case 11:
        c->mepc += 4;
        if ((intptr_t)c->GPR1 == -1) {
          ev.event = EVENT_YIELD;
        } else {
          ev.event = EVENT_SYSCALL;
        }
        break;
      case (uintptr_t)0x80000007u:
        ev.event = EVENT_IRQ_TIMER;
        break;
      case (uintptr_t)0x8000000bu:
        ev.event = EVENT_IRQ_IODEV;
        break;
      default: ev.event = EVENT_ERROR; break;
    }

    c = user_handler(ev, c);
    assert(c != NULL);
  }

  return c;
}

extern void __am_asm_trap(void);

bool cte_init(Context*(*handler)(Event, Context*)) {
  // initialize exception entry
  asm volatile("csrw mtvec, %0" : : "r"(__am_asm_trap));

  // register event handler
  user_handler = handler;

  return true;
}

Context *kcontext(Area kstack, void (*entry)(void *), void *arg) {
  Context *c = (Context *)(((uintptr_t)kstack.end - sizeof(Context)) & ~(uintptr_t)0xf);
  memset(c, 0, sizeof(Context));
  c->mepc = (uintptr_t)entry;
  c->mstatus = 0x1800;
  c->gpr[2] = (uintptr_t)c + sizeof(Context);
  c->gpr[10] = (uintptr_t)arg;
  return c;
}

void yield() {
#ifdef __riscv_e
  asm volatile("li a5, -1; ecall" ::: "a5", "memory");
#else
  asm volatile("li a7, -1; ecall" ::: "a7", "memory");
#endif
}

bool ienabled() {
  uintptr_t mstatus = 0;
  asm volatile("csrr %0, mstatus" : "=r"(mstatus));
  return (mstatus & 0x8u) != 0;
}

void iset(bool enable) {
  if (enable) {
    asm volatile("csrs mie, %0" :: "r"((uintptr_t)0x80u) : "memory");
    asm volatile("csrsi mstatus, 0x8" ::: "memory");
  } else {
    asm volatile("csrci mstatus, 0x8" ::: "memory");
    asm volatile("csrc mie, %0" :: "r"((uintptr_t)0x80u) : "memory");
  }
}
