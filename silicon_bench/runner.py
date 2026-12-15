"""Silicon-Bench task runner.

Mirrors tools/verify_task.sh in Python (verilator lint -> iverilog simulate)
and adds an Ollama-backed Self-Heal loop: when a candidate solution fails,
the failing stage output plus the task spec are sent to a local Ollama chat
model and the regenerated Verilog is re-verified, for at most
``MAX_SELF_HEAL_RETRIES`` retries (default 3, i.e. at most 4 verifications).

The runner never mutates the caller's solution file; repaired sources are
written as ``results/<task_id>_heal<k>.v`` artifacts when saving is enabled.
"""
from __future__ import annotations

import json
import os
import re
import shutil
import subprocess
import tempfile
import time
import urllib.error
import urllib.request
from dataclasses import dataclass, field
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parent.parent
TASKS_DIR = REPO_ROOT / "tasks"
RESULTS_DIR = REPO_ROOT / "results"

OLLAMA_URL = os.environ.get("SILICON_BENCH_OLLAMA_URL", "http://localhost:11434/api/chat")
DEFAULT_MODEL = os.environ.get("SILICON_BENCH_MODEL", "qwen4-engineering-final:latest")
MAX_SELF_HEAL_RETRIES = 3

# Transport-level retries for transient Ollama failures (empty completions,
# dropped connections). These are infrastructure retries, not design attempts:
# a Pass@1 verdict is still based on the first *successful* generation.
OLLAMA_TRANSPORT_RETRIES = 3
OLLAMA_RETRY_DELAY_S = 1.0

# Reasoning level sent as the Ollama "think" field. Hybrid thinking models
# (e.g. qwen4_moe) can burn the whole num_predict budget on high-level
# reasoning and return an empty completion; "low" keeps a small reasoning
# trace while leaving room for the actual Verilog answer. Override with
# SILICON_BENCH_THINK (low|medium|high|xhigh|max, or false/off to disable,
# or none/omit to not send the field at all).
_THINK_ENV = os.environ.get("SILICON_BENCH_THINK", "low").strip().lower()
if _THINK_ENV in {"false", "off", "0"}:
    THINK_LEVEL: str | bool = False
elif _THINK_ENV in {"", "none", "omit"}:
    THINK_LEVEL = ""  # do not send the field (legacy Ollama / non-hybrid models)
else:
    THINK_LEVEL = _THINK_ENV

LINT_TIMEOUT_S = 120
SIM_TIMEOUT_S = 300

REQUIRED_FIELDS = ("id", "module", "name", "level", "difficulty", "est_complexity")


class OllamaError(RuntimeError):
    """Raised when the Ollama endpoint is unreachable or misbehaves."""


@dataclass(frozen=True)
class TaskSpec:
    path: Path
    id: str
    module: str
    name: str
    level: int
    difficulty: str
    est_complexity: int
    tags: tuple[str, ...] = ()
    description: str = ""

    @property
    def tb_path(self) -> Path:
        return self.path / "tb.v"

    @property
    def reference_path(self) -> Path:
        return self.path / "reference.v"

    @property
    def spec_path(self) -> Path:
        return self.path / "spec.md"

    @classmethod
    def load(cls, task_dir: str | Path) -> TaskSpec:
        task_dir = Path(task_dir)
        meta_path = task_dir / "task.json"
        if not meta_path.is_file():
            raise ValueError(f"no task.json under {task_dir}")
        meta = json.loads(meta_path.read_text())
        missing = [k for k in REQUIRED_FIELDS if k not in meta]
        if missing:
            raise ValueError(f"{meta_path}: missing fields {missing}")
        return cls(
            path=task_dir,
            id=str(meta["id"]),
            module=str(meta["module"]),
            name=str(meta.get("name", meta["id"])),
            level=int(meta["level"]),
            difficulty=str(meta["difficulty"]),
            est_complexity=int(meta["est_complexity"]),
            tags=tuple(str(t) for t in meta.get("tags", ())),
            description=str(meta.get("description", "")),
        )


def list_tasks() -> list[TaskSpec]:
    """All task directories under tasks/, sorted by id."""
    specs = [
        TaskSpec.load(p)
        for p in sorted(TASKS_DIR.iterdir())
        if p.is_dir() and (p / "task.json").is_file()
    ]
    return sorted(specs, key=lambda s: s.id)


