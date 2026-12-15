# Task 06 — Iterative CORDIC sin/cos (`cordic_sin_cos`)

**Level 2 (medium) · Difficulty: medium**

Implement a rotation-mode CORDIC engine that computes the sine and cosine of
a fixed-point angle in one synthesizable Verilog file. The datapath is
fixed-point with *truncating* arithmetic shifts; the goldens are produced by
the exact same integer recurrence in `tools/gen_golden.py` (embedded verbatim
in the TB), so the check is bit-exact, not tolerance-based.

## Module interface (EXACT — do not rename ports)

```verilog
module cordic_sin_cos (
    input  wire               clk,
    input  wire               rst_n,   // asynchronous active-low reset
    input  wire               start,   // pulse while idle; ignored while busy
    input  wire signed [15:0] angle,   // target angle = radians * 8192
    output wire               busy,    // high from launch edge until done
    output wire               done,    // single-cycle pulse when results valid
    output wire signed [23:0] x_out,   // ~ K*S*cos(angle/8192)
    output wire signed [23:0] y_out    // ~ K*S*sin(angle/8192)
);
```

## Fixed-point format

- Angle: signed 16-bit, radians scaled by 8192 (so ±32768 ≈ ±4 rad). The
  CORDIC convergence cone with 14 iterations is ±Σ atan(2^-i)·8192 = ±14280
  (≈ ±99.8°); all TB angles stay inside it.
- Datapath: signed 24-bit. The starting vector is `(S, 0)` with
  `S = 2^20 = 1048576`. After convergence `x_out ≈ K·S·cos(θ)`,
  `y_out ≈ K·S·sin(θ)` with the CORDIC gain `K = 1.646760` (no
  normalization — the raw registers *are* the contract).

## Iteration semantics (cycle-exact)

For `i = 0 .. 13`, with `d = +1` when `z >= 0` else `-1`:

```
x' = x - d*(y >>> i)        // arithmetic shift, floor toward -inf
y' = y + d*(x >>> i)        // uses the OLD x
z' = z - d*AT[i]             // AT = [6434,3798,2007,1019,511,256,128,64,
                             //        32,16,8,4,2,1]  (atan(2^-i)*8192)
```

One iteration per clock in `S_RUN`. The launch edge loads `(S, 0, angle)` and
`i = 0`; iterations run on the next 14 edges; on the 14th (`i == 13`) the
final state is registered together with a single-cycle `done` pulse and the
FSM returns to idle. `start` asserted while `busy` must be ignored.

## Reset / handshake contract

- Asynchronous active-low reset: all registers (state, x, y, z, i, done) → 0.
- `busy` is combinational from the state register: high from the launch edge
  until the done edge (inclusive of the iteration edges).
- `done` is a registered pulse exactly one cycle wide; `x_out`/`y_out` hold
  their values afterwards until the next launch.

## Implementation constraints

- Single file, synthesizable Verilog; module name `cordic_sin_cos`; ports
  exact. `` `timescale 1ns/1ps `` at the top; clean under
  `verilator --lint-only -Wall`.
- The TB replays 5 golden angles (0°, +30°, −45°, +75°, −90°) from
  `tools/gen_golden.py`; operation #2 additionally hammers `start` while busy
  to prove it is ignored. Fully deterministic (no randomness). Any mismatch or
  watchdog timeout ends with `$fatal(1, ...)`; success prints `PASS`.