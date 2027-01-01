.section .text.boot
.globl _start
_start:
    csrr a0, mhartid
    bnez a0, 2f              # CoreMark runs on hart 0 only; harts 1..3 halt cleanly
    la   sp, _stack_top
    call main
2:  ecall
1:  j    1b
