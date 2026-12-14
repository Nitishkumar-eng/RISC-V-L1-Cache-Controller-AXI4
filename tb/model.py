"""Independent architectural memory and ordered-list LRU oracle."""
import sys
from random import Random
from pathlib import Path

def generate(kb,ways,wb):
    sets=kb*64//ways
    rng=Random(73)
    lru=[[] for _ in range(sets)]
    dirty=set()
    memory=[0x51ab0000^i for i in range(16384)]
    backing=memory.copy()
    trace=[]
    def access(word,mask=0,data=0):
        line=word//4
        row=lru[line%sets]
        hit=line in row
        evict=False
        dest=0
        if hit:
            row.remove(line)
        elif len(row)==ways:
            old=row.pop()
            if old in dirty:
                evict=True
                dest=0x80000000+old*16
                backing[old*4:old*4+4]=memory[old*4:old*4+4]
                dirty.remove(old)
        row.insert(0,line)
        if mask:
            lanes=sum(255<<(8*b) for b in range(4) if mask>>b&1)
            memory[word]=(memory[word]&~lanes)|(data&lanes)
            if wb:
                dirty.add(line)
            else:
                dest=0x80000000+word*4
                backing[word]=memory[word]
        trace.append((0x80000000+word*4,mask,data,memory[word],int(hit),int(evict),dest))
    for i in range(ways):
        access(i*sets*4,15,i+1)
    access(0)
    access(ways*sets*4,15,0xdeadcafe)
    for i in range(ways+1):
        access(i*sets*4)
    for i in range(1200):
        word=rng.choice([rng.randrange(128),rng.randrange(16384),rng.randrange(ways+2)*sets*4])
        access(word,rng.randrange(1,16) if rng.randrange(2) else 0,rng.getrandbits(32))
    # Stream a disjoint full working set twice to force all older dirty data out.
    for i in range(2*sets*ways):
        access(i*4)
    for line in list(dirty):
        for i in range(1,ways+1):
            access(((line+i*sets)%4096)*4)
    assert not dirty and backing==memory
    base=Path("build/cache")
    (base/"trace.txt").write_text("".join(" ".join(f"{v:x}" for v in t)+"\n" for t in trace))
    (base/"final.hex").write_text("".join(f"{v:08x}\n" for v in backing))

if __name__=="__main__":
    generate(*map(int,sys.argv[1:]))
