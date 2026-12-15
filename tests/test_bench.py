"""Tests for the silicon_bench package. No network / Ollama required."""
from __future__ import annotations

import json
import subprocess
import sys
from pathlib import Path

import pytest

from silicon_bench import cli, runner, synthesizer
from silicon_bench.runner import extract_verilog, find_task, list_tasks

REPO_ROOT = Path(__file__).resolve().parent.parent


def test_task_suite_is_complete():
    specs = list_tasks()
    assert len(specs) == 8
    ids = [s.id for s in specs]
    assert ids == sorted(ids)
    for spec in specs:
        assert spec.reference_path.is_file(), spec.id
        assert spec.tb_path.is_file(), spec.id
        assert spec.spec_path.is_file(), spec.id
        assert 1 <= spec.level <= 3
        assert spec.difficulty in {"easy", "medium", "hard"}


def test_task_json_schema():
    for spec in list_tasks():
        meta = json.loads((spec.path / "task.json").read_text())
        assert set(runner.REQUIRED_FIELDS) <= set(meta.keys())
        assert meta["module"].isidentifier()


def test_find_task_resolves_all_names():
    for spec in list_tasks():
        for name in (spec.id, spec.module, spec.path.name):
            assert find_task(name).id == spec.id
    with pytest.raises(KeyError):
        find_task("no_such_task")


def test_extract_verilog_strips_fences():
    text = "here you go:\n```verilog\nmodule m;\nendmodule\n```\nhope this helps"
    assert extract_verilog(text) == "module m;\nendmodule\n"
    plain = "module m;\nendmodule"
    assert extract_verilog(plain) == plain + "\n"


def test_parse_stat_counts_cells():
    sample = (
        "Printing statistics:\n"
        "   === design ===\n"
        "      680 wires\n"
        "     1238 wire bits\n"
        "       12 ports\n"
        "      260 port bits\n"
        "      914 cells\n"
        "        6   $_ANDNOT_\n"
        "      128   $_DFFE_PN0P_\n"
        "        1   $_DFF_PN0_\n"
        "      230   $_NAND_\n"
    )
    stat = synthesizer.parse_stat(sample)
    assert stat is not None
    assert stat.cells == 914
    assert stat.wire_bits == 1238
    assert stat.port_bits == 260
    assert stat.seq_cells == 129
    assert stat.comb_cells == 914 - 129
    assert synthesizer.parse_stat("no statistics here") is None


def _fail_result(task_spec, solution, passed=False):
    res = runner.RunResult(
        task_id=task_spec.id, module=task_spec.module,
        solution=str(solution), passed=passed,
    )
    if not passed:
        res.stages.append(runner.StageResult("simulate", False, "ERR vec1: mismatch"))
    return res


def test_self_heal_is_capped_at_three_retries(monkeypatch):
    spec = find_task("05_mac_pipelined")
    monkeypatch.setattr(runner, "verify_solution", lambda ts, sol: _fail_result(ts, sol))

    class FakeClient:
        def __init__(self):
            self.calls = 0

        def chat(self, model, prompt, system=None):
            self.calls += 1
            assert spec.module in prompt
            return "```verilog\nmodule mac_pipelined();\nendmodule\n```"

    client = FakeClient()
    result = runner.run_with_self_heal(
        spec, spec.reference_path, model="fake-model",
        max_retries=runner.MAX_SELF_HEAL_RETRIES, client=client, save=False,
    )
    assert result.attempts == 1 + runner.MAX_SELF_HEAL_RETRIES
    assert client.calls == runner.MAX_SELF_HEAL_RETRIES
    assert not result.passed
    assert not result.healed