def find_task(name: str) -> TaskSpec:
    """Resolve a task by directory name, id, module name or path."""
    direct = TASKS_DIR / name
    if (direct / "task.json").is_file():
        return TaskSpec.load(direct)
    for spec in list_tasks():
        if name in (spec.id, spec.module, spec.path.name):
            return spec
    raise KeyError(f"unknown task: {name}")


@dataclass
class StageResult:
    name: str
    ok: bool
    detail: str = ""


@dataclass
class RunResult:
    task_id: str
    module: str
    solution: str
    passed: bool
    attempts: int = 1
    max_retries: int = MAX_SELF_HEAL_RETRIES
    healed: bool = False
    model: str = ""
    note: str = ""
    synth: dict | None = None
    saved_to: str = ""
    stages: list[StageResult] = field(default_factory=list)

    def to_dict(self) -> dict:
        return {
            "task_id": self.task_id,
            "module": self.module,
            "solution": self.solution,
            "passed": self.passed,
            "attempts": self.attempts,
            "max_retries": self.max_retries,
            "healed": self.healed,
            "model": self.model,
            "note": self.note,
            "synth": self.synth,
            "timestamp": time.strftime("%Y%m%dT%H%M%SZ", time.gmtime()),
            "stages": [{"name": s.name, "ok": s.ok, "detail": s.detail} for s in self.stages],
        }

    def save(self) -> Path:
        RESULTS_DIR.mkdir(parents=True, exist_ok=True)
        out = RESULTS_DIR / f"{self.task_id}_{time.strftime('%Y%m%dT%H%M%SZ', time.gmtime())}.json"
        out.write_text(json.dumps(self.to_dict(), indent=2) + "\n")
        self.saved_to = str(out)
        return out


def _run(cmd: list[str], timeout: int) -> tuple[int, str]:
    try:
        proc = subprocess.run(cmd, capture_output=True, text=True, timeout=timeout)
    except subprocess.TimeoutExpired:
        return 124, f"timeout after {timeout}s: {' '.join(cmd)}"
    except FileNotFoundError:
        return 127, f"tool not found on PATH: {cmd[0]}"
    return proc.returncode, (proc.stdout + proc.stderr).strip()


def _tail(text: str, limit: int = 2000) -> str:
    return text if len(text) <= limit else "..." + text[-limit:]


def verify_solution(spec: TaskSpec, solution: str | Path) -> RunResult:
    """Lint the DUT, lint DUT+TB and simulate; mirrors tools/verify_task.sh."""
    solution = Path(solution)
    result = RunResult(task_id=spec.id, module=spec.module, solution=str(solution), passed=False)
    work = Path(tempfile.mkdtemp(prefix=f"sb_{spec.module}_"))
    try:
        dut = work / f"{spec.module}.v"
        shutil.copyfile(solution, dut)
        shutil.copyfile(spec.tb_path, work / "tb.v")

        rc, out = _run(["verilator", "--lint-only", "-Wall", str(dut)], LINT_TIMEOUT_S)
        result.stages.append(StageResult("lint_dut", rc == 0, _tail(out)))

        rc, out = _run(
            ["verilator", "--lint-only", "-Wall", str(dut), str(work / "tb.v"),
             "--top-module", "tb"],
            LINT_TIMEOUT_S,
        )
        result.stages.append(StageResult("lint_tb", rc == 0, _tail(out)))

        sim_bin = work / "sim"
        rc, out = _run(["iverilog", "-g2012", "-o", str(sim_bin), str(dut), str(work / "tb.v")],
                       LINT_TIMEOUT_S)
        if rc == 0:
            rc, out = _run(["vvp", str(sim_bin)], SIM_TIMEOUT_S)
            sim_ok = rc == 0 and re.search(r"^PASS", out, re.M) is not None
        else:
            sim_ok = False
        result.stages.append(StageResult("simulate", sim_ok, _tail(out)))

        result.passed = all(s.ok for s in result.stages)
    finally:
        shutil.rmtree(work, ignore_errors=True)
    return result


class OllamaClient:
    """Minimal stdlib client for the Ollama /api/chat endpoint."""

    def __init__(self, url: str = OLLAMA_URL, timeout: int = 300,
                 think: str | bool = THINK_LEVEL):
        self.url = url
        self.timeout = timeout
        self.think = think

    def chat(self, model: str, prompt: str, system: str | None = None) -> str:
        messages: list[dict[str, str]] = []
        if system:
            messages.append({"role": "system", "content": system})
        messages.append({"role": "user", "content": prompt})
        request: dict = {"model": model, "stream": False, "messages": messages}
        if self.think != "":  # "" means: omit the field entirely
            request["think"] = self.think
        payload = json.dumps(request).encode()
        req = urllib.request.Request(
            self.url, data=payload, headers={"Content-Type": "application/json"}
        )
        try:
            with urllib.request.urlopen(req, timeout=self.timeout) as resp:
                body = json.loads(resp.read().decode("utf-8", "replace"))
        except (urllib.error.URLError, TimeoutError, OSError, json.JSONDecodeError) as exc:
            raise OllamaError(f"ollama request failed: {exc}") from exc
        content = str((body.get("message") or {}).get("content", ""))
        if not content.strip():
            raise OllamaError("ollama returned an empty completion")
        return content


