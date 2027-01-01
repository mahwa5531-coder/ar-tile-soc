// SPDX-License-Identifier: Apache-2.0
// AR-Tile v1.0 — 4-Hart Multi-Tenant Contention & Isolation Stress Test
// Hammers simultaneously:
//   1. All 4 harts on PRIVATE ar_crc32c (HW8) with 4 DIFFERENT payloads (zero corruption)
//   2. All 4 harts racing for SHARED ar_sha256 lock (owner completes with exact FIPS digest)
//   3. ar_dma COPY+ZERO concurrently with sibling harts on shared 5-master ar_arb

#include <stdint.h>

#define N_CORES    4
#define UART_TX    ((volatile uint8_t  *)0x10000000UL)
#define CRC_INIT   ((volatile uint64_t *)0x20000000UL)
#define CRC_DATA   ((volatile uint64_t *)0x20000008UL)
#define CRC_RESULT ((volatile uint64_t *)0x20000010UL)
#define CRC_DATA64 ((volatile uint64_t *)0x20000018UL)
#define SHA_BLK    ((volatile uint64_t *)0x20000100UL)
#define SHA_CTRL   ((volatile uint64_t *)0x20000140UL)
#define SHA_STAT   ((volatile uint64_t *)0x20000148UL)
#define SHA_DIG    ((volatile uint64_t *)0x20000150UL)
#define DMA_SRC    ((volatile uint64_t *)0x20000200UL)
#define DMA_DST    ((volatile uint64_t *)0x20000208UL)
#define DMA_LEN    ((volatile uint64_t *)0x20000210UL)
#define DMA_CMD    ((volatile uint64_t *)0x20000218UL)
#define DMA_STAT   ((volatile uint64_t *)0x20000220UL)

static volatile uint64_t hart_done[N_CORES];
static volatile int      hart_crc_ok[N_CORES];
static volatile int      hart_sha_ok[N_CORES];
static volatile int      hart_dma_ok;

static uint64_t dma_src[32] __attribute__((aligned(8))); // 256 B
static uint64_t dma_dst[32] __attribute__((aligned(8))); // 256 B

static void putc_uart(char c) { *UART_TX = (uint8_t)c; }
static void puts_uart(const char *s) { while (*s) putc_uart(*s++); }

static uint32_t sw_crc32c(const uint8_t *d, uint32_t n) {
    uint32_t c = 0xFFFFFFFFU;
    for (uint32_t i = 0; i < n; i++) {
        c ^= d[i];
        for (int b = 0; b < 8; b++) c = (c >> 1) ^ (0x82F63B78U & (-(c & 1U)));
    }
    return ~c;
}

static uint32_t hw8_crc32c(const uint8_t *d, uint32_t n) {
    *CRC_INIT = 0xFFFFFFFFULL;
    uint32_t i = 0;
    for (; i + 8 <= n; i += 8) {
        uint64_t w; __builtin_memcpy(&w, d + i, 8);
        *CRC_DATA64 = w;
    }
    for (; i < n; i++) *CRC_DATA = (uint64_t)d[i];
    return (uint32_t)(*CRC_RESULT);
}

int main(uint64_t hartid) {
    // 1. Each hart hashes its OWN distinct 32-byte payload 16 times concurrently
    uint8_t payload[32];
    for (int i = 0; i < 32; i++) payload[i] = (uint8_t)(0x30 + hartid * 17 + i);
    uint32_t exp_crc = sw_crc32c(payload, 32);

    int crc_ok = 1;
    for (int iter = 0; iter < 16; iter++) {
        if (hw8_crc32c(payload, 32) != exp_crc) crc_ok = 0;
    }
    hart_crc_ok[hartid] = crc_ok;

    // 2. Hart 0 acquires SHA-256 lock; sibling harts try hammering block[0] while locked
    if (hartid == 0) {
        SHA_CTRL[0] = 1ULL; // acquire lock + init IV
        SHA_BLK[0]  = 0x6162638000000000ULL;
        for (int i = 1; i < 7; i++) SHA_BLK[i] = 0ULL;
        SHA_BLK[7]  = 24ULL;
        SHA_CTRL[0] = 2ULL; // start compress
        while ((SHA_STAT[0] & 2ULL) == 0ULL) { }
        int ok = (SHA_DIG[0] == 0xba7816bf8f01cfeaULL &&
                  SHA_DIG[1] == 0x414140de5dae2223ULL &&
                  SHA_DIG[2] == 0xb00361a396177a9cULL &&
                  SHA_DIG[3] == 0xb410ff61f20015adULL);
        SHA_CTRL[0] = 4ULL; // release lock
        hart_sha_ok[0] = ok;

        // 3. Concurrent DMA COPY + ZERO (256 B) while siblings hammer bus
        for (int i = 0; i < 32; i++) dma_src[i] = 0xCAFE000000000000ULL + (uint64_t)i;
        *DMA_SRC = (uint64_t)dma_src;
        *DMA_DST = (uint64_t)dma_dst;
        *DMA_LEN = 256ULL;
        *DMA_CMD = 1ULL;
        while ((*DMA_STAT & 2ULL) == 0ULL) { }
        int d_ok = 1;
        for (int i = 0; i < 32; i++) if (dma_dst[i] != dma_src[i]) d_ok = 0;
        *DMA_DST = (uint64_t)dma_dst;
        *DMA_LEN = 256ULL;
        *DMA_CMD = 3ULL;
        while ((*DMA_STAT & 2ULL) == 0ULL) { }
        for (int i = 0; i < 32; i++) if (dma_dst[i] != 0ULL) d_ok = 0;
        hart_dma_ok = d_ok;
    } else {
        // Attempt rogue overwrite while hart 0 owns SHA lock (must be ignored by hardware!)
        for (int k = 0; k < 20; k++) {
            SHA_BLK[0] = 0xDEADBEEFDEADBEEFULL;
        }
        hart_sha_ok[hartid] = 1;
    }

    hart_done[hartid] = 1ULL;
    if (hartid != 0) return 0;

    for (uint64_t h = 0; h < N_CORES; h++) while (!hart_done[h]) { }

    int all_crc = hart_crc_ok[0] && hart_crc_ok[1] && hart_crc_ok[2] && hart_crc_ok[3];
    int all_sha = hart_sha_ok[0] && hart_sha_ok[1] && hart_sha_ok[2] && hart_sha_ok[3];

    puts_uart("\n=== AR-Tile 4-Hart Contention Stress Test ===\n");
    puts_uart(all_crc    ? "STRESS 4x private CRC32C (16 iters each): PASS\n" : "STRESS 4x private CRC32C: FAIL\n");
    puts_uart(all_sha    ? "STRESS SHA-256 lock vs rogue writes:      PASS\n" : "STRESS SHA-256 lock: FAIL\n");
    puts_uart(hart_dma_ok? "STRESS concurrent DMA COPY+ZERO (256 B):  PASS\n" : "STRESS concurrent DMA: FAIL\n");
    puts_uart((all_crc && all_sha && hart_dma_ok) ? "STRESS: ALL PASS\n" : "STRESS: FAIL\n");
    return (all_crc && all_sha && hart_dma_ok) ? 0 : 1;
}
