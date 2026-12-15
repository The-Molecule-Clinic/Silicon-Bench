# Task 05 — Pipelined signed MAC (`mac_pipelined`)

**Level 2 (medium) · Difficulty: medium**

Implement a two-stage pipelined signed multiply-accumulate in one
synthesizable Verilog file. The accumulator is 40-bit two's complement; the
saturating output and the sticky overflow flag are checked against a
hard-coded golden trace (`tools/gen_golden.py`, embedded verbatim in the TB).

## Module interface (EXACT — do not rename ports)

```verilog
module mac_pipelined (
    input  wire         clk,
    input  wire         rst_n,  // asynchronous active-low reset
    input  wire [19:0]  a,      // signed operand A (two's complement)
    input  wire [19:0]  b,      // signed operand B (two's complement)
    input  wire         v,      // beat valid: accumulate a*b at this edge
    input  wire         c,      // synchronous clear (priority over v)
    output wire [39:0]  acc,    // 40-bit two's-complement accumulator
    output wire [19:0]  sat,    // acc clamped to [-524288, 524287] (combin.)
    output wire         ovf,    // sticky: acc has ever left the clamp range
    output wire         vld     // v delayed by one cycle (stage-1 valid)
);
```

## Semantics (cycle-exact)

Two pipeline stages, both clocked on the rising edge:

- **Stage 1** registers `p <= a*b` (operands sign-extended to 40 bits; the
  20x20 product is exact in 40-bit two's complement), `v1 <= v`, `c1 <= c`.
- **Stage 2** applies the *registered* (previous-beat) control:
  - if `c1`: `acc <= 0`, `ovf <= 0` — clear wins and any in-flight product
    is discarded, even when `v1 = 1` on the same beat;
  - else if `v1`: `acc <= acc + p` (wraps modulo 2^40) and
    `ovf <= ovf | ((acc + p) outside [-524288, 524287])`;
  - else: hold.
- **Reset** (asynchronous, active-low): `acc`, `ovf`, `p`, `v1`, `c1` → 0.
- `sat` is combinational from the current `acc`: `acc[19:0]` when in range,
  else `20'h7FFFF` (above) / `20'h80000` (below).
- `ovf` is sticky: once set it remains set until a clear beat or reset.

## Latency contract (what the TB checks)

A beat driven before posedge *m* is sampled by stage 1 at edge *m*; its
accumulate becomes visible on `acc`/`sat`/`ovf` after posedge *m+1*. The
testbench therefore checks, at beat *m* (after the edge plus 1 ns settle),
the golden result of beat *m−1* — the expectation arrays are pre-shifted by
one beat. `vld` after edge *m* equals the `v` driven at beat *m* (stage-1
register). `acc`/`sat`/`ovf` hold their values on non-valid, non-clear beats.

## Implementation constraints

- Single file, synthesizable Verilog; module name `mac_pipelined`; ports exact.
- `` `timescale 1ns/1ps `` at the top; clean under `verilator --lint-only -Wall`.
- The TB replays a 15-beat golden trace (positive/negative products, hold,
  clear-priority, sticky overflow) and a 9-beat boundary trace (saturation
  limits ±524288/524287, second clear). Constants are embedded verbatim from
  `tools/gen_golden.py`; the run is fully deterministic (no randomness).