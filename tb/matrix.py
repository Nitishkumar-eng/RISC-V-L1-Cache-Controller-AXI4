from model import generate
from subprocess import run,check_output
from pathlib import Path
import csv,itertools
base=Path("build/cache")
base.mkdir(parents=True,exist_ok=True)
with (base/"matrix.csv").open("w") as f:
    rows=csv.writer(f,lineterminator="\n")
    rows.writerow("KiB ways write_back requests hits dirty_evictions reads writes cycles".split())
    for kb,w,b in itertools.product(range(1,9),[1,2,4],[0,1]):
        generate(kb,w,b)
        run(["iverilog","-g2012","-Itb","-s","test",f"-Ptest.KB={kb}",
             f"-Ptest.WAYS={w}",f"-Ptest.WB={b}","-o",str(base/"test"),
             "rtl/l1_cache.sv","tb/ram.sv","tb/test.sv"],check=True)
        log=check_output(["vvp",str(base/"test")],text=True,timeout=90)
        assert "ERROR_PATHS_OK" in log and log.startswith("PASS ")
        print(log.splitlines()[0],flush=True)
        rows.writerow(log.splitlines()[0].split()[1:])
