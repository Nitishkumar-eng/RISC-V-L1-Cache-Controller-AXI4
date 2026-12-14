from pathlib import Path
from subprocess import run
from struct import iter_unpack
run(["python3","edge/sim/generate.py"],check=True)
code=Path("edge/firmware.S").read_text().replace('    .include "build/stimulus.inc"',
    '    .include "tb/probe.S"\n    .include "build/stimulus.inc"\n    lw t0,4(s0)\n    bne t0,s1,fail')
Path("build/cache/fw.S").write_text(code)
for stage,args in [("as","-march=rv32i -mabi=ilp32 build/cache/fw.S -o build/cache/fw.o"),
                   ("ld","-m elf32lriscv -Ttext=0 --no-relax -e 0 build/cache/fw.o -o build/cache/fw.elf"),
                   ("objcopy","-O binary -j .text build/cache/fw.elf build/cache/fw.bin")]:
    run(["riscv64-unknown-elf-"+stage]+args.split(),check=True)
rom=[w for w, in iter_unpack("<I",Path("build/cache/fw.bin").read_bytes())]
assert len(rom)<=1024
Path("build/cache/fw.hex").write_text("".join(f"{w:08x}\n" for w in rom+[0]*(1024-len(rom))))
