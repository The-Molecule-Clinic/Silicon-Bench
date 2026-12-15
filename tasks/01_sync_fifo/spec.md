# Task 01 — Synchronous FIFO (`sync_fifo`)

**Level 1 (basic logic) · Difficulty: easy**

Implement a synchronous FIFO in a single synthesizable Verilog file. The module
must pass `verilator --lint-only -Wall` and the self-checking testbench
(`iverilog -g2012` + `vvp`) which prints `PASS` on success.

## Module interface (EXACT — do not rename ports)

```verilog
module sync_fifo #(
    parameter DATA_W = 8,
    parameter ADDR_W = 4              // depth = 2**ADDR_W = 16 for defaults
) (
    input  wire              clk,
    input  wire              rst_n,     // asynchronous active-low reset
    input  wire              wr_en,
    input  wire [DATA_W-1:0] wr_data,
    input  wire              rd_en,
    output reg  [DATA_W-1:0] rd_data,   // registered (FWFT-style read: valid 1 cycle after rd_en)
    output wire              full,
    output wire              empty,
    output wire [ADDR_W:0]   level      // occupancy, 0..2**ADDR_W
);
```

## Functional requirements

1. **Reset**: while `rst_n == 0` (asynchronous, active low): `wptr = rptr = 0`,
   `count = 0`, `rd_data = 0`. `empty = 1`, `full = 0`, `level = 0`.
2. **Write**: on a rising clock edge with `wr_en && !full`: `mem[wptr] <= wr_data`;
   `wptr` increments and wraps modulo `2**ADDR_W`; `count` increments.
   Writes asserted while `full` are ignored (no state change).
3. **Read**: on a rising clock edge with `rd_en && !empty`: `rd_data <= mem[rptr]`;
   `rptr` increments and wraps modulo `2**ADDR_W`; `count` decrements.
   Reads asserted while `empty` are ignored.
4. **Simultaneous read+write**: allowed in the same cycle; both pointers advance,
   `count` (and therefore `level`) stays unchanged.
5. **Flags**: `full = (count == 2**ADDR_W)`, `empty = (count == 0)`,
   `level = count`. All three are combinational functions of the registered count.
6. **Ordering**: FIFO order is preserved across pointer wrap-around.

## Implementation constraints

- Single file, synthesizable Verilog-2001 (no delays, no initial blocks for logic).
- Module name MUST be `sync_fifo`; use the parameters above.
- Must be clean under `verilator --lint-only -Wall` (no unused signals, no width
  mismatches).
- The grading testbench instantiates the module with default parameters and also
  exercises wrap-around, the full/empty ignored-operation cases and simultaneous
  read/write.