# Task 08 — AXI4-Lite slave (`axi4_lite_slave`)

**Level 3 (hard) · Difficulty: hard**

Implement a minimal AXI4-Lite slave peripheral with a 4-register memory map,
byte-strobed writes, and proper `OKAY`/`SLVERR` responses. The testbench is a
protocol-level shadow model: it drives deterministic directed transactions
(and checks every channel handshake) against expected values computed in the
TB itself — no external goldens needed.

## Module interface (EXACT — do not rename ports)

```verilog
module axi4_lite_slave (
    input  wire        clk,
    input  wire        rst_n,   // asynchronous active-low reset
    // write address channel
    input  wire [7:0]  awaddr,
    input  wire        awvalid,
    output wire        awready,
    // write data channel
    input  wire [31:0] wdata,
    input  wire [3:0]  wstrb,
    input  wire        wvalid,
    output wire        wready,
    // write response channel
    output wire [1:0]  bresp,
    output wire        bvalid,
    input  wire        bready,
    // read address channel
    input  wire [7:0]  araddr,
    input  wire        arvalid,
    output wire        arready,
    // read data channel
    output wire [31:0] rdata,
    output wire [1:0]  rresp,
    output wire        rvalid,
    input  wire        rready
);
```

## Memory map (word-aligned byte addresses only)

| Address | Register | Reset value |
|---------|----------|-------------|
| `0x00`  | R0       | `32'h00000000` |
| `0x04`  | R1       | `32'hFFFFFFFF` |
| `0x08`  | R2       | `32'h12345678` |
| `0x0C`  | R3       | `32'h9ABCDEF0` |

An access is **mapped** iff `addr[7:4] == 4'b0000 && addr[1:0] == 2'b00`
(exactly the four table addresses). Everything else — out-of-range or
byte-unaligned — must receive `SLVERR` (`2'b01`) and must not modify any
register. Mapped accesses respond `OKAY` (`2'b00`).

## Channel contract

- **Writes:** `awready` is high whenever the write FSM is idle (it must not
  depend combinationally on `awvalid`). The slave may accept AW and W in any
  order / simultaneously; `wstrb[i]` enables byte *i* of the write (little
  endian: `wstrb[0]` → `wdata[7:0]`). `bvalid`/`bresp` are registered, held
  until the `bvalid && bready` handshake, then dropped for one idle cycle
  before the next AW.
- **Reads:** independent FSM; `arready` high when the read FSM is idle.
  `rvalid`/`rdata`/`rresp` are registered and held until `rvalid && rready`.
  Unmapped reads return `rdata = 0` with `SLVERR`.
- Reads and writes may proceed concurrently; the register file has one write
  port and one read port.

## Reset / determinism

- Asynchronous active-low reset clears both FSMs, all control registers, and
  loads the reset values above.
- Fully synthesizable Verilog, single file, module `axi4_lite_slave`, ports
  exact, `` `timescale 1ns/1ps ``, clean under `verilator --lint-only -Wall`.

## Testbench

Directed self-checking sequence: idle-handshake checks after reset; reads of
all four registers against reset values; full-word writes + readbacks;
partial-strobe writes (`0011`, `1100`, `0000`); a write with AW and W
separated by an idle gap (split ordering); unmapped (`0x10`) and unaligned
(`0x05`/`0x03`) accesses expecting `SLVERR` with no state change; final
readback of the whole map against the TB shadow model. Any mismatch, missing
handshake, or watchdog timeout ends with `$fatal(1, ...)`; success prints
`PASS`.