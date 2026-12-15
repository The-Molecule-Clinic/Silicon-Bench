# Task 04 — Round-robin arbiter (`arbiter_rr`)

**Level 2 (medium) · Difficulty: medium**

Implement a parameterized round-robin arbiter in one synthesizable Verilog
file. Outputs are **registered** (1-cycle latency from sampling `req`).

## Module interface (EXACT — do not rename ports)

```verilog
module arbiter_rr #(
    parameter integer N = 4     // number of requesters, N >= 2
) (
    input  wire         clk,
    input  wire         rst_n,  // asynchronous active-low reset
    input  wire [N-1:0] req,
    output reg  [N-1:0] gnt,    // one-hot grant when vld, else 0
    output reg          vld     // 1 whenever a grant was issued this cycle
);
```

## Semantics (cycle-exact)

Maintain a priority pointer `p` (index of the last granted requester).

- **Reset**: `p <= N-1`, `gnt <= 0`, `vld <= 0`.
- At every rising clk edge, scan `j = 1..N` and consider indices
  `idx = (p + j) mod N` in that order; the first `idx` with `req[idx] == 1`
  is selected:
  - if a requester is selected: `gnt <= (1 << idx)` (one-hot), `vld <= 1`,
    `p <= idx`;
  - else: `gnt <= 0`, `vld <= 0`, `p` unchanged.

Consequences the testbench checks: with `p` initialized to `N-1`, the very
first grant for `req = 4'b0101` (N=4) is bit 0, the next is bit 2, then they
alternate; grants rotate fairly under sustained multi-request; `gnt` is
never X/Z and is one-hot exactly when `vld = 1`.

**Note (cycle-exact contract):** the arbiter has no handshake or enable — it
makes a decision at *every* rising edge while `rst_n = 1`, including edges
where `req` is unchanged. A testbench must therefore account for exactly one
decision per posedge (drive after the previous check, then sample).

## Implementation constraints

- Single file, synthesizable Verilog; module name `arbiter_rr`; ports exact.
- `` `timescale 1ns/1ps `` at the top; clean under `verilator --lint-only -Wall`.
- The TB drives directed sequences and a deterministic pseudo-random stress
  (200 cycles) against an independent golden model.