// SPDX-License-Identifier: Apache-2.0
// AR-Tile v1.0 — Gate 4 Multicore + SHA-256 Offload Live Benchmark

#include <stdint.h>

#define N_CORES    4
#define UART_TX    ((volatile uint8_t  *)0x10000000UL)
#define CRC_INIT   ((volatile uint64_t *)0x20000000UL)
#define CRC_DATA   ((volatile uint64_t *)0x20000008UL)
#define CRC_RESULT ((volatile uint64_t *)0x20000010UL)
#define SHA_BLK    ((volatile uint64_t *)0x20000100UL)
#define SHA_CTRL   ((volatile uint64_t *)0x20000140UL)
#define SHA_STAT   ((volatile uint64_t *)0x20000148UL)
#define SHA_DIG    ((volatile uint64_t *)0x20000150UL)

static volatile uint64_t hart_done[N_CORES];
static volatile uint32_t hart_crc[N_CORES];
static volatile uint64_t hart_cyc[N_CORES];

static inline uint64_t rdcycle(void) {
    uint64_t c;
    __asm__ volatile ("csrr %0, mcycle" : "=r"(c));
    return c;
}

static void putc_uart(char c) { *UART_TX = (uint8_t)c; }
static void puts_uart(const char *s) { while (*s) putc_uart(*s++); }

static void put_hex64(uint64_t v) {
    const char *hex = "0123456789ABCDEF";
    for (int i = 60; i >= 0; i -= 4) putc_uart(hex[(v >> i) & 0xF]);
}

static void put_u64(uint64_t v) {
    char buf[24];
    int i = 0;
    if (v == 0) { putc_uart('0'); return; }
    while (v > 0) { buf[i++] = (char)('0' + (v % 10)); v /= 10; }
    while (i > 0) putc_uart(buf[--i]);
}

static uint32_t sw_crc32c(const uint8_t *data, uint32_t len) {
    uint32_t crc = 0xFFFFFFFFU;
    for (uint32_t i = 0; i < len; i++) {
        crc ^= data[i];
        for (int b = 0; b < 8; b++) {
            uint32_t mask = -(crc & 1U);
            crc = (crc >> 1) ^ (0x82F63B78U & mask);
        }
    }
    return ~crc;
}

// Compute HW SHA-256 of padded 512-bit "abc" block
static void hw_sha256_abc(uint64_t out[4]) {
    SHA_CTRL[0] = 1ULL; // init IV
    SHA_BLK[0]  = 0x6162638000000000ULL;
    for (int i = 1; i < 7; i++) SHA_BLK[i] = 0ULL;
    SHA_BLK[7]  = 24ULL; // bit length of "abc"
    SHA_CTRL[0] = 2ULL; // start compression
    while ((SHA_STAT[0] & 2ULL) == 0ULL) { }
    for (int i = 0; i < 4; i++) out[i] = SHA_DIG[i];
    SHA_CTRL[0] = 4ULL; // release ownership lock
}

int main(uint64_t hartid) {
    const uint8_t vec[] = "123456789";

    // Every core runs its own isolated agent CRC32C task in parallel
    uint64_t t0 = rdcycle();
    hart_crc[hartid] = sw_crc32c(vec, 9);
    uint64_t t1 = rdcycle();
    hart_cyc[hartid] = t1 - t0;
    hart_done[hartid] = 1ULL;

    // Only hart 0 reports results & runs SHA-256 HW offload verification
    if (hartid != 0) return 0;

    // Wait for all sibling cores to complete
    for (uint64_t h = 0; h < N_CORES; h++) {
        while (!hart_done[h]) { }
    }

    puts_uart("\n=== AR-Tile Gate 4: 4-Core Coherent SoC Boot OK ===\n");
    int all_ok = 1;
    for (uint64_t h = 0; h < N_CORES; h++) {
        puts_uart("HART "); put_u64(h);
        puts_uart(": CRC=0x"); put_hex64((uint64_t)hart_crc[h]);
        puts_uart(" | cycles="); put_u64(hart_cyc[h]); puts_uart("\n");
        if (hart_crc[h] != 0xE3069283U) all_ok = 0;
    }
    puts_uart(all_ok ? "4-CORE PARALLEL TEST: PASS\n" : "4-CORE PARALLEL TEST: FAIL\n");

    // Verify SHA-256 HW offload against FIPS 180-4 "abc" digest
    uint64_t dig[4];
    uint64_t s0 = rdcycle();
    hw_sha256_abc(dig);
    uint64_t s1 = rdcycle();

    puts_uart("HW SHA256(\"abc\"): ");
    for (int i = 0; i < 4; i++) put_hex64(dig[i]);
    puts_uart("\nSHA256 HW cycles="); put_u64(s1 - s0); puts_uart("\n");

    if (dig[0] == 0xba7816bf8f01cfeaULL &&
        dig[1] == 0x414140de5dae2223ULL &&
        dig[2] == 0xb00361a396177a9cULL &&
        dig[3] == 0xb410ff61f20015adULL) {
        puts_uart("HW SHA256 FIPS CHECK: PASS\n");
    } else {
        puts_uart("HW SHA256 FIPS CHECK: FAIL\n");
    }

    // Verify CRC32C HW offload
    *CRC_INIT = 0xFFFFFFFFULL;
    for (int i = 0; i < 9; i++) *CRC_DATA = (uint64_t)vec[i];
    uint32_t hw_crc = (uint32_t)(*CRC_RESULT);
    puts_uart(hw_crc == 0xE3069283U ? "HW CRC32C CHECK: PASS\n" : "HW CRC32C CHECK: FAIL\n");

    return 0;
}
