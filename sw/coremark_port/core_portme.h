/* SPDX-License-Identifier: Apache-2.0 */
/* Minimal bare-metal EEMBC CoreMark port for AR-Tile RV64IM_Zicsr */

#ifndef CORE_PORTME_H
#define CORE_PORTME_H

#include <stddef.h>
#include <stdint.h>

#define HAS_FLOAT           0
#define HAS_TIME_H          0
#define USE_CLOCK           0
#define HAS_STDIO           0
#define HAS_PRINTF          0
#define COMPILER_VERSION    "riscv64-unknown-elf-gcc 14.2.0"
#define COMPILER_FLAGS      "-march=rv64im_zicsr -mabi=lp64 -mcmodel=medany -O2"
#define MEM_LOCATION        "STATIC"
#define MEM_METHOD          MEM_STATIC
#define SEED_METHOD         SEED_VOLATILE
#define MULTITHREAD         1
#define USE_PTHREAD         0
#define USE_FORK            0
#define USE_SOCKET          0
#define MAIN_HAS_NOARGC     1
#define MAIN_HAS_NORETURN   0
#define CORE_DEBUG          0

typedef signed short   ee_s16;
typedef unsigned short ee_u16;
typedef signed int     ee_s32;
typedef unsigned int   ee_u32;
typedef uint8_t        ee_u8;
typedef uint64_t       ee_ptr_int;
typedef size_t         ee_size_t;
typedef uint64_t       CORE_TICKS;

#define align_mem(x) (void *)(4 + (((ee_ptr_int)(x) - 1) & ~3))

#define EE_TICKS_PER_SEC   1000000ULL /* 1 MHz nominal -> Score = CoreMark/MHz directly */
#define CORETIMETYPE       CORE_TICKS
#define GETMYTIME(_t)      (*_t = barebones_clock())
#define MYTIMEDIFF(fin, ini) ((fin) - (ini))
#define TIMER_RES_DIVIDER  1
#define SAMPLE_TIME_IMPLEMENTATION 1

typedef struct CORE_PORTABLE_S {
    ee_u8 portable_id;
} core_portable;

CORE_TICKS barebones_clock(void);
void portable_init(core_portable *p, int *argc, char *argv[]);
void portable_fini(core_portable *p);
int  ee_printf(const char *fmt, ...);

extern ee_u32 default_num_contexts;

#endif /* CORE_PORTME_H */
