"""Yosys synthesis + area statistics for Silicon-Bench modules."""
from __future__ import annotations

import re
import shutil
import subprocess
import tempfile
from dataclasses import dataclass
from pathlib import Path

from .runner import TaskSpec

SYNTH_TIMEOUT_S = 600

# e.g. "      914 cells" / "     1238 wire bits" / "       6   $_ANDNOT_"
_CELLS_RE = re.compile(r"^\s*(\d+)\s+cells\s*$", re.M)
_WIRE_BITS_RE = re.compile(r"^\s*(\d+)\s+wire bits\s*$", re.M)
_PORT_BITS_RE = re.compile(r"^\s*(\d+)\s+port bits\s*$", re.M)
_CELLTYPE_RE = re.compile(r"^\s*(\d+)\s+\$_([A-Za-z0-9_]+)\s*$", re.M)
_SEQ_PREFIXES = ("DFF", "DLATCH", "SR", "LATCH", "ADFF", "SDFF")


@dataclass(frozen=True)
class SynthStat:
    cells: int = 0
    wire_bits: int = 0
    port_bits: int = 0
    seq_cells: int = 0

    @property
    def comb_cells(self) -> int:
        return max(self.cells - self.seq_cells, 0)


@dataclass(frozen=True)
class SynthResult:
    ok: bool
    module: str
    stat: SynthStat | None
    log: str = ""


def _tail(text: str, limit: int = 2000) -> str:
    return text if len(text) <= limit else "..." + text[-limit:]


def parse_stat(text: str) -> SynthStat | None:
    """Extract cell/wire-bit counts from a ``yosys stat`` report block.

    Returns ``None`` when the text carries no statistics block (e.g. the
    synthesis run errored out before ``stat``).
    """
    if "Printing statistics" not in text:
        return None
    cells_m = _CELLS_RE.search(text)
    bits_m = _WIRE_BITS_RE.search(text)
    port_m = _PORT_BITS_RE.search(text)
    seq = sum(
        int(m.group(1))
        for m in _CELLTYPE_RE.finditer(text)
        if m.group(2).upper().startswith(_SEQ_PREFIXES)
    )
    return SynthStat(
        cells=int(cells_m.group(1)) if cells_m else 0,
        wire_bits=int(bits_m.group(1)) if bits_m else 0,
        port_bits=int(port_m.group(1)) if port_m else 0,
        seq_cells=seq,
    )


def synthesize(verilog: str | Path, module: str, timeout: int = SYNTH_TIMEOUT_S) -> SynthResult:
    """Run ``yosys`` (read_verilog -sv; hierarchy; synth; stat) on a file."""
    if shutil.which("yosys") is None:
        return SynthResult(False, module, None, "yosys not found on PATH")
    verilog = Path(verilog)
    work = Path(tempfile.mkdtemp(prefix="sb_synth_"))
    try:
        script = work / "synth.tcl"
        script.write_text(
            f"read_verilog -sv {verilog}\n"
            f"hierarchy -top {module}\n"
            f"synth -top {module}\n"
            "stat\n"
        )
        try:
            proc = subprocess.run(
                ["yosys", "-s", str(script)],
                capture_output=True, text=True, timeout=timeout,
            )
        except subprocess.TimeoutExpired:
            return SynthResult(False, module, None, f"yosys timeout after {timeout}s")
        log = (proc.stdout + proc.stderr).strip()
        stat = parse_stat(log) if proc.returncode == 0 else None
        return SynthResult(proc.returncode == 0 and stat is not None, module, stat, _tail(log))
    finally:
        shutil.rmtree(work, ignore_errors=True)


def synthesize_task(spec: TaskSpec, timeout: int = SYNTH_TIMEOUT_S) -> SynthResult:
    """Synthesize a task's reference solution."""
    return synthesize(spec.reference_path, spec.module, timeout)
