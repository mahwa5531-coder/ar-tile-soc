// SPDX-License-Identifier: Apache-2.0
// AR-Tile v1.0 — Real Bulk Throughput Benchmark (CRC32C 64B/1KB/4KB + SHA-256 SW vs HW)

#include <stdint.h>

#define UART_TX    ((volatile uint8_t  *)0x10000000UL)
#define CRC_INIT   ((volatile uint64_t *)0x20000000UL)
#define CRC_DATA   ((volatile uint64_t *)0x20000008UL)
#define CRC_RESULT ((volatile uint64_t *)0x20000010UL)
#define CRC_DATA64 ((volatile uint64_t *)0x20000018UL)
#define SHA_BLK    ((volatile uint64_t *)0x20000100UL)
#define SHA_CTRL   ((volatile uint64_t *)0x20000140UL)
#define SHA_STAT   ((volatile uint64_t *)0x20000148UL)
#define SHA_DIG    ((volatile uint64_t *)0x20000150UL)

static uint8_t g_buf[4096];

static inline uint64_t rdcycle(void) {
    uint64_t c;
    __asm__ volatile ("csrr %0, mcycle" : "=r"(c));
    return c;
}

static void putc_uart(char c) { *UART_TX = (uint8_t)c; }
static void puts_uart(const char *s) { while (*s) putc_uart(*s++); }
static void put_u64(uint64_t v) {
    char b[24]; int i = 0;
    if (v == 0) { putc_uart('0'); return; }
    while (v > 0) { b[i++] = (char)('0' + (v % 10)); v /= 10; }
    while (i > 0) putc_uart(b[--i]);
}

// --- CRC32C ---
static uint32_t sw_crc32c(const uint8_t *d, uint32_t n) {
    uint32_t c = 0xFFFFFFFFU;
    for (uint32_t i = 0; i < n; i++) {
        c ^= d[i];
        for (int b = 0; b < 8; b++) c = (c >> 1) ^ (0x82F63B78U & (-(c & 1U)));
    }
    return ~c;
}

