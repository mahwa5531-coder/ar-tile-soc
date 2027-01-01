// SPDX-License-Identifier: Apache-2.0
// AR-Tile v1.0 — ISA Honesty, Misaligned Trap & Arithmetic Self-Check

#include <stdint.h>

#define UART_TX ((volatile uint8_t *)0x10000000UL)

static volatile uint64_t g_trap_count = 0;
static volatile uint64_t g_last_cause = 0;
static volatile uint64_t g_last_tval  = 0;

static void putc_uart(char c) { *UART_TX = (uint8_t)c; }
static void puts_uart(const char *s) { while (*s) putc_uart(*s++); }

// Minimal M-mode trap handler (GCC saves/restores registers & emits mret)
__attribute__((interrupt("machine"), aligned(4)))
void trap_handler(void) {
    uint64_t mcause, mepc, mtval;
    __asm__ volatile ("csrr %0, mcause" : "=r"(mcause));
    __asm__ volatile ("csrr %0, mepc"   : "=r"(mepc));
    __asm__ volatile ("csrr %0, mtval"  : "=r"(mtval));
    g_trap_count++;
    g_last_cause = mcause;
    g_last_tval  = mtval;
    // Skip the faulting 4-byte instruction and resume
    mepc += 4;
    __asm__ volatile ("csrw mepc, %0" :: "r"(mepc));
}

int main(uint64_t hartid) {
    if (hartid != 0) return 0;

    puts_uart("\n=== AR-Tile ISA & Trap Sanity Check ===\n");
    int fail = 0;

    // 1. misa MUST advertise ONLY RV64IM (no false A/C/S/U bits)
    uint64_t misa = 0;
    __asm__ volatile ("csrr %0, misa" : "=r"(misa));
    uint64_t exp_misa = (2ULL << 62) | (1ULL << 8) | (1ULL << 12);
    if (misa == exp_misa) {
        puts_uart("TEST misa (RV64IM only): PASS\n");
    } else {
        puts_uart("TEST misa (RV64IM only): FAIL\n");
        fail++;
    }

    // Install trap handler
    __asm__ volatile ("csrw mtvec, %0" :: "r"((uint64_t)&trap_handler));

    // 2. Misaligned 16-bit store crossing 8-byte boundary MUST trap (mcause=6) & NOT corrupt
    volatile uint8_t buf[16];
    for (int i = 0; i < 16; i++) buf[i] = 0xAA;
    g_trap_count = 0;
    uint64_t bad_addr = (uint64_t)(buf + 7);
    __asm__ volatile ("sh %0, 0(%1)" :: "r"(0x1234), "r"(bad_addr));
    if (g_trap_count == 1 && g_last_cause == 6 && g_last_tval == bad_addr &&
        buf[7] == 0xAA && buf[8] == 0xAA) {
        puts_uart("TEST misaligned sh trap + no-corrupt: PASS\n");
    } else {
        puts_uart("TEST misaligned sh trap + no-corrupt: FAIL\n");
        fail++;
    }

    // 3. Misaligned 32-bit load MUST trap (mcause=4)
    g_trap_count = 0;
    uint64_t bad_ld = (uint64_t)(buf + 2);
    uint64_t dummy = 0;
    __asm__ volatile ("lw %0, 0(%1)" : "=r"(dummy) : "r"(bad_ld));
    if (g_trap_count == 1 && g_last_cause == 4 && g_last_tval == bad_ld) {
        puts_uart("TEST misaligned lw trap: PASS\n");
    } else {
        puts_uart("TEST misaligned lw trap: FAIL\n");
        fail++;
    }

    // 4. Signed div-by-zero & overflow per RISC-V spec
    int64_t a = -123, b = 0, q = 0, r = 0;
    __asm__ volatile ("div %0, %1, %2" : "=r"(q) : "r"(a), "r"(b));
    __asm__ volatile ("rem %0, %1, %2" : "=r"(r) : "r"(a), "r"(b));
    if (q == -1 && r == -123) {
        puts_uart("TEST div/rem by zero: PASS\n");
    } else {
        puts_uart("TEST div/rem by zero: FAIL\n");
        fail++;
    }

    puts_uart(fail == 0 ? "ISA SANITY: ALL PASS\n" : "ISA SANITY: FAIL\n");
    return fail;
}