def test_self_heal_recovers_after_failures(monkeypatch):
    spec = find_task("05_mac_pipelined")
    state = {"n": 0}

    def flaky(task_spec, solution):
        state["n"] += 1
        return _fail_result(task_spec, solution, passed=state["n"] >= 3)

    monkeypatch.setattr(runner, "verify_solution", flaky)

    class FakeClient:
        def __init__(self):
            self.calls = 0

        def chat(self, model, prompt, system=None):
            self.calls += 1
            return "module mac_pipelined();\nendmodule\n"

    result = runner.run_with_self_heal(
        spec, spec.reference_path, model="fake", max_retries=3,
        client=FakeClient(), save=False,
    )
    assert result.passed and result.healed and result.attempts == 3


def test_self_heal_aborts_gracefully_on_ollama_error(monkeypatch):
    spec = find_task("01_sync_fifo")
    monkeypatch.setattr(runner, "verify_solution", lambda ts, sol: _fail_result(ts, sol))

    class DeadClient:
        def chat(self, model, prompt, system=None):
            raise runner.OllamaError("connection refused")

    result = runner.run_with_self_heal(
        spec, spec.reference_path, client=DeadClient(), save=False
    )
    assert not result.passed
    assert "self-heal aborted" in result.note
    assert result.attempts == 1


def test_reference_solves_sync_fifo_end_to_end():
    spec = find_task("01_sync_fifo")
    result = runner.verify_solution(spec, spec.reference_path)
    assert [s.ok for s in result.stages] == [True, True, True], result.stages


def test_synthesize_reference_counts_cells():
    spec = find_task("05_mac_pipelined")
    res = synthesizer.synthesize_task(spec)
    assert res.ok and res.stat is not None
    assert res.stat.cells > 500
    assert res.stat.seq_cells > 100


def test_cli_help_smoke():
    proc = subprocess.run(
        [sys.executable, "-m", "silicon_bench.cli", "--help"],
        capture_output=True, text=True, cwd=REPO_ROOT,
    )
    assert proc.returncode == 0
    for cmd in ("verify-tasks", "run", "leaderboard"):
        assert cmd in proc.stdout


def test_leaderboard_ranks_best_attempt(tmp_path, monkeypatch, capsys):
    monkeypatch.setattr(cli, "RESULTS_DIR", tmp_path)
    entry = {
        "task_id": "05_mac_pipelined", "module": "mac_pipelined", "passed": True,
        "attempts": 3, "healed": True, "model": "fake", "note": "", "stages": [],
    }
    (tmp_path / "05_mac_pipelined_20260101T000000Z.json").write_text(json.dumps(entry))
    rc = cli.main(["leaderboard"])
    out = capsys.readouterr().out
    assert rc == 0
    assert "05_mac_pipelined" in out and "PASS" in out and "healed 1" in out


def test_leaderboard_empty_results(tmp_path, monkeypatch, capsys):
    monkeypatch.setattr(cli, "RESULTS_DIR", tmp_path)
    rc = cli.main(["leaderboard"])
    assert rc == 0
    assert "no results yet" in capsys.readouterr().out


def test_build_gen_prompt_contains_spec_and_module():
    spec = find_task("01_sync_fifo")
    prompt = runner.build_gen_prompt(spec)
    assert "sync_fifo" in prompt
    assert "Synchronous FIFO" in prompt  # verbatim from tasks/01_sync_fifo/spec.md
    assert "verilator --lint-only -Wall" in prompt
    assert "timescale 1ns/1ps" in prompt  # TB lint contract
    assert runner.GEN_SYSTEM.startswith("You are an expert RTL designer")


def test_run_cold_generates_verifies_and_heals(monkeypatch):
    spec = find_task("01_sync_fifo")
    state = {"n": 0}

    def flaky(task_spec, solution):
        state["n"] += 1
        return _fail_result(task_spec, solution, passed=state["n"] >= 2)

    monkeypatch.setattr(runner, "verify_solution", flaky)

    class FakeGen:
        def __init__(self):
            self.calls = 0

        def chat(self, model, prompt, system=None):
            self.calls += 1
            assert spec.module in prompt
            if self.calls == 1:
                assert system == runner.GEN_SYSTEM  # first call is cold generation
            return "module sync_fifo();\nendmodule\n"

    def fake_synth(verilog, module, timeout=600):
        return synthesizer.SynthResult(
            True, module, synthesizer.SynthStat(cells=42, seq_cells=7)
        )

    monkeypatch.setattr(synthesizer, "synthesize", fake_synth)
    client = FakeGen()
    result = runner.run_cold(spec, model="fake-cold", client=client, save=False)
    assert result.passed and result.healed and result.attempts == 2
    assert client.calls == 2  # one generation + one heal
    assert result.synth == {"ok": True, "cells": 42, "seq_cells": 7, "comb_cells": 35}


