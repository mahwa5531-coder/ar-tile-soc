// SPDX-License-Identifier: Apache-2.0
// AR-Tile v1.0 — Hardware DMA Copy & Secure Sandbox Zero Benchmark (1 KB)

#include <stdint.h>

#define UART_TX   ((volatile uint8_t  *)0x10000000UL)
#define DMA_SRC   ((volatile uint64_t *)0x20000200UL)
#define DMA_DST   ((volatile uint64_t *)0x20000208UL)
#define DMA_LEN   ((volatile uint64_t *)0x20000210UL)
#define DMA_CMD   ((volatile uint64_t *)0x20000218UL)
#define DMA_STAT  ((volatile uint64_t *)0x20000220UL)

static uint64_t g_src[128] __attribute__((aligned(8))); // 1 KB
static uint64_t g_dst[128] __attribute__((aligned(8))); // 1 KB

static inline uint64_t rdcycle(void) {
    uint64_t c; __asm__ volatile ("csrr %0, mcycle" : "=r"(c)); return c;
}
static void putc_uart(char c) { *UART_TX = (uint8_t)c; }
static void puts_uart(const char *s) { while (*s) putc_uart(*s++); }
static void put_u64(uint64_t v) {
    char b[24]; int i = 0;
    if (v == 0) { putc_uart('0'); return; }
    while (v > 0) { b[i++] = (char)('0' + (v % 10)); v /= 10; }
    while (i > 0) putc_uart(b[--i]);
}

int main(uint64_t hartid) {
    if (hartid != 0) return 0;

    for (int i = 0; i < 128; i++) g_src[i] = 0xA5A5000012340000ULL + (uint64_t)i;
    puts_uart("\n=== AR-Tile Hardware DMA Benchmark (1 KB) ===\n");

    // 1. DMA_COPY (1 KB)
    uint64_t t0 = rdcycle();
    *DMA_SRC = (uint64_t)g_src;
    *DMA_DST = (uint64_t)g_dst;
    *DMA_LEN = 1024ULL;
    *DMA_CMD = 1ULL; // start copy
    while ((*DMA_STAT & 2ULL) == 0ULL) { }
    uint64_t dma_cp = rdcycle() - t0;

    int cp_ok = 1;
    for (int i = 0; i < 128; i++) if (g_dst[i] != g_src[i]) cp_ok = 0;
    puts_uart("DMA COPY 1KB | cycles="); put_u64(dma_cp);
    puts_uart(cp_ok ? " | PASS\n" : " | FAIL\n");

    // 2. DMA_ZERO (1 KB secure sandbox wipe)
    t0 = rdcycle();
    *DMA_DST = (uint64_t)g_dst;
    *DMA_LEN = 1024ULL;
    *DMA_CMD = 3ULL; // start | zero_fill
    while ((*DMA_STAT & 2ULL) == 0ULL) { }
    uint64_t dma_zr = rdcycle() - t0;

    int zr_ok = 1;
    for (int i = 0; i < 128; i++) if (g_dst[i] != 0ULL) zr_ok = 0;
    puts_uart("DMA ZERO 1KB | cycles="); put_u64(zr_ok ? dma_zr : 0);
    puts_uart(zr_ok ? " | PASS\n" : " | FAIL\n");

    // 3. Partial final-beat test: 9-byte COPY must NOT overwrite bytes [9..15]!
    volatile uint8_t *db = (volatile uint8_t *)g_dst;
    volatile uint8_t *sb = (volatile uint8_t *)g_src;
    for (int i = 0; i < 16; i++) { sb[i] = (uint8_t)(0x40 + i); db[i] = 0xEE; }
    *DMA_SRC = (uint64_t)g_src;
    *DMA_DST = (uint64_t)g_dst;
    *DMA_LEN = 9ULL;
    *DMA_CMD = 1ULL;
    while ((*DMA_STAT & 2ULL) == 0ULL) { }
    int part_ok = 1;
    for (int i = 0; i < 9; i++)  if (db[i] != (uint8_t)(0x40 + i)) part_ok = 0;
    for (int i = 9; i < 16; i++) if (db[i] != 0xEE)                part_ok = 0;
    puts_uart(part_ok ? "DMA PARTIAL 9B (no clobber) | PASS\n" : "DMA PARTIAL 9B | FAIL\n");

    // 4. Security firewall test: DMA-to-MMIO (0x2000_0000) MUST be rejected with err bit (bit2)!
    *DMA_SRC = (uint64_t)g_src;
    *DMA_DST = 0x20000000ULL;
    *DMA_LEN = 16ULL;
    *DMA_CMD = 1ULL;
    uint64_t st = *DMA_STAT;
    int fw_ok = ((st & 4ULL) != 0ULL) && ((st & 2ULL) != 0ULL);
    puts_uart(fw_ok ? "DMA FIREWALL (block MMIO)   | PASS\n" : "DMA FIREWALL | FAIL\n");

    return (cp_ok && zr_ok && part_ok && fw_ok) ? 0 : 1;
}
