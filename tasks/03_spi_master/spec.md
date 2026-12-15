# Task 03 — SPI master mode 0 (`spi_master`)

**Level 1 (basic logic) · Difficulty: easy**

Implement an SPI master, mode 0 (CPOL=0, CPHA=0), MSB-first, in one
synthesizable Verilog file. SCLK timing is **cycle-exact** and checked by the
self-checking testbench with a MOSI→MISO loopback.

## Module interface (EXACT — do not rename ports)

```verilog
module spi_master #(
    parameter integer CLK_DIV = 8   // clk cycles per SCLK half-period, >= 1
) (
    input  wire       clk,
    input  wire       rst_n,     // asynchronous active-low reset
    input  wire       start,     // pulse; ignored while busy
    input  wire [7:0] tx_data,
    output reg        busy,
    output reg        sclk,      // idle LOW (CPOL=0)
    output reg        mosi,
    input  wire       miso,      // sampled on every SCLK rising edge (CPHA=0)
    output reg  [7:0] rx_data
);
```

## Cycle-exact protocol

Let `t0` be the rising clk edge sampling `start && !busy`, `D = CLK_DIV`.

- At `t0`: `busy<=1`, `mosi<=tx_data[7]`, `sclk` stays 0, internal divider reset.
- SCLK **rises** at clk edges `t0+(2k+1)*D` for `k=0..7`; at each rise the master
  samples `miso` into the LSB of a left-shifting receive register.
- SCLK **falls** at clk edges `t0+(2k+2)*D` for `k=0..6`; at each fall the master
  drives the next MOSI bit (`tx_data[6-k]`).
- At the final fall `t0+16*D`: `busy<=0`, `sclk<=0`, `mosi<=0`, and
  `rx_data` captures the 8 sampled bits.
- `busy` is HIGH for exactly `16*D` clk cycles after `t0` (edges `t0+1 .. t0+16D`).
- A `start` pulse while `busy` is ignored. Reset values: `busy=0, sclk=0,
  mosi=0`. During idle `rx_data` holds its last value.

## Implementation constraints

- Single file, synthesizable Verilog-2001; module name `spi_master`; ports exact.
- `` `timescale 1ns/1ps `` at the top of the file; clean under
  `verilator --lint-only -Wall`.