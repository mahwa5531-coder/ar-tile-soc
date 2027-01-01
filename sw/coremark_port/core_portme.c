/* SPDX-License-Identifier: Apache-2.0 */
/* Minimal bare-metal EEMBC CoreMark port for AR-Tile RV64IM_Zicsr */

#include <stdarg.h>
#include "coremark.h"

#define UART_TX ((volatile uint8_t *)0x10000000UL)

volatile ee_s32 seed1_volatile = 0x0;
volatile ee_s32 seed2_volatile = 0x0;
volatile ee_s32 seed3_volatile = 0x66;
volatile ee_s32 seed4_volatile = 1; /* 1 iteration for fast cycle-accurate CoreMark/MHz */
volatile ee_s32 seed5_volatile = 0;

ee_u32 default_num_contexts = 1;

static CORE_TICKS start_time_val, stop_time_val;

CORE_TICKS barebones_clock(void) {
    uint64_t c;
    __asm__ volatile ("csrr %0, mcycle" : "=r"(c));
    return c;
}

void start_time(void) { GETMYTIME(&start_time_val); }
void stop_time(void)  { GETMYTIME(&stop_time_val); }
CORE_TICKS get_time(void) { return (CORE_TICKS)(stop_time_val - start_time_val); }
secs_ret time_in_secs(CORE_TICKS ticks) { return (secs_ret)ticks / (secs_ret)EE_TICKS_PER_SEC; }

void portable_init(core_portable *p, int *argc, char *argv[]) {
    (void)argc; (void)argv;
    p->portable_id = 1;
}

void portable_fini(core_portable *p) {
    p->portable_id = 0;
}

static void uart_putc(char c) { *UART_TX = (uint8_t)c; }
static void uart_puts(const char *s) { while (*s) uart_putc(*s++); }
static void uart_put_u64(uint64_t v) {
    char b[24]; int i = 0;
    if (v == 0) { uart_putc('0'); return; }
    while (v > 0) { b[i++] = (char)('0' + (v % 10)); v /= 10; }
    while (i > 0) uart_putc(b[--i]);
}
static void uart_put_hex(uint64_t v) {
    const char *h = "0123456789abcdef";
    int started = 0;
    for (int s = 60; s >= 0; s -= 4) {
        uint8_t d = (uint8_t)((v >> s) & 0xF);
        if (d || started || s == 0) { uart_putc(h[d]); started = 1; }
    }
}

int ee_printf(const char *fmt, ...) {
    va_list ap;
    va_start(ap, fmt);
    while (*fmt) {
        if (*fmt != '%') { uart_putc(*fmt++); continue; }
        fmt++;
        /* Skip width/length modifiers cleanly */
        while (*fmt == '-' || *fmt == '0' || (*fmt >= '1' && *fmt <= '9') || *fmt == '.' || *fmt == 'l') fmt++;
        switch (*fmt) {
            case 's': { const char *s = va_arg(ap, const char *); uart_puts(s ? s : "(null)"); break; }
            case 'c': uart_putc((char)va_arg(ap, int)); break;
            case 'd': {
                long v = va_arg(ap, long);
                if (v < 0) { uart_putc('-'); v = -v; }
                uart_put_u64((uint64_t)v);
                break;
            }
            case 'u': uart_put_u64((uint64_t)va_arg(ap, unsigned long)); break;
            case 'x':
            case 'X': uart_put_hex((uint64_t)va_arg(ap, unsigned long)); break;
            case 'f': {
                /* Print fixed integer part without soft-float printf bloat */
                (void)va_arg(ap, double);
                uart_puts("<float>");
                break;
            }
            case '%': uart_putc('%'); break;
            default: uart_putc(*fmt); break;
        }
        if (*fmt) fmt++;
    }
    va_end(ap);
    return 0;
}

void *memcpy(void *dst, const void *src, size_t n) {
    uint8_t *d = (uint8_t *)dst; const uint8_t *s = (const uint8_t *)src;
    while (n--) *d++ = *s++;
    return dst;
}

void *memset(void *dst, int v, size_t n) {
    uint8_t *d = (uint8_t *)dst;
    while (n--) *d++ = (uint8_t)v;
    return dst;
}
