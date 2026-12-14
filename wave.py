"""Extract the dirty miss from make cache-edge, sampling before rising edges."""
from pathlib import Path

keys,values,cycles={}, {}, []
scope=[]
for s in Path("build/edge.vcd").read_text().splitlines():
    if s.startswith("$scope"):
        scope.append(s.split()[2])
    elif s.startswith("$upscope"):
        scope.pop()
    elif s.startswith("$var") and scope==["system_tb","dut","l1"]:
        _,_,width,key,name,*_=s.split()
        if width=="1":
            keys[key]=name
    elif s.startswith("#"):
        ps=int(s[1:])
    elif s and s[0] in "01xz" and s[1:] in keys:
        name=keys[s[1:]]
        if name=="clk" and s[0]=="1":
            cycles.append((ps//1000,values.copy()))
        values[name]=s[0]

start=next(i for i,(_,v) in enumerate(cycles) if v.get("eviction")=="1")
stop=next(i for i,(_,v) in enumerate(cycles) if i>start and v["ready"]=="1")
samples=cycles[start-1:stop+1]
for channel,expected in zip(["aw","w","b","ar","r"],[1,4,1,1,4]):
    assert sum(v[channel+"valid"]==v[channel+"ready"]=="1" for _,v in samples)==expected
names="eviction awvalid awready wvalid wready wlast bvalid bready arvalid arready rvalid rready rlast refill ready".split()
dx=940/len(samples)
svg=['<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1120 590">',
     '<rect width="1120" height="590" fill="#101c30"/>',
     '<g font-family="monospace" fill="#e9f3ff" font-size="15">',
     '<text x="24" y="34" font-size="21">RV32I dirty miss   /   Write back 0x80000000 before filling 0x80000400</text>',
     '<text x="24" y="65">Time (ns)</text>']
for i,(ns,v) in enumerate(samples):
    x=150+i*dx
    svg.append(f'<path stroke="#2e425a" d="M{x:.2f} 80V571"/>')
    if i%2==0:
        svg.append(f'<text x="{x+dx/2:.2f}" y="65" text-anchor="middle">{ns}</text>')
for j,name in enumerate(names):
    y=106+j*32
    color="#ffc786" if j<8 else "#64e2c8" if j<13 else "#9fcaff"
    svg.append(f'<text x="24" y="{y-2}">{name.upper()}</text>')
    path=""
    for i,(_,v) in enumerate(samples):
        value=y-int(v[name])*17
        if not i:
            path=f"M150 {value}"
        elif v[name]!=samples[i-1][1][name]:
            path+=f"H{150+i*dx:.2f}V{value}"
    svg.append(f'<path d="{path}H1090" stroke="{color}" stroke-width="2" fill="none"/>')
Path("build/cache/dirty.svg").write_text("\n".join(svg+["</g></svg>"])+"\n")