static uint32_t hw1_crc32c(const uint8_t *d, uint32_t n) {
    *CRC_INIT = 0xFFFFFFFFULL;
    for (uint32_t i = 0; i < n; i++) *CRC_DATA = (uint64_t)d[i];
    return (uint32_t)(*CRC_RESULT);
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

// --- SHA-256 (FIPS 180-4 software reference) ---
static inline uint32_t rotr32(uint32_t x, uint32_t n) { return (x >> n) | (x << (32 - n)); }

static const uint32_t K[64] = {
    0x428a2f98,0x71374491,0xb5c0fbcf,0xe9b5dba5,0x3956c25b,0x59f111f1,0x923f82a4,0xab1c5ed5,
    0xd807aa98,0x12835b01,0x243185be,0x550c7dc3,0x72be5d74,0x80deb1fe,0x9bdc06a7,0xc19bf174,
    0xe49b69c1,0xefbe4786,0x0fc19dc6,0x240ca1cc,0x2de92c6f,0x4a7484aa,0x5cb0a9dc,0x76f988da,
    0x983e5152,0xa831c66d,0xb00327c8,0xbf597fc7,0xc6e00bf3,0xd5a79147,0x06ca6351,0x14292967,
    0x27b70a85,0x2e1b2138,0x4d2c6dfc,0x53380d13,0x650a7354,0x766a0abb,0x81c2c92e,0x92722c85,
    0xa2bfe8a1,0xa81a664b,0xc24b8b70,0xc76c51a3,0xd192e819,0xd6990624,0xf40e3585,0x106aa070,
    0x19a4c116,0x1e376c08,0x2748774c,0x34b0bcb5,0x391c0cb3,0x4ed8aa4a,0x5b9cca4f,0x682e6ff3,
    0x748f82ee,0x78a5636f,0x84c87814,0x8cc70208,0x90befffa,0xa4506ceb,0xbef9a3f7,0xc67178f2
};

static void sw_sha256_compress(uint32_t h[8], const uint8_t blk[64]) {
    uint32_t w[64];
    for (int i = 0; i < 16; i++) {
        w[i] = ((uint32_t)blk[i*4] << 24) | ((uint32_t)blk[i*4+1] << 16) |
               ((uint32_t)blk[i*4+2] << 8) | (uint32_t)blk[i*4+3];
    }
    for (int i = 16; i < 64; i++) {
        uint32_t s0 = rotr32(w[i-15], 7) ^ rotr32(w[i-15], 18) ^ (w[i-15] >> 3);
        uint32_t s1 = rotr32(w[i-2], 17) ^ rotr32(w[i-2], 19)  ^ (w[i-2] >> 10);
        w[i] = w[i-16] + s0 + w[i-7] + s1;
    }
    uint32_t a=h[0], b=h[1], c=h[2], d=h[3], e=h[4], f=h[5], g=h[6], hh=h[7];
    for (int i = 0; i < 64; i++) {
        uint32_t S1 = rotr32(e, 6) ^ rotr32(e, 11) ^ rotr32(e, 25);
        uint32_t ch = (e & f) ^ ((~e) & g);
        uint32_t t1 = hh + S1 + ch + K[i] + w[i];
        uint32_t S0 = rotr32(a, 2) ^ rotr32(a, 13) ^ rotr32(a, 22);
        uint32_t maj = (a & b) ^ (a & c) ^ (b & c);
        uint32_t t2 = S0 + maj;
        hh=g; g=f; f=e; e=d+t1; d=c; c=b; b=a; a=t1+t2;
    }
    h[0]+=a; h[1]+=b; h[2]+=c; h[3]+=d; h[4]+=e; h[5]+=f; h[6]+=g; h[7]+=hh;
}

static uint64_t be64(const uint8_t *p) {
    return ((uint64_t)p[0]<<56)|((uint64_t)p[1]<<48)|((uint64_t)p[2]<<40)|((uint64_t)p[3]<<32)|
           ((uint64_t)p[4]<<24)|((uint64_t)p[5]<<16)|((uint64_t)p[6]<<8)|(uint64_t)p[7];
}

int main(uint64_t hartid) {
    if (hartid != 0) return 0;

    for (uint32_t i = 0; i < 4096; i++) g_buf[i] = (uint8_t)(i * 37U + 13U);

    puts_uart("\n=== AR-Tile Bulk Throughput Benchmark ===\n");

    const uint32_t sizes[3] = { 64, 1024, 4096 };
    for (int s = 0; s < 3; s++) {
        uint32_t n = sizes[s];
        uint64_t t0, t1;
        t0 = rdcycle(); uint32_t r_sw  = sw_crc32c(g_buf, n);  t1 = rdcycle(); uint64_t c_sw  = t1 - t0;
        t0 = rdcycle(); uint32_t r_hw1 = hw1_crc32c(g_buf, n); t1 = rdcycle(); uint64_t c_hw1 = t1 - t0;
        t0 = rdcycle(); uint32_t r_hw8 = hw8_crc32c(g_buf, n); t1 = rdcycle(); uint64_t c_hw8 = t1 - t0;

        puts_uart("CRC "); put_u64(n); puts_uart("B | SW="); put_u64(c_sw);
        puts_uart(" | HW1="); put_u64(c_hw1);
        puts_uart(" | HW8="); put_u64(c_hw8);
        puts_uart(" | HW8_x="); put_u64(c_sw / (c_hw8 ? c_hw8 : 1));
        puts_uart((r_sw == r_hw1 && r_sw == r_hw8) ? " | OK\n" : " | FAIL\n");
    }

    // SHA-256: 4 blocks (256 B) SW vs HW comparison
    uint32_t sh[8] = {
        0x6a09e667,0xbb67ae85,0x3c6ef372,0xa54ff53a,
        0x510e527f,0x9b05688c,0x1f83d9ab,0x5be0cd19
    };
    uint64_t t0 = rdcycle();
    for (int b = 0; b < 4; b++) sw_sha256_compress(sh, g_buf + b * 64);
    uint64_t sw_sha = rdcycle() - t0;

    t0 = rdcycle();
    SHA_CTRL[0] = 1ULL;
    for (int b = 0; b < 4; b++) {
        for (int w = 0; w < 8; w++) SHA_BLK[w] = be64(g_buf + b * 64 + w * 8);
        SHA_CTRL[0] = 2ULL;
        while ((SHA_STAT[0] & 2ULL) == 0ULL) { }
    }
    uint64_t hw_d[4];
    for (int i = 0; i < 4; i++) hw_d[i] = SHA_DIG[i];
    SHA_CTRL[0] = 4ULL;
    uint64_t hw_sha = rdcycle() - t0;

    int sha_ok = 1;
    for (int i = 0; i < 4; i++) {
        uint64_t exp = ((uint64_t)sh[i*2] << 32) | (uint64_t)sh[i*2+1];
        if (hw_d[i] != exp) sha_ok = 0;
    }

    puts_uart("SHA256 256B (4 blk) | SW="); put_u64(sw_sha);
    puts_uart(" | HW="); put_u64(hw_sha);
    puts_uart(" | HW_x="); put_u64(sw_sha / (hw_sha ? hw_sha : 1));
    puts_uart(sha_ok ? " | OK\n" : " | FAIL\n");

    return 0;
}
