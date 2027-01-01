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

    // 4. Signed & unsigned div/rem (normal + zero + overflow, 64-bit & 32-bit *W)
    int64_t a = -123, b = 0, q = 0, r = 0;
    __asm__ volatile ("div %0, %1, %2" : "=r"(q) : "r"(a), "r"(b));
    __asm__ volatile ("rem %0, %1, %2" : "=r"(r) : "r"(a), "r"(b));
    int64_t min64 = (int64_t)0x8000000000000000ULL, neg1 = -1, qo64 = 0, ro64 = 0;
    __asm__ volatile ("div %0, %1, %2" : "=r"(qo64) : "r"(min64), "r"(neg1));
    __asm__ volatile ("rem %0, %1, %2" : "=r"(ro64) : "r"(min64), "r"(neg1));
    int32_t min32 = (int32_t)0x80000000U, neg1_32 = -1, qo32 = 0, ro32 = 0;
    __asm__ volatile ("divw %0, %1, %2" : "=r"(qo32) : "r"(min32), "r"(neg1_32));
    __asm__ volatile ("remw %0, %1, %2" : "=r"(ro32) : "r"(min32), "r"(neg1_32));
    int64_t ns = -100, ds = 7, qs = 0, rs = 0;
    __asm__ volatile ("div %0, %1, %2" : "=r"(qs) : "r"(ns), "r"(ds));
    __asm__ volatile ("rem %0, %1, %2" : "=r"(rs) : "r"(ns), "r"(ds));
    uint64_t nu = 1000000ULL, du = 97ULL, qu = 0, ru = 0;
    __asm__ volatile ("divu %0, %1, %2" : "=r"(qu) : "r"(nu), "r"(du));
    __asm__ volatile ("remu %0, %1, %2" : "=r"(ru) : "r"(nu), "r"(du));
    if (q == -1 && r == -123 && qo64 == min64 && ro64 == 0 && qo32 == min32 && ro32 == 0 &&
        qs == -14 && rs == -2 && qu == 10309ULL && ru == 27ULL) {
        puts_uart("TEST iterative div/rem (64/32/zero/ovf): PASS\n");
    } else {
        puts_uart("TEST iterative div/rem (64/32/zero/ovf): FAIL\n");
        fail++;
    }

    // 5. Invalid funct7 on OP (0x04000033 -> funct7=0x02, funct3=0) MUST trap mcause=2
    g_trap_count = 0;
    __asm__ volatile (".word 0x04000033");
    if (g_trap_count == 1 && g_last_cause == 2) {
        puts_uart("TEST illegal funct7 trap: PASS\n");
    } else {
        puts_uart("TEST illegal funct7 trap: FAIL\n");
        fail++;
    }

    // 6. Hardware PMP cross-tenant isolation proof (NAPOT 64-byte locked, no R/W/X)
    static volatile uint64_t secret[8] __attribute__((aligned(64)));
    secret[0] = 0xDEADBEEFCAFEBABEULL;
    uint64_t pmp_base = (uint64_t)&secret[0];
    // NAPOT 64B encoding: (base >> 2) | 0x7 (trailing 3 ones -> 2^(3+3)=64 bytes)
    uint64_t pmpaddr_val = (pmp_base >> 2) | 0x7ULL;
    uint64_t pmpcfg_val  = 0x98ULL; // L=1, A=11 (NAPOT), X=0, W=0, R=0
    __asm__ volatile ("csrw pmpaddr0, %0" :: "r"(pmpaddr_val));
    __asm__ volatile ("csrw pmpcfg0,  %0" :: "r"(pmpcfg_val));

    // Attempt store into locked tenant memory -> MUST trap mcause=7
    g_trap_count = 0;
    __asm__ volatile ("sd %0, 0(%1)" :: "r"(0x1111222233334444ULL), "r"(pmp_base));
    int st_ok = (g_trap_count == 1 && g_last_cause == 7 && g_last_tval == pmp_base);

    // Attempt load from locked tenant memory -> MUST trap mcause=5
    g_trap_count = 0;
    uint64_t leaked = 0;
    __asm__ volatile ("ld %0, 0(%1)" : "=r"(leaked) : "r"(pmp_base));
    int ld_ok = (g_trap_count == 1 && g_last_cause == 5 && g_last_tval == pmp_base);

    // Verify Lock bit prevented overwriting pmpcfg0
    uint64_t cfg_after = 0;
    __asm__ volatile ("csrw pmpcfg0, %0" :: "r"(0x0ULL));
    __asm__ volatile ("csrr %0, pmpcfg0" : "=r"(cfg_after));
    int lock_ok = ((cfg_after & 0xFFULL) == 0x98ULL);

    if (st_ok && ld_ok && lock_ok) {
        puts_uart("TEST PMP locked isolation (R/W/L): PASS\n");
    } else {
        puts_uart("TEST PMP locked isolation (R/W/L): FAIL\n");
        fail++;
    }

    puts_uart(fail == 0 ? "ISA SANITY: ALL PASS\n" : "ISA SANITY: FAIL\n");
    return fail;
}
