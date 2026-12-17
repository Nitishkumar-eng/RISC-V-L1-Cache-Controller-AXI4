# ![Configurable RISC-V L1 data cache with AXI4 memory · 85,616 requests checked](docs/overview.svg)

[![L1 verification and placement](https://github.com/Nitishkumar-eng/RISC-V-L1-Cache-Controller-AXI4/actions/workflows/cache.yml/badge.svg?branch=main)](https://github.com/Nitishkumar-eng/RISC-V-L1-Cache-Controller-AXI4/actions/workflows/cache.yml) [![MIT](https://img.shields.io/badge/license-MIT-087f70)](LICENSE)

**[Compare capacity, associativity and write policy across 48 configurations](reports/matrix.csv)**  
[DMA contract](#processor-and-dma-contract) · [Run locally](#reproduce) · [Engineering portfolio](https://github.com/Nitishkumar-eng)

[Controller RTL](rtl/l1_cache.sv) · [Edge SoC](edge/edge_soc.sv) · [Python oracle](tb/model.py) · [UVM](tb/uvm.sv) · [48 configurations](reports/matrix.csv)

This standalone repository includes the [RV32I processor and Edge AI integration](edge/) from the [processor project](https://github.com/Nitishkumar-eng/RISC-V-Dynamic-Branch-Prediction/tree/8c5d087a7eb6318a4fbafa5c4f3302435b65856a). No second checkout is required for simulation. Run **`make test`** to reproduce the configuration matrix, SoC checks and waveform.

The RV32I core accesses external data RAM through a blocking cache. The integration keeps instruction fetch on ROM and routes DMA staging and peripheral traffic around the cache. The firmware test evicts a modified word, reloads it and retains another dirty word across two model uploads.

| Verification | Details |
|---|---|
| Run locally | `make cache-test cache-edge` from the repository root after [setup](#reproduce) |
| Regression | 85,616 scored requests across 48 configurations, with separate error tests |
| Scope | One clock, one requesting core, one transaction in flight, private data RAM |

## Architecture

```mermaid
flowchart TD
    ROM[Instruction ROM] --> CPU[RV32I core]
    CPU --> D{Data address}
    D -->|Private RAM| L[Tag lookup and LRU]
    L -->|Hit| C[Complete CPU access]
    L -->|Miss| V{Dirty victim}
    V -->|Yes| W[AXI4 writeback]
    W -->|Write response| F[Four-beat refill]
    V -->|No| F
    F --> C
    D -->|Uncached| B[DMA staging SRAM]
    B --> P[Pravaha DMA]
    P --> N[INT8 network]
    D -->|MMIO| A[AXI4-Lite to APB4]
    D -->|Control and scores| N
```

The diagram shows the write-back data path. Write-through stores also wait for a successful single-beat AXI write response before committing the updated cache line.

The [lowRISC Ibex instruction cache](https://ibex-core.readthedocs.io/en/latest/03_reference/icache.html) informed the separation between lookup, fill buffering and allocation. Ibex accommodates speculative instruction fetch and multiple pending fills. This implementation uses a single demand-driven fill buffer for a stallable load/store interface. Stores require byte merging, dirty ownership and explicit write completion. Only the completed, error-free line becomes visible.

| Parameter | Supported values | Integrated default |
|---|---|---|
| KB | Every integer from 1 to 8 KiB of data | 1 |
| WAYS | 1 direct-mapped, 2 or 4 set-associative | 2 |
| WB | 0 write-through, 1 write-back | 1 |

Both policies allocate on a store miss. Each 16-byte line holds four 32-bit words. Address bits 3:2 select the word. The set index is the line number modulo the number of sets (64 × KB / WAYS). Storing the entire 28-bit line number simplifies eviction at irregular capacities. Non-power-of-two modulo logic can cost additional hardware. Only the default configuration was placed.

Each set prefers its first invalid entry. Otherwise the largest age identifies the least recently used way. A successful access moves its way to rank zero and increments previously more recent ways. Failed accesses leave replacement order unchanged.

## Processor and DMA contract

Compile the SoC with `EDGE_L1` and include [l1_cache.sv](rtl/l1_cache.sv) to expose the external memory port. The original build retains its existing pinout. The CPU holds its aligned address, store data and byte mask while waiting. Loads return a full word for extraction by the core. Store masks come from the pending instruction before retirement. The integration freezes retirement during a miss.

| Address range | Destination | Cache behavior |
|---|---|---|
| 0x80000000–0x8000FFFF | External 64 KiB RAM | Cacheable |
| 0x00010000–0x0001007F | Model staging SRAM | Uncached, CPU writes blocked while DMA owns it |
| 0x00020000 | Accelerator configuration aperture | DMA destination only |
| 0x00030000, +4, +8 | Control, features, scores | Uncached |
| 0x40000000–0x4000FFFF | APB window | Uncached, decoded by peripherals |

DMA safety relies on disjoint physical storage. Pravaha reads the staging RAM directly. There is no cached alias of the buffer. Software must finish staging before starting DMA and wait for completion before overwriting the buffer. The design has no snooper or software cache maintenance instruction. Extending DMA to private RAM requires a new ownership and clean/invalidate protocol. Reset invalidates lines and discards unflushed dirty data.

## AXI4 traffic and recovery

The controller uses the single-ID AXI4 memory subset with separate address, data and response handshakes. ID and optional attributes are omitted. Integrators must provide constant matching IDs, normal-memory attributes and inactive lock signals where the fabric requires those ports. All transactions use aligned 32-bit INCR beats. A 16-byte aligned line burst cannot cross a 4 KiB boundary.

- A dirty miss sends AWLEN=3 and four full-strobe W beats. The sender tracks AW and W independently. It waits for B before issuing ARLEN=3.
- Write-through sends AWLEN=0 and the original byte strobes. The cache retains its prior contents on a failed write.
- A failed writeback keeps the dirty victim available for retry. A failed refill leaves the old line intact. Early RLAST fails the operation. A missing fourth-beat RLAST enters drain until a final beat arrives. Progress requires an eventually responsive subordinate.
- The standalone controller signals a failed completion through ready and error. The SoC latches bus_error and stops the faulting access until reset. The core has no memory exception handler.

### Dirty eviction waveform

![Dirty line writeback and refill, sampled from the integrated firmware run](reports/dirty.svg)

The [firmware probe](tb/probe.S) writes 0x12345678 then changes byte one to 0xAB. Three addresses spaced 512 bytes apart collide in set zero. The trace shows 0x80000000 being written back before 0x80000400 is fetched. Reloading the original word must return 0x1234AB78. The plot samples bus levels before rising edges. A beat counts only when both VALID and READY are high.

## Verification evidence

The [Python oracle](tb/model.py) keeps functional memory, backing RAM and an ordered list per set. The [SystemVerilog test](tb/test.sv) checks read data, hit/miss, refill, dirty eviction, write address and transaction counts. The [RAM model](tb/ram.sv) introduces deterministic stalls, checks held payloads and accepts write data before its address. The suite forces conflicting lines out and checks all 16,384 words in RAM. Read-response failures, failed dirty evictions and rejected write-through stores are tested separately.

| 1 KiB, 2 ways | Requests | Hits | Refills | AXI write transactions | Cycles |
|---|---:|---:|---:|---:|---:|
| Write-through | 1,335 | 542 | 793 | 619 | 18,962 |
| Write-back | 1,335 | 542 | 793 | 423 | 20,161 |

Write-back issued 31.7% fewer write transactions here but consumed more cycles. Each dirty eviction transfers four beats, while write-through sends one. This conflict-heavy test includes forced eviction and per-request testbench overhead. The trace varies by geometry, so compare policies within the same geometry. These counts are separate from CPU execution time.

- [Verilator UVM](reports/uvm.txt) replayed the default trace through a virtual CPU interface and analysis subscriber. The clean run reported zero errors and fatals. A second run flipped one observed bit at access three and the scoreboard caught exactly one mismatch.
- [RTL](reports/edge.log) and [zero-delay mapped-cache simulation](reports/gate.log) produced identical results. The integrated test took 1,120 cycles with 362 stalls, four hits, four misses and one dirty eviction. It verified 36 DMA configuration words, four DMA bursts and 16 GPIO scores. The rest of the SoC remains RTL in the mapped-cache test.
- The [original processor regression](https://github.com/Nitishkumar-eng/RISC-V-Dynamic-Branch-Prediction/actions/runs/49240068571) runs separately, including differential checks and trained inference on the original memory path.

## Implementation estimates

| Default cache only, Nangate45 typical | Cell area | Setup slack at 10 ns |
|---|---:|---:|
| [Yosys and ABC](reports/metric.log), [OpenSTA](reports/path.rpt) | 92,876.826 µm² | +7.90449 ns |
| [OpenROAD detailed placement](reports/placement.rpt) | 93,352.43 µm² | +7.20036 ns |

Storage maps to flip-flops and multiplexers. The mapper uses ABC buffering and sizing to handle the large fanout. OpenROAD inserted 273 additional buffers during repair. The clock is ideal with 0.10 ns uncertainty, 0.5 ns I/O delays and 5 fF output loads. Placement uses estimated wire parasitics. These figures exclude SRAM macros, clock-tree synthesis, routing and multi-corner signoff.

## Reproduce

Use Debian trixie and run commands from this repository root. The [workflow](.github/workflows/cache.yml) records the exact UVM commit and Docker setup.

```sh
sudo apt-get update
sudo apt-get install -y make iverilog python3 binutils-riscv64-unknown-elf yosys=0.52-2 opensta curl ca-certificates
make cache-test
make cache-edge
python3 wave.py
make cache-synth
bash gate.sh
```

The plot is written to `build/cache/dirty.svg`. Render before the gate test because both testbenches write `build/edge.vcd`. Synthesis downloads the Liberty library and verifies its SHA-256. With Docker installed, `make cache-place` reruns synthesis and exports a placed DEF. For UVM, use a Python 3.12 virtual environment and a working C++ toolchain.

```sh
python -m pip install verilator==5.48.0
git clone https://github.com/accellera-official/uvm-core.git
git -C uvm-core checkout 78c06547a2a0a29b3dc9dcafae62b75b2ff61544
make cache-uvm
```

Run these targets sequentially because the trace files are shared. The matrix, physical design and UVM jobs run in separate CI workspaces.
