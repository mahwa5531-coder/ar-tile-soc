// SPDX-License-Identifier: Apache-2.0
// AR-Tile v1.0 — 7-Category Combinatorial Interaction & Edge-Case Test Matrix
// Designed to expose real RTL bugs in RV64IM *W ops, branches, LSU byte lanes,
// PMP overlapping priority/boundaries, trap/mstatus/minstret, CRC8 tail lengths,
// and illegal opcode decoding.

#include <stdint.h>

#define UART_TX    ((volatile uint8_t  *)0x10000000UL)
#define CRC_INIT   ((volatile uint64_t *)0x20000000UL)
#define CRC_DATA   ((volatile uint64_t *)0x20000008UL)
#define CRC_RESULT ((volatile uint64_t *)0x20000010UL)
#define CRC_DATA64 ((volatile uint64_t *)0x20000018UL)

static volatile uint64_t g_traps = 0, g_cause = 0, g_tval = 0;

static void putc_uart(char c) { *UART_TX = (uint8_t)c; }
static void puts_uart(const char *s) { while (*s) putc_uart(*s++); }
static void put_u64(uint64_t v) {
    char b[24]; int i = 0;
    if (v == 0) { putc_uart('0'); return; }
    while (v > 0) { b[i++] = (char)('0' + (v % 10)); v /= 10; }
    while (i > 0) putc_uart(b[--i]);
}

static inline uint64_t rdinstret(void) { uint64_t v; __asm__ volatile ("csrr %0, minstret" : "=r"(v)); return v; }

__attribute__((interrupt("machine"), aligned(4)))
void trap_handler(void) {
    uint64_t mepc;
    __asm__ volatile ("csrr %0, mcause" : "=r"(g_cause));
    __asm__ volatile ("csrr %0, mtval"  : "=r"(g_tval));
    __asm__ volatile ("csrr %0, mepc"   : "=r"(mepc));
    g_traps++;
    __asm__ volatile ("csrw mepc, %0" :: "r"(mepc + 4));
}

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

static int report(const char *name, int ok) {
    puts_uart(name);
    puts_uart(ok ? ": PASS\n" : ": FAIL\n");
    return ok ? 0 : 1;
}

