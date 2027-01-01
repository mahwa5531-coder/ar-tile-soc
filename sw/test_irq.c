// SPDX-License-Identifier: Apache-2.0
// AR-Tile v1.0 — Live CLINT Timer & Software Interrupt (IPI) Proof

#include <stdint.h>

#define UART_TX    ((volatile uint8_t  *)0x10000000UL)
#define CLINT_MSIP ((volatile uint64_t *)0x02000000UL)
#define CLINT_CMP  ((volatile uint64_t *)0x02004000UL)
#define CLINT_TIME ((volatile uint64_t *)0x0200BFF8UL)

static volatile uint64_t g_timer_irqs = 0;
static volatile uint64_t g_sw_irqs    = 0;

static void putc_uart(char c) { *UART_TX = (uint8_t)c; }
static void puts_uart(const char *s) { while (*s) putc_uart(*s++); }

__attribute__((interrupt("machine"), aligned(4)))
void irq_handler(void) {
    uint64_t mcause;
    __asm__ volatile ("csrr %0, mcause" : "=r"(mcause));
    if (mcause == ((1ULL << 63) | 7ULL)) {
        g_timer_irqs++;
        *CLINT_CMP = 0xFFFFFFFFFFFFFFFFULL; // disarm timer
    } else if (mcause == ((1ULL << 63) | 3ULL)) {
        g_sw_irqs++;
        *CLINT_MSIP = 0ULL; // clear software IRQ
    }
}

int main(uint64_t hartid) {
    if (hartid != 0) return 0;

    puts_uart("\n=== AR-Tile CLINT Interrupt Test ===\n");
    __asm__ volatile ("csrw mtvec, %0" :: "r"((uint64_t)&irq_handler));
    // Enable MTIE (bit 7) and MSIE (bit 3) in mie, and MIE (bit 3) in mstatus
    __asm__ volatile ("csrw mie, %0" :: "r"((1ULL << 7) | (1ULL << 3)));
    __asm__ volatile ("csrs mstatus, %0" :: "r"(1ULL << 3));

    // 1. Trigger Timer IRQ in 50 cycles
    *CLINT_CMP = *CLINT_TIME + 50ULL;
    for (volatile int i = 0; i < 200; i++) { }
    int t_ok = (g_timer_irqs == 1);
    puts_uart(t_ok ? "TEST CLINT timer IRQ (MTIP=7): PASS\n" : "TEST CLINT timer IRQ: FAIL\n");

    // 2. Trigger Software IPI IRQ
    *CLINT_MSIP = 1ULL;
    for (volatile int i = 0; i < 50; i++) { }
    int s_ok = (g_sw_irqs == 1);
    puts_uart(s_ok ? "TEST CLINT SW IRQ (MSIP=3):    PASS\n" : "TEST CLINT SW IRQ: FAIL\n");

    puts_uart((t_ok && s_ok) ? "IRQ: ALL PASS\n" : "IRQ: FAIL\n");
    return (t_ok && s_ok) ? 0 : 1;
}
