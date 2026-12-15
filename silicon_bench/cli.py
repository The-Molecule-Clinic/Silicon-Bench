"""Silicon-Bench CLI: verify-tasks / run / leaderboard."""
from __future__ import annotations

import argparse
import json
import sys
from pathlib import Path

from .runner import (
    DEFAULT_MODEL,
    MAX_SELF_HEAL_RETRIES,
    RESULTS_DIR,
    OllamaClient,
    TaskSpec,
    find_task,
    list_tasks,
    run_cold,
    run_with_self_heal,
    verify_solution,
)
from .synthesizer import synthesize_task


def _select_specs(names: list[str]) -> list[TaskSpec] | None:
    try:
        all_specs = list_tasks()
    except ValueError as exc:
        print(f"error: {exc}", file=sys.stderr)
        return None
    if not names:
        return all_specs
    selected = []
    for name in names:
        try:
            selected.append(find_task(name))
        except KeyError as exc:
            print(f"error: {exc}", file=sys.stderr)
            return None
    return selected


def _cmd_verify_tasks(args: argparse.Namespace) -> int:
    specs = _select_specs(args.tasks)
    if specs is None:
        return 2
    ok_count = 0
    for spec in specs:
        res = verify_solution(spec, spec.reference_path)
        marks = " ".join(f"{s.name}:{'OK' if s.ok else 'FAIL'}" for s in res.stages)
        synth_mark = ""
        syn = None
        if not args.skip_synth:
            syn = synthesize_task(spec)
            detail = ""
            if syn.ok and syn.stat is not None:
                detail = f" {syn.stat.cells}c/{syn.stat.seq_cells}ff"
            synth_mark = f" synth:{'OK' if syn.ok else 'FAIL'}{detail}"
        ok = res.passed and (syn is None or syn.ok)
        ok_count += int(ok)
        print(f"[{'PASS' if ok else 'FAIL'}] {spec.id:<24} {marks}{synth_mark}")
    print(f"\n{ok_count}/{len(specs)} tasks OK")
    return 0 if ok_count == len(specs) else 1


def _print_run(result, verbose: bool = False) -> None:
    print(f"task      : {result.task_id} ({result.module})")
    print(f"solution  : {result.solution}")
    for s in result.stages:
        print(f"  {s.name:<10}: {'OK' if s.ok else 'FAIL'}")
        if not s.ok and verbose:
            print("    " + s.detail.replace("\n", "\n    "))
    print(f"attempts  : {result.attempts} (max retries {result.max_retries})")
    print(f"self-heal : {'not needed' if result.attempts == 1 else 'used'}")
    if result.note:
        print(f"note      : {result.note}")
    print(f"verdict   : {'PASS' if result.passed else 'FAIL'}")
    syn = result.synth or {}
    if syn.get("ok") and syn.get("cells") is not None:
        print(f"yosys area : {syn['cells']} cells / {syn.get('seq_cells')} seq "
              f"/ {syn.get('comb_cells')} comb")
    elif result.synth is not None:
        print("yosys area : synthesis failed")
    if result.saved_to:
        print(f"saved     : {result.saved_to}")


def _resolve_specs(args: argparse.Namespace) -> list[TaskSpec] | None:
    """Resolve the task list for ``run`` from --tasks / positional task."""
    if args.tasks:
        raw = args.tasks.strip()
        if raw.lower() in ("all", "*"):
            try:
                return list_tasks()
            except ValueError as exc:
                print(f"error: {exc}", file=sys.stderr)
                return None
        specs = []
        for name in (t.strip() for t in raw.split(",") if t.strip()):
            try:
                specs.append(find_task(name))
            except KeyError as exc:
                print(f"error: {exc}", file=sys.stderr)
                return None
        return specs or None
    if args.task:
        try:
            return [find_task(args.task)]
        except KeyError as exc:
            print(f"error: {exc}", file=sys.stderr)
            return None
    print("error: specify a task or --tasks", file=sys.stderr)
    return None


