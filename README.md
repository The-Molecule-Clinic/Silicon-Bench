# Silicon-Bench

[![DOI](https://zenodo.org/badge/DOI/10.5281/zenodo.25409904.svg)](https://doi.org/10.5281/zenodo.25409904)

**Research use:** Cite the exact [v0.1.0 archive](https://doi.org/10.5281/zenodo.25409904) via [`CITATION.cff`](CITATION.cff).

A compact, local-first benchmark for generating and checking Verilog with language models. Start with one FIFO: the reference check needs no model or cloud account.

![12-second FIFO demo: the reference passes; inverting empty still passes lint but fails simulation.](docs/fifo-demo.gif)

*Replay of actual v0.1.0 verification logs. No model or cloud account required.*

## Quick start

With Python 3.10+, Verilator, Icarus Verilog (including vvp), and Yosys on PATH, run from the checkout root:

    python3 -m silicon_bench.cli verify-tasks 01_sync_fifo

Without a task argument, the same command checks all eight public tasks: FIFO, UART TX, SPI master, round-robin arbiter, pipelined MAC, CORDIC, CRC-32, and an AXI4-Lite register block. Each task includes a specification, a reference design, and a self-checking testbench. The CLI lints, simulates and synthesizes each reference.

## Why simulation matters

```text
Specification + RTL + self-checking testbench
                     |
                     v
          Lint -> Simulation -> Synthesis
```

Actual Quick Start output for the reference FIFO (Verilator 5.052, Icarus Verilog 13.0, Yosys 0.70+post):

```text
[PASS] 01_sync_fifo             lint_dut:OK lint_tb:OK simulate:OK synth:OK 505c/298ff

1/1 tasks OK
```

In a separate negative control, inverting the FIFO's `empty` output passed both lint checks. The same testbench caught the functional bug in simulation:

```text
ERR: stress empty mismatch
```

All eight reference tasks passed lint, simulation, and synthesis in the release check. These are reference-design checks, not model scores.

## Evaluate a local model (optional)

With Ollama running and an installed coding model, replace MODEL with its name:

    python3 -m silicon_bench.cli run --tasks all --model MODEL --no-self-heal

To allow bounded repair based on compiler and simulator feedback, omit the last flag. Keep first-attempt success separate from success after repair. Record the model ID and digest, decoding settings, tool versions and retry limit when sharing a run.

Yosys cell and flip-flop counts are generic synthesis statistics, not silicon area, timing, power, or physical signoff. No language-model score is claimed for this public edition.

## Related work

[NVIDIA VerilogEval](https://research.nvidia.com/publication/2023-09_verilogeval-evaluating-large-language-models-verilog-code-generation) is a larger benchmark in this area. Silicon-Bench focuses on a small, runnable local workflow with synthesis and optional repair.

See LICENSE.
