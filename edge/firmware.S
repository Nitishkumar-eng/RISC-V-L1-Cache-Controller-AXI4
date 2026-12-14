# x10 = model SRAM, x11 = DMA/AI CSRs, x12 = GPIO
    lui a0,0x10
    lui a1,0x30
    lui a2,0x40000
    lui a3,0x40001
    lui a4,0x40002
    li t0,-1
    sw t0,4(a2)
    li t0,10
    sw t0,0(a3)
    li t0,5
    sw t0,8(a3)
    .include "build/stimulus.inc"
    lw t0,12(a3)
    beqz t0,fail
    li t0,1
    sw t0,12(a3)
    ebreak
fail:
    .word 0xffffffff

# Called after the CPU writes all 18 words of a layer pair.
configure:
    li t0,1
    sw t0,0(a1)
1:  lw t0,0(a1)
    andi t1,t0,16
    bnez t1,fail
    andi t1,t0,2
    beqz t1,1b
    ret

# a5 holds four packed INT8 features.
infer:
    sw a5,4(a1)
2:  lw t0,0(a1)
    andi t1,t0,16
    bnez t1,fail
    andi t1,t0,8
    beqz t1,2b
    lw t2,8(a1)
    sw t2,0(a4)
    lw t3,0(a4)
    bne t2,t3,fail
    sw t3,0(a2)
    ret