def _run_benchmark(args: argparse.Namespace, specs: list[TaskSpec]) -> int:
    """Cold benchmark: the model writes every solution from its spec.md."""
    if args.solution:
        print("note: --solution is ignored in benchmark/generate mode "
              "(the model writes the RTL itself)", file=sys.stderr)
    client = OllamaClient(timeout=args.ollama_timeout)
    max_retries = 0 if args.no_self_heal else MAX_SELF_HEAL_RETRIES
    results = []
    for spec in specs:
        print(f"== {spec.id}: generating `{spec.module}` with {args.model} ...",
              flush=True)
        result = run_cold(
            spec, model=args.model, max_retries=max_retries, client=client,
            synth=True, save=not args.no_save,
        )
        results.append(result)
        _print_run(result, verbose=args.verbose)

    total = len(results)
    passed_n = sum(1 for r in results if r.passed)
    pass1_n = sum(1 for r in results if r.passed and r.attempts == 1)
    healed_n = sum(1 for r in results if r.healed)
    tries = sum(r.attempts for r in results)
    synth_ok = [r for r in results if (r.synth or {}).get("ok")]
    cells = sum(int((r.synth or {}).get("cells") or 0) for r in synth_ok)
    seq = sum(int((r.synth or {}).get("seq_cells") or 0) for r in synth_ok)
    print("\n== Silicon-Bench benchmark summary ==")
    print(f"model     : {args.model}")
    print(f"tasks     : {passed_n}/{total} passed "
          f"(self-heal retries: {max_retries})")
    print(f"pass@1    : {pass1_n}/{total} clean first generation(s)")
    print(f"self-heal : {healed_n}/{total} task(s) recovered, {tries} attempt(s) total")
    if synth_ok:
        print(f"yosys area : {cells} cells / {seq} seq over {len(synth_ok)} "
              f"synthesized design(s)")
    return 0


def _cmd_run(args: argparse.Namespace) -> int:
    specs = _resolve_specs(args)
    if specs is None:
        return 2
    if args.tasks or args.generate:
        return _run_benchmark(args, specs)

    spec = specs[0]
    solution = Path(args.solution) if args.solution else spec.reference_path
    if not solution.is_file():
        print(f"error: solution not found: {solution}", file=sys.stderr)
        return 2
    max_retries = 0 if args.no_self_heal else MAX_SELF_HEAL_RETRIES
    client = None if args.no_self_heal else OllamaClient(timeout=args.ollama_timeout)
    result = run_with_self_heal(
        spec, solution, model=args.model, max_retries=max_retries,
        client=client, save=not args.no_save,
    )
    _print_run(result, verbose=args.verbose)
    return 0 if result.passed else 1


def _load_rows() -> list[dict]:
    rows = []
    if RESULTS_DIR.is_dir():
        for path in sorted(RESULTS_DIR.glob("*.json")):
            try:
                rows.append(json.loads(path.read_text()))
            except (json.JSONDecodeError, OSError):
                continue
    return rows


def _rank_key(row: dict) -> tuple:
    return (bool(row.get("passed")), -int(row.get("attempts", 1)))