def test_run_cold_aborts_gracefully_on_generation_error(monkeypatch):
    spec = find_task("01_sync_fifo")
    monkeypatch.setattr(runner.time, "sleep", lambda _s: None)  # transport retries are instant

    class DeadClient:
        def __init__(self):
            self.calls = 0

        def chat(self, model, prompt, system=None):
            self.calls += 1
            raise runner.OllamaError("connection refused")

    client = DeadClient()
    result = runner.run_cold(spec, client=client, save=False)
    assert not result.passed
    assert result.attempts == 0
    assert "cold generation aborted" in result.note
    assert client.calls == runner.OLLAMA_TRANSPORT_RETRIES  # retried, then given up


def test_chat_retry_recovers_from_transient_failure():
    class FlakyClient:
        def __init__(self):
            self.calls = 0

        def chat(self, model, prompt, system=None):
            self.calls += 1
            if self.calls < 3:
                raise runner.OllamaError("ollama returned an empty completion")
            return "module m; endmodule"

    client = FlakyClient()
    reply = runner._chat_retry(client, "fake", "prompt", system="sys", delay_s=0)
    assert reply == "module m; endmodule"
    assert client.calls == 3


def test_chat_retry_raises_after_exhaustion():
    class DeadClient:
        def __init__(self):
            self.calls = 0

        def chat(self, model, prompt, system=None):
            self.calls += 1
            raise runner.OllamaError("connection refused")

    client = DeadClient()
    with pytest.raises(runner.OllamaError, match="connection refused"):
        runner._chat_retry(client, "fake", "prompt", system="sys",
                           attempts=2, delay_s=0)
    assert client.calls == 2


def test_ollama_client_payload_think_field(monkeypatch):
    captured: list[dict] = []

    class FakeResp:
        def __enter__(self):
            return self

        def __exit__(self, *args):
            return False

        def read(self):
            return json.dumps({"message": {"content": "module m; endmodule"}}).encode()

    def fake_urlopen(req, timeout=None):
        captured.append(json.loads(req.data.decode()))
        return FakeResp()

    monkeypatch.setattr(runner.urllib.request, "urlopen", fake_urlopen)

    out = runner.OllamaClient(think="low").chat("fake", "hi", system="sys")
    assert out == "module m; endmodule"
    assert captured[-1]["think"] == "low"  # hybrid-model reasoning level

    runner.OllamaClient(think="").chat("fake", "hi")
    assert "think" not in captured[-1]  # omitted for legacy endpoints

    runner.OllamaClient(think=False).chat("fake", "hi")
    assert captured[-1]["think"] is False  # thinking disabled


def test_cli_run_tasks_all_benchmark_mode(monkeypatch, capsys):
    calls = []

    def fake_run_cold(spec, **kwargs):
        calls.append((spec.id, kwargs.get("model")))
        r = runner.RunResult(
            task_id=spec.id, module=spec.module, solution="ollama:fake",
            passed=True, attempts=1, model=kwargs.get("model", ""),
        )
        r.synth = {"ok": True, "cells": 10, "seq_cells": 2, "comb_cells": 8}
        return r

    monkeypatch.setattr(cli, "run_cold", fake_run_cold)
    rc = cli.main(["run", "--tasks", "all", "--model", "fake"])
    out = capsys.readouterr().out
    assert rc == 0
    assert len(calls) == 8
    assert all(model == "fake" for _, model in calls)
    assert "pass@1" in out and "8/8" in out and "benchmark summary" in out
