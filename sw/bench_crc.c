// SPDX-License-Identifier: Apache-2.0
// AR-Tile v1.0 — Live Bare-Metal Benchmark: Hardware vs Software CRC32C

#include <stdint.h>

#define UART_TX    ((volatile uint8_t  *)0x10000000UL)
#define CRC_INIT   ((volatile uint64_t *)0x20000000UL)
#define CRC_DATA   ((volatile uint64_t *)0x20000008UL)
#define CRC_RESULT ((volatile uint64_t *)0x20000010UL)
#define CRC_DATA64 ((volatile uint64_t *)0x20000018UL)

static inline uint64_t rdcycle(void) {
    uint64_t c;
    __asm__ volatile ("csrr %0, mcycle" : "=r"(c));
    return c;
}

static void putc_uart(char c) {
    *UART_TX = (uint8_t)c;
}

static void puts_uart(const char *s) {
    while (*s) putc_uart(*s++);
}

static void put_hex32(uint32_t v) {
    const char *hex = "0123456789ABCDEF";
    puts_uart("0x");
    for (int i = 28; i >= 0; i -= 4) {
        putc_uart(hex[(v >> i) & 0xF]);
    }
}

static void put_u64(uint64_t v) {
    char buf[24];
    int i = 0;
    if (v == 0) { putc_uart('0'); return; }
    while (v > 0) {
        buf[i++] = (char)('0' + (v % 10));
        v /= 10;
    }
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

static uint32_t hw_crc32c(const uint8_t *data, uint32_t len) {
    *CRC_INIT = 0xFFFFFFFFULL;
    for (uint32_t i = 0; i < len; i++) {
        *CRC_DATA = (uint64_t)data[i];
    }
    return (uint32_t)(*CRC_RESULT);
}

static uint32_t hw_crc32c_8b(const uint8_t *data, uint32_t len) {
    *CRC_INIT = 0xFFFFFFFFULL;
    uint32_t i = 0;
    for (; i + 8 <= len; i += 8) {
        uint64_t w;
        __builtin_memcpy(&w, data + i, 8);
        *CRC_DATA64 = w;
    }
    for (; i < len; i++) {
        *CRC_DATA = (uint64_t)data[i];
    }
    return (uint32_t)(*CRC_RESULT);
}

int main(uint64_t hartid) {
    if (hartid != 0) return 0;

    const uint8_t vec[] = "123456789";
    uint64_t t0, t1, sw_cyc, hw_cyc, hw8_cyc;

    puts_uart("\n=== AR-Tile RV64 Live SoC Boot OK ===\n");

    t0 = rdcycle();
    uint32_t sw_val = sw_crc32c(vec, 9);
    t1 = rdcycle();
    sw_cyc = t1 - t0;

    t0 = rdcycle();
    uint32_t hw_val = hw_crc32c(vec, 9);
    t1 = rdcycle();
    hw_cyc = t1 - t0;

    t0 = rdcycle();
    uint32_t hw8_val = hw_crc32c_8b(vec, 9);
    t1 = rdcycle();
    hw8_cyc = t1 - t0;

    puts_uart("SW  CRC32C:    "); put_hex32(sw_val);
    puts_uart(" | cycles="); put_u64(sw_cyc); puts_uart("\n");

    puts_uart("HW1 CRC32C:    "); put_hex32(hw_val);
    puts_uart(" | cycles="); put_u64(hw_cyc); puts_uart("\n");

    puts_uart("HW8 CRC32C:    "); put_hex32(hw8_val);
    puts_uart(" | cycles="); put_u64(hw8_cyc); puts_uart("\n");

    if (sw_val == 0xE3069283U && hw_val == 0xE3069283U && hw8_val == 0xE3069283U) {
        puts_uart("MATCH: PASS (IEEE Castagnoli 0xE3069283)\n");
        puts_uart("SPEEDUP (HW8 vs SW): "); put_u64(sw_cyc / (hw8_cyc ? hw8_cyc : 1));
        puts_uart("x faster\n");
    } else {
        puts_uart("MATCH: FAIL\n");
    }

    return 0;
}