def _chat_retry(client: OllamaClient, model: str, prompt: str, *, system: str,
                attempts: int = OLLAMA_TRANSPORT_RETRIES,
                delay_s: float = OLLAMA_RETRY_DELAY_S) -> str:
    """``client.chat`` with transport-level retries for transient failures.

    Empty completions and request errors are retried up to ``attempts`` times
    with a short pause between tries; the last error is re-raised so callers
    keep their graceful-abort path. Design-attempt accounting is unaffected.
    """
    last: OllamaError | None = None
    for i in range(attempts):
        try:
            return client.chat(model, prompt, system=system)
        except OllamaError as exc:
            last = exc
            if i + 1 < attempts:
                time.sleep(delay_s)
    assert last is not None
    raise last


_FENCE_RE = re.compile(r"```(?:verilog|systemverilog)?[ \t]*\n(.*?)```", re.DOTALL)

HEAL_SYSTEM = (
    "You are a Verilog repair expert. Respond with ONE complete synthesizable "
    "Verilog file only: no markdown fences, no commentary, exact port names."
)

GEN_SYSTEM = (
    "You are an expert RTL designer. Respond with ONE complete synthesizable "
    "Verilog-2001 file only: no markdown fences, no commentary, exact port names."
)


def extract_verilog(text: str) -> str:
    """Pull the Verilog body out of an LLM reply (fences optional)."""
    match = _FENCE_RE.search(text)
    body = match.group(1) if match else text
    return body.strip() + "\n"


def build_heal_prompt(spec: TaskSpec, solution_text: str, result: RunResult) -> str:
    failing = [s for s in result.stages if not s.ok]
    log = "\n\n".join(f"--- {s.name} ---\n{s.detail}" for s in failing)
    spec_text = spec.spec_path.read_text() if spec.spec_path.is_file() else spec.description
    return (
        f"The following Verilog module `{spec.module}` failed Silicon-Bench "
        f"verification.\n\n== TASK SPEC ==\n{spec_text}\n\n"
        f"== CURRENT SOLUTION ==\n{solution_text}\n\n"
        f"== FAILING STAGE OUTPUT ==\n{_tail(log, 4000)}\n\n"
        "Repair the module so it satisfies the spec exactly (ports, latency and "
        "hold semantics, reset behaviour). Keep it single-file synthesizable "
        "Verilog ending with a newline. Output only the corrected file."
    )


def build_gen_prompt(spec: TaskSpec) -> str:
    """Cold-start prompt: write the module from scratch out of the task spec."""
    spec_text = spec.spec_path.read_text() if spec.spec_path.is_file() else spec.description
    return (
        f"Write a complete, synthesizable Verilog-2001 module named `{spec.module}` "
        f"that satisfies the specification below exactly. The result will be linted "
        f"with `verilator --lint-only -Wall` and simulated against a self-checking "
        f"testbench (iverilog).\n\n"
        f"== TASK SPEC ==\n{spec_text}\n\n"
        "Rules: single file; the FIRST line must be `timescale 1ns/1ps (the "
        "testbench declares it and `verilator --lint-only -Wall` errors out when "
        "it is missing); exact module name, parameter names and port names from "
        "the spec; synthesizable Verilog-2001 only (no delays, no initial blocks "
        "for logic); no testbench code, no $display, no markdown. Output ONLY "
        "the Verilog source code of the module."
    )


