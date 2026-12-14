"""Generate firmware literals and independent two-layer integer predictions."""
from pathlib import Path
from random import Random
from subprocess import run
from struct import iter_unpack

rng = Random(2027)
words, expected, assembly = [], [], []


def pack(values):
    return sum((v & 255) << (8*i) for i,v in enumerate(values))


def layer(shift):
    columns = [[rng.randint(-7,7) for _ in range(4)] for _ in range(4)]
    biases = [rng.randint(-16,16) for _ in range(4)]
    words.extend([pack(c) for c in columns] + biases + [shift])

    def apply(x, relu):
        def quantize(n):
            magnitude = (abs(n)+(1<<(shift-1))) >> shift
            return max(0 if relu else -128,min(127,-magnitude if n<0 else magnitude))
        return [quantize(biases[j]+sum(x[i]*columns[i][j] for i in range(4))) for j in range(4)]
    return apply


for model in range(2):
    hidden, output = layer(3), layer(2)
    for i,w in enumerate(words[-18:]):
        assembly += [f'li t0,0x{w & 0xffffffff:08x}',f'sw t0,{4*i}(a0)']
    assembly.append('jal ra,configure')
    for vector in [[0]*4,[-128,127,0,1]]+[[rng.randint(-128,127) for _ in range(4)] for _ in range(6)]:
        assembly += [f'li a5,0x{pack(vector):08x}','jal ra,infer']
        expected.append(pack(output(hidden(vector,True),False)))

def save(name,data):
    Path('build/'+name+'.hex').write_text(''.join(f'{v&0xffffffff:08x}\n' for v in data))

save('model',words)
save('scores',expected)
Path('build/stimulus.inc').write_text('\n'.join(assembly)+'\n')
for tool,args in [('as','-march=rv32i -mabi=ilp32 edge/firmware.S -o build/edge.o'),
                  ('ld','-m elf32lriscv -Ttext=0 --no-relax -e 0 build/edge.o -o build/edge.elf'),
                  ('objcopy','-O binary -j .text build/edge.elf build/edge.bin')]:
    run(['riscv64-unknown-elf-'+tool]+args.split(),check=True)
rom = [v for v, in iter_unpack('<I',Path('build/edge.bin').read_bytes())]
assert len(rom)<=1024
save('firmware',rom+[0]*(1024-len(rom)))
