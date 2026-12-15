#!/bin/sh
# Silicon-Bench task verifier: tools/verify_task.sh <task_dir>
# Stages reference.v as <module>.v (verilator DECLFILENAME-clean), then:
#   1) verilator --lint-only -Wall <module>.v
#   2) verilator --lint-only -Wall <module>.v tb.v --top-module tb
#   3) iverilog -g2012 + vvp (expects PASS, exit 0)
#   4) yosys synth + stat (area/cell counts)
T="$1"
if [ -z "$T" ] || [ ! -f "$T/task.json" ]; then
    echo "usage: verify_task.sh <task_dir with task.json>" >&2
    exit 2
fi
MOD=$(python3 -c "import json,sys;print(json.load(open(sys.argv[1]))['module'])" "$T/task.json")
W=$(mktemp -d)
trap 'rm -rf "$W"' EXIT
cp "$T/reference.v" "$W/$MOD.v"
FAIL=0

echo "== [1/4] verilator lint DUT ($MOD) =="
if verilator --lint-only -Wall "$W/$MOD.v"; then echo "LINT_DUT: OK"; else echo "LINT_DUT: FAIL"; FAIL=1; fi

echo "== [2/4] verilator lint DUT+TB (top=tb) =="
cp "$T/tb.v" "$W/tb.v"
if verilator --lint-only -Wall "$W/$MOD.v" "$W/tb.v" --top-module tb; then echo "LINT_TB: OK"; else echo "LINT_TB: FAIL"; FAIL=1; fi

echo "== [3/4] iverilog simulate =="
cp "$T/reference.v" "$W/dut.v"
if iverilog -g2012 -o "$W/sim" "$W/dut.v" "$W/tb.v" && vvp "$W/sim" > "$W/sim.log" 2>&1; then
    RC=$?
    if grep -q '^PASS' "$W/sim.log"; then echo "SIM: OK (PASS)"; else echo "SIM: FAIL (no PASS)"; tail -5 "$W/sim.log"; FAIL=1; fi
else
    echo "SIM: FAIL (rc!=0)"; tail -5 "$W/sim.log" 2>/dev/null; FAIL=1
fi

echo "== [4/4] yosys synth + stat =="
cat > "$W/synth.tcl" <<EOF
read_verilog -sv $W/$MOD.v
hierarchy -top $MOD
synth -top $MOD
stat
EOF
if yosys -s "$W/synth.tcl" > "$W/yosys.log" 2>&1; then
    grep -A24 'Printing statistics' "$W/yosys.log" | tail -22
    echo "SYNTH: OK"
else
    echo "SYNTH: FAIL"; tail -5 "$W/yosys.log"; FAIL=1
fi

if [ "$FAIL" -eq 0 ]; then echo "VERIFY $MOD: ALL-OK"; else echo "VERIFY $MOD: FAILED"; fi
exit "$FAIL"