def _heal_retries(
    spec: TaskSpec,
    text: str,
    result: RunResult,
    *,
    work: Path,
    model: str,
    max_retries: int,
    client: OllamaClient,
    save: bool,
) -> tuple[int, RunResult]:
    """Shared Self-Heal loop: ask Ollama to repair a failing candidate.

    Starts from an already-verified ``result`` for ``text`` and retries up to
    ``max_retries`` times; returns ``(attempts, result)``.
    """
    attempts = max(result.attempts, 1)
    while not result.passed and attempts - 1 < max_retries:
        try:
            reply = _chat_retry(client, model, build_heal_prompt(spec, text, result),
                                system=HEAL_SYSTEM)
        except OllamaError as exc:
            result.note = f"self-heal aborted: {exc}"
            break
        text = extract_verilog(reply)
        attempts += 1
        attempt_path = work / f"{spec.module}_attempt{attempts - 1}.v"
        attempt_path.write_text(text)
        if save:
            RESULTS_DIR.mkdir(parents=True, exist_ok=True)
            (RESULTS_DIR / f"{spec.id}_heal{attempts - 1}.v").write_text(text)
        result = verify_solution(spec, attempt_path)
    return attempts, result


def _finalize(result: RunResult, attempts: int, *, model: str,
              max_retries: int, save: bool) -> RunResult:
    """Stamp attempt/model/healed metadata and persist the JSON artifact."""
    result.attempts = attempts
    result.max_retries = max_retries
    result.model = model
    result.healed = result.passed and attempts > 1
    if save:
        result.save()
    return result


def run_with_self_heal(
    spec: TaskSpec,
    solution: str | Path,
    *,
    model: str = DEFAULT_MODEL,
    max_retries: int = MAX_SELF_HEAL_RETRIES,
    client: OllamaClient | None = None,
    save: bool = True,
) -> RunResult:
    """Verify a solution file; on failure ask Ollama to repair it.

    Total verification attempts are bounded by ``1 + max_retries``. Repaired
    sources are persisted as ``results/<task_id>_heal<k>.v`` when ``save`` is
    set; the caller's solution file is never modified.
    """
    solution = Path(solution)
    client = client if client is not None else OllamaClient()
    text = solution.read_text()
    work = Path(tempfile.mkdtemp(prefix="sb_heal_"))
    try:
        result = verify_solution(spec, solution)
        attempts, result = _heal_retries(
            spec, text, result, work=work, model=model,
            max_retries=max_retries, client=client, save=save,
        )
        return _finalize(result, attempts, model=model,
                         max_retries=max_retries, save=save)
    finally:
        shutil.rmtree(work, ignore_errors=True)


def run_cold(
    spec: TaskSpec,
    *,
    model: str = DEFAULT_MODEL,
    max_retries: int = MAX_SELF_HEAL_RETRIES,
    client: OllamaClient | None = None,
    synth: bool = True,
    save: bool = True,
) -> RunResult:
    """Cold-start benchmark run: the model writes the module from ``spec.md``.

    Attempt 1 is a from-scratch generation (Pass@1); a failing candidate then
    enters the shared Self-Heal loop (up to ``max_retries`` repairs). The
    first generation is persisted as ``results/<task_id>_gen1.v`` when saving,
    and the final candidate is synthesized with Yosys when ``synth`` is set --
    cell / flip-flop area is attached to ``result.synth``.
    """
    from .synthesizer import synthesize  # lazy: synthesizer imports this module

    client = client if client is not None else OllamaClient()
    work = Path(tempfile.mkdtemp(prefix="sb_cold_"))
    try:
        try:
            text = extract_verilog(_chat_retry(client, model, build_gen_prompt(spec),
                                                system=GEN_SYSTEM))
        except OllamaError as exc:
            failed = RunResult(
                task_id=spec.id, module=spec.module, solution=f"ollama:{model}",
                passed=False, attempts=0, note=f"cold generation aborted: {exc}",
            )
            return _finalize(failed, 0, model=model,
                             max_retries=max_retries, save=save)
        if save:
            RESULTS_DIR.mkdir(parents=True, exist_ok=True)
            (RESULTS_DIR / f"{spec.id}_gen1.v").write_text(text)
        candidate = work / f"{spec.module}_gen1.v"
        candidate.write_text(text)
        result = verify_solution(spec, candidate)
        attempts, result = _heal_retries(
            spec, text, result, work=work, model=model,
            max_retries=max_retries, client=client, save=save,
        )
        if synth:
            target = Path(result.solution) if Path(result.solution).is_file() else candidate
            syn = synthesize(target, spec.module)
            stat = syn.stat
            result.synth = {
                "ok": syn.ok,
                "cells": stat.cells if stat else None,
                "seq_cells": stat.seq_cells if stat else None,
                "comb_cells": stat.comb_cells if stat else None,
            }
        return _finalize(result, attempts, model=model,
                         max_retries=max_retries, save=save)
    finally:
        shutil.rmtree(work, ignore_errors=True)