def _cmd_leaderboard(args: argparse.Namespace) -> int:
    rows = _load_rows()
    if not rows:
        print("no results yet -- run `silicon-bench run <task>` first")
        return 0
    best: dict[str, dict] = {}
    for row in rows:
        tid = str(row.get("task_id", "?"))
        if tid not in best or _rank_key(row) > _rank_key(best[tid]):
            best[tid] = row
    ranked = sorted(best.values(), key=lambda r: str(r.get("task_id")))

    try:
        specs = {s.id: s for s in list_tasks()}
    except ValueError:
        specs = {}

    passed_n = sum(1 for r in ranked if r.get("passed"))
    est_solved = 0
    est_total = 0
    tries = 0
    healed_n = 0
    pass1_n = 0
    cells_total = 0
    seq_total = 0
    for row in ranked:
        spec = specs.get(str(row.get("task_id")))
        if row.get("passed") and spec is not None:
            est_solved += spec.est_complexity
        if spec is not None:
            est_total += spec.est_complexity
        att = int(row.get("attempts", 1))
        tries += att
        healed_n += int(bool(row.get("healed")))
        pass1_n += int(bool(row.get("passed")) and att == 1)
        syn = row.get("synth") or {}
        cells_total += int(syn.get("cells") or 0)
        seq_total += int(syn.get("seq_cells") or 0)

    if args.json:
        payload = {
            "tasks": len(ranked),
            "passed": passed_n,
            "pass_at_1": pass1_n,
            "est_complexity_solved": est_solved,
            "est_complexity_total": est_total,
            "total_attempts": tries,
            "healed": healed_n,
            "yosys_cells": cells_total,
            "yosys_seq_cells": seq_total,
            "entries": ranked,
        }
        print(json.dumps(payload, indent=2))
        return 0

    print(f"{'TASK':<26} {'LEVEL':>5} {'DIFF':<8} {'EST':>4} "
          f"{'STATUS':<7} {'TRIES':>5}  {'CELLS':>6} {'FF':>4}  HEALED")
    for row in ranked[: args.top]:
        tid = str(row.get("task_id"))
        spec = specs.get(tid)
        level = spec.level if spec else "?"
        diff = spec.difficulty if spec else "?"
        est = spec.est_complexity if spec else 0
        ok = bool(row.get("passed"))
        att = int(row.get("attempts", 1))
        healed = "yes" if row.get("healed") else "-"
        syn = row.get("synth") or {}
        cells = syn.get("cells")
        seq = syn.get("seq_cells")
        cells_s = f"{cells:>6}" if cells is not None else "     -"
        seq_s = f"{seq:>4}" if seq is not None else "   -"
        print(f"{tid:<26} {level!s:>5} {diff:<8} {est:>4} "
              f"{'PASS' if ok else 'FAIL':<7} {att:>5}  {cells_s} {seq_s}  {healed}")
    print(f"\n{passed_n}/{len(ranked)} tasks passed | est {est_solved}/{est_total} | "
          f"attempts {tries} | healed {healed_n}")
    print(f"pass@1: {pass1_n}/{len(ranked)} | yosys logical counts: {cells_total} cells / "
          f"{seq_total} seq cells")
    return 0


def build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(
        prog="silicon-bench",
        description="Silicon-Bench: Verilog benchmark suite with golden-vector "
                    "verification, Yosys synthesis and Ollama-backed self-heal.",
    )
    sub = parser.add_subparsers(dest="command", required=True)

    p_verify = sub.add_parser("verify-tasks", help="lint+simulate+synthesize tasks")
    p_verify.add_argument("tasks", nargs="*", help="task ids/names (default: all)")
    p_verify.add_argument("--skip-synth", action="store_true",
                          help="skip the Yosys synthesis stage")
    p_verify.set_defaults(func=_cmd_verify_tasks)

    p_run = sub.add_parser("run", help="verify or cold-benchmark with Ollama self-heal")
    p_run.add_argument("task", nargs="?", help="task id, directory name or module name")
    p_run.add_argument("--tasks", default=None,
                       help="'all' or comma-separated task ids: cold benchmark "
                            "(the model writes each solution from its spec)")
    p_run.add_argument("--generate", action="store_true",
                       help="cold-start single task: the model writes the RTL")
    p_run.add_argument("--solution", help="candidate Verilog file (default: reference.v)")
    p_run.add_argument("--model", default=DEFAULT_MODEL,
                       help=f"Ollama model (default: {DEFAULT_MODEL})")
    p_run.add_argument("--no-self-heal", action="store_true",
                       help="single verification attempt, no Ollama repair calls")
    p_run.add_argument("--ollama-timeout", type=int, default=900,
                       help="per-request Ollama timeout in seconds (default: 900)")
    p_run.add_argument("--no-save", action="store_true",
                       help="do not write results/*.json artifacts")
    p_run.add_argument("-v", "--verbose", action="store_true",
                       help="show failing stage logs")
    p_run.set_defaults(func=_cmd_run)

    p_board = sub.add_parser("leaderboard", help="rank saved results from results/")
    p_board.add_argument("--top", type=int, default=999, help="show at most N rows")
    p_board.add_argument("--json", action="store_true", help="machine-readable output")
    p_board.set_defaults(func=_cmd_leaderboard)
    return parser


def main(argv: list[str] | None = None) -> int:
    args = build_parser().parse_args(argv)
    return int(args.func(args))


if __name__ == "__main__":
    raise SystemExit(main())
