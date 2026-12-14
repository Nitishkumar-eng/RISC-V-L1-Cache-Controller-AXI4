    # Private cacheable RAM. Three lines alias set zero at 1 KiB / 2 ways.
    lui s0,0x80000
    li s1,0x12345678
    sw s1,0(s0)
    li t1,0xab
    sb t1,1(s0)
    li s1,0x1234ab78
    lw t0,0(s0)
    bne t0,s1,fail
    lw t0,512(s0)
    lw t0,1024(s0)
    lw t0,0(s0)
    bne t0,s1,fail
    # Leave a dirty line resident throughout DMA and APB activity.
    sw s1,4(s0)