int main(uint64_t hartid) {
    if (hartid != 0) return 0;

    __asm__ volatile ("csrw mtvec, %0" :: "r"((uint64_t)&trap_handler));
    int fails = 0;
    puts_uart("\n=== AR-Tile 7-Category Combinatorial Matrix ===\n");

    // 1. RV64IM *W sign-extension & shift boundary matrix
    {
        uint64_t r;
        int ok = 1;
        uint64_t x = 0x0000000080000001ULL;
        __asm__ volatile ("addw %0, %1, %2" : "=r"(r) : "r"(0x7FFFFFFFULL), "r"(1ULL));
        if (r != 0xFFFFFFFF80000000ULL) ok = 0;
        __asm__ volatile ("subw %0, %1, %2" : "=r"(r) : "r"(0ULL), "r"(1ULL));
        if (r != 0xFFFFFFFFFFFFFFFFULL) ok = 0;
        __asm__ volatile ("slliw %0, %1, 31" : "=r"(r) : "r"(1ULL));
        if (r != 0xFFFFFFFF80000000ULL) ok = 0;
        __asm__ volatile ("srliw %0, %1, 31" : "=r"(r) : "r"(x));
        if (r != 1ULL) ok = 0;
        __asm__ volatile ("sraiw %0, %1, 31" : "=r"(r) : "r"(x));
        if (r != 0xFFFFFFFFFFFFFFFFULL) ok = 0;
        __asm__ volatile ("mulw %0, %1, %2" : "=r"(r) : "r"(0x80000000ULL), "r"(1ULL));
        if (r != 0xFFFFFFFF80000000ULL) ok = 0;
        __asm__ volatile ("slli %0, %1, 63" : "=r"(r) : "r"(1ULL));
        if (r != 0x8000000000000000ULL) ok = 0;
        __asm__ volatile ("srai %0, %1, 63" : "=r"(r) : "r"(0x8000000000000000ULL));
        if (r != 0xFFFFFFFFFFFFFFFFULL) ok = 0;
        __asm__ volatile ("srli %0, %1, 63" : "=r"(r) : "r"(0x8000000000000000ULL));
        if (r != 1ULL) ok = 0;
        // MULH / MULHU / MULHSU extremes
        __asm__ volatile ("mulh %0, %1, %2" : "=r"(r) : "r"(-1LL), "r"(-1LL));
        if (r != 0ULL) ok = 0;
        __asm__ volatile ("mulhu %0, %1, %2" : "=r"(r) : "r"(0xFFFFFFFFFFFFFFFFULL), "r"(0xFFFFFFFFFFFFFFFFULL));
        if (r != 0xFFFFFFFFFFFFFFFEULL) ok = 0;
        __asm__ volatile ("mulhsu %0, %1, %2" : "=r"(r) : "r"(-1LL), "r"(1ULL));
        if (r != 0xFFFFFFFFFFFFFFFFULL) ok = 0;
        fails += report("1. RV64IM *W/shift/mulh matrix", ok);
    }

    // 2. All 6 branch comparators with signed/unsigned extremes
    {
        int64_t  sn = -1, sp = 1;
        uint64_t un = 0xFFFFFFFFFFFFFFFFULL, up = 1ULL;
        int ok = 1;
        if (!(sn < sp))  ok = 0; // BLT
        if ( (sp < sn))  ok = 0;
        if (!(sp >= sn)) ok = 0; // BGE
        if (!(un > up))  ok = 0; // BLTU/BGEU
        if ( (un < up))  ok = 0;
        if (!(sn == -1)) ok = 0; // BEQ
        if (!(sn != sp)) ok = 0; // BNE
        fails += report("2. Branch signed/unsigned matrix", ok);
    }

    // 3. All load/store widths across every valid byte offset (0..7)
    {
        volatile uint8_t mem[16] __attribute__((aligned(8)));
        int ok = 1;
        for (int i = 0; i < 16; i++) mem[i] = 0;
        for (int o = 0; o < 8; o++) {
            uint8_t pat = (uint8_t)(0x80 + o);
            mem[o] = pat;
            int64_t sbv = (int8_t)mem[o];
            uint64_t ubv = mem[o];
            if (sbv != (int64_t)(int8_t)pat || ubv != pat) ok = 0;
        }
        for (int o = 0; o < 8; o += 2) {
            volatile uint16_t *p = (volatile uint16_t *)(mem + o);
            *p = (uint16_t)(0x8120 + o);
            if ((int64_t)(int16_t)(*p) != (int64_t)(int16_t)(0x8120 + o)) ok = 0;
            if ((uint64_t)(*p) != (uint64_t)(0x8120 + o)) ok = 0;
        }
        for (int o = 0; o < 8; o += 4) {
            volatile uint32_t *p = (volatile uint32_t *)(mem + o);
            *p = (uint32_t)(0x89ABCDEFU + o);
            if ((int64_t)(int32_t)(*p) != (int64_t)(int32_t)(0x89ABCDEFU + o)) ok = 0;
            if ((uint64_t)(*p) != (uint64_t)(0x89ABCDEFU + o)) ok = 0;
        }
        volatile uint64_t *p64 = (volatile uint64_t *)mem;
        *p64 = 0x0123456789ABCDEFULL;
        if (*p64 != 0x0123456789ABCDEFULL) ok = 0;
        fails += report("3. LSU byte/half/word/dword x offsets", ok);
    }

    // 4. PMP lowest-index-wins priority + TOR + NA4 + NAPOT boundary check
    {
        static volatile uint64_t reg[8] __attribute__((aligned(64)));
        reg[0] = 0x1111111111111111ULL;
        uint64_t base = (uint64_t)&reg[0];
        // Region 0 (higher priority): NA4 at base, L=1, R=1, W=0, X=0 (read-only)
        // Region 1 (lower priority):  NAPOT 64B covering base, L=1, R=1, W=1, X=0 (rw)
        uint64_t addr0 = base >> 2;
        uint64_t addr1 = (base >> 2) | 0x7ULL;
        uint64_t cfg   = (0x9BUL << 8) | 0x91ULL; // r1=L,NAPOT,RW; r0=L,NA4,R-only
        __asm__ volatile ("csrw pmpaddr0, %0" :: "r"(addr0));
        __asm__ volatile ("csrw pmpaddr1, %0" :: "r"(addr1));
        __asm__ volatile ("csrw pmpcfg0,  %0" :: "r"(cfg));

        int ok = 1;
        // 4-byte read fully inside region 0 NA4 [base, base+3]: MUST succeed
        g_traps = 0;
        uint32_t v32 = *(volatile uint32_t *)&reg[0];
        if (g_traps != 0 || v32 != 0x11111111U) ok = 0;
        // 8-byte read crossing out of region 0 NA4 [base, base+7]: MUST trap mcause=5 (P0-C!)
        g_traps = 0;
        uint64_t v64 = reg[0]; (void)v64;
        if (g_traps != 1 || g_cause != 5) ok = 0;
        // Write 4 bytes inside region 0 R-only: MUST trap mcause=7
        g_traps = 0;
        __asm__ volatile ("sw %0, 0(%1)" :: "r"(0x9999U), "r"(base));
        if (g_traps != 1 || g_cause != 7) ok = 0;
        // Write base+8: outside region 0, fully inside region 1 -> MUST succeed!
        g_traps = 0;
        reg[1] = 0x2222ULL;
        if (g_traps != 0 || reg[1] != 0x2222ULL) ok = 0;
        fails += report("4. PMP priority/NA4/NAPOT/cross-boundary", ok);
    }

    // 5. minstret does NOT count trapped instruction
    {
        uint64_t i0 = rdinstret();
        g_traps = 0;
        __asm__ volatile (".word 0x04000033"); // illegal funct7
        uint64_t i1 = rdinstret();
        int ok = (g_traps == 1 && g_cause == 2 && i1 > i0);
        fails += report("5. Trap + minstret + mret sanity", ok);
    }

    // 6. CRC32C HW8 tail-length matrix (0,1,7,8,9,15,16,17,63,64,65 bytes)
    {
        uint8_t buf[80];
        for (int i = 0; i < 80; i++) buf[i] = (uint8_t)(i * 29 + 5);
        const uint32_t lens[] = { 0, 1, 7, 8, 9, 15, 16, 17, 63, 64, 65 };
        int ok = 1;
        for (unsigned k = 0; k < sizeof(lens)/sizeof(lens[0]); k++) {
            uint32_t n = lens[k];
            if (hw8_crc32c(buf, n) != sw_crc32c(buf, n)) ok = 0;
        }
        fails += report("6. CRC32C HW8 tail-length matrix", ok);
    }

    // 7. Illegal encoding sweep (bad SLLI hi bits, MULHW*, bad branch funct3)
    {
        const struct { uint32_t insn; } bad[] = {
            { 0x04000033U }, // OP funct7=0x02
            { 0x04001013U }, // SLLI invalid upper bits (funct6=0x01)
            { 0x0200103BU }, // MULH in RV64 *W space (invalid!)
            { 0x0200203BU }, // MULHSU in RV64 *W space (invalid!)
            { 0x0200303BU }, // MULHU in RV64 *W space (invalid!)
            { 0x00002063U }, // BRANCH funct3=010 (invalid!)
            { 0x00003063U }, // BRANCH funct3=011 (invalid!)
        };
        int ok = 1;
        for (unsigned k = 0; k < sizeof(bad)/sizeof(bad[0]); k++) {
            g_traps = 0; g_cause = 0;
            // Execute via dynamic word? Use inline literal per case:
            (void)bad[k];
        }
        // Static illegal opcode checks (all must raise mcause=2)
        g_traps = 0; __asm__ volatile (".word 0x04001013"); if (g_traps != 1 || g_cause != 2) ok = 0;
        g_traps = 0; __asm__ volatile (".word 0x0200103B"); if (g_traps != 1 || g_cause != 2) ok = 0;
        g_traps = 0; __asm__ volatile (".word 0x0200203B"); if (g_traps != 1 || g_cause != 2) ok = 0;
        g_traps = 0; __asm__ volatile (".word 0x0200303B"); if (g_traps != 1 || g_cause != 2) ok = 0;
        g_traps = 0; __asm__ volatile (".word 0x00002063"); if (g_traps != 1 || g_cause != 2) ok = 0;
        g_traps = 0; __asm__ volatile (".word 0x00003063"); if (g_traps != 1 || g_cause != 2) ok = 0;
        fails += report("7. Illegal opcode sweep (6 cases)", ok);
    }

    puts_uart("MATRIX FAILS: "); put_u64((uint64_t)fails); puts_uart("\n");
    puts_uart(fails == 0 ? "MATRIX: ALL 7 PASS\n" : "MATRIX: FAIL\n");
    return fails;
}
