# Task 02 — UART TX 8N1 (`uart_tx`)

**Level 1 (basic logic) · Difficulty: easy**

Implement a UART transmitter in a single synthesizable Verilog file. Frame
timing is **cycle-exact** and checked by the self-checking testbench.

## Module interface (EXACT — do not rename ports)

```verilog
module uart_tx (
    input  wire        clk,
    input  wire        rst_n,      // asynchronous active-low reset
    input  wire        start,      // pulse >=1 cycle; ignored while tx_busy
    input  wire [7:0]  tx_data,
    input  wire [15:0] baud_div,   // clk cycles per bit period, H >= 1
    output reg         tx_busy,
    output reg         tx_line     // idle HIGH
);
```

## Frame format and cycle-exact timing

Let `t0` be the rising clock edge at which `start && !tx_busy` is sampled.
With `H = baud_div`, the frame occupies exactly `10*H` clk cycles:

| Interval (cycles after t0) | tx_line        | tx_busy |
|----------------------------|----------------|---------|
| `[t0, t0+H)`               | 0 (start bit)  | 1       |
| `[t0+(k+1)H, t0+(k+2)H)` for k=0..7 | data bit `tx_data[k]` (LSB first) | 1 |
| `[t0+9H, t0+10H)`          | 1 (stop bit)   | 1       |

At edge `t0+10H` exactly: `tx_busy <= 0`, `tx_line` stays 1. A `start` pulse
sampled while `tx_busy == 1` is ignored. During idle: `tx_line = 1`,
`tx_busy = 0`. Reset values: `tx_busy=0`, `tx_line=1`.

## Implementation constraints

- Single file, synthesizable Verilog-2001, no delays / initial blocks for logic.
- Module name MUST be `uart_tx`; ports exactly as above.
- Clean under `verilator --lint-only -Wall`.
- The testbench sends two frames (different data and dividers, including an odd
  divider), injects a spurious `start` while busy, and checks line levels and
  the exact busy window.