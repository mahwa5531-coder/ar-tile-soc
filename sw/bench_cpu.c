// SPDX-License-Identifier: Apache-2.0
// AR-Tile v1.0 — Core Efficiency Benchmark (real hardware mcycle & minstret CPI/IPC)

#include <stdint.h>

#define UART_TX    ((volatile uint8_t  *)0x10000000UL)
#define IC_HITS    ((volatile uint64_t *)0x20000300UL)
#define IC_MISSES  ((volatile uint64_t *)0x20000308UL)

static inline uint64_t rdcycle(void)   { uint64_t v; __asm__ volatile ("csrr %0, mcycle"   : "=r"(v)); return v; }
static inline uint64_t rdinstret(void) { uint64_t v; __asm__ volatile ("csrr %0, minstret" : "=r"(v)); return v; }

static void putc_uart(char c) { *UART_TX = (uint8_t)c; }
static void puts_uart(const char *s) { while (*s) putc_uart(*s++); }
static void put_u64(uint64_t v) {
    char b[24]; int i = 0;
    if (v == 0) { putc_uart('0'); return; }
    while (v > 0) { b[i++] = (char)('0' + (v % 10)); v /= 10; }
    while (i > 0) putc_uart(b[--i]);
}

static volatile uint64_t g_arr[64];

__attribute__((noinline))
static uint64_t kernel_step(uint64_t x, uint32_t idx) {
    uint64_t v = g_arr[idx & 63];
    if (x & 1ULL) v = (v << 3) ^ (x + 0x9E3779B97F4A7C15ULL);
    else          v = (v >> 2) + (x * 17ULL);
    g_arr[(idx + 1) & 63] = v;
    return v ^ (x >> 1);
}

int main(uint64_t hartid) {
    if (hartid != 0) return 0;

    for (uint32_t i = 0; i < 64; i++) g_arr[i] = (uint64_t)(i * 131U + 7U);

    uint64_t c0 = rdcycle();
    uint64_t i0 = rdinstret();
    uint64_t h0 = *IC_HITS;
    uint64_t m0 = *IC_MISSES;

    uint64_t acc = 0x123456789ABCDEF0ULL;
    for (uint32_t k = 0; k < 2000; k++) {
        acc = kernel_step(acc, k);
    }

    uint64_t cyc  = rdcycle() - c0;
    uint64_t ins  = rdinstret() - i0;
    uint64_t hits = *IC_HITS - h0;
    uint64_t miss = *IC_MISSES - m0;
    uint64_t tot  = hits + miss;
    uint64_t hrate = (tot > 0) ? ((hits * 100ULL) / tot) : 0;
    uint64_t cpi_x100 = (ins > 0) ? ((cyc * 100ULL) / ins) : 0;
    uint64_t ipc_x100 = (cyc > 0) ? ((ins * 100ULL) / cyc) : 0;

    puts_uart("\n=== AR-Tile RV64IM Core Efficiency (2000 iters) ===\n");
    puts_uart("Instructions: "); put_u64(ins); puts_uart("\n");
    puts_uart("Cycles:       "); put_u64(cyc); puts_uart("\n");
    puts_uart("CPI (x100):   "); put_u64(cpi_x100); puts_uart("\n");
    puts_uart("IPC (x100):   "); put_u64(ipc_x100); puts_uart("\n");
    puts_uart("I$ Hits:      "); put_u64(hits); puts_uart("\n");
    puts_uart("I$ Misses:    "); put_u64(miss); puts_uart("\n");
    puts_uart("I$ Hit Rate:  "); put_u64(hrate); puts_uart("%\n");
    puts_uart("Checksum:     "); put_u64(acc & 0xFFFFFFFFULL); puts_uart("\n");
    puts_uart((acc != 0ULL) ? "CPU BENCH: PASS\n" : "CPU BENCH: FAIL\n");
    return (acc != 0ULL) ? 0 : 1;
}
