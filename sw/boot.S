.section .text.boot
.globl _start
_start:
    csrr a0, mhartid         # a0 = hart id (0..N-1)
    la   sp, _stack_top
    slli t0, a0, 14          # 16 KB stack per hart
    sub  sp, sp, t0
    call main
    ecall
1:  j    1b
