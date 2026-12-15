"""Silicon-Bench: Verilog benchmark suite with golden-vector verification."""
from .runner import (
    DEFAULT_MODEL,
    GEN_SYSTEM,
    MAX_SELF_HEAL_RETRIES,
    OllamaClient,
    OllamaError,
    RunResult,
    StageResult,
    TaskSpec,
    build_gen_prompt,
    build_heal_prompt,
    extract_verilog,
    find_task,
    list_tasks,
    run_cold,
    run_with_self_heal,
    verify_solution,
)
from .synthesizer import SynthResult, SynthStat, parse_stat, synthesize, synthesize_task

__version__ = "1.0.0"

__all__ = [
    "DEFAULT_MODEL",
    "GEN_SYSTEM",
    "MAX_SELF_HEAL_RETRIES",
    "OllamaClient",
    "OllamaError",
    "RunResult",
    "StageResult",
    "SynthResult",
    "SynthStat",
    "TaskSpec",
    "build_gen_prompt",
    "build_heal_prompt",
    "extract_verilog",
    "find_task",
    "list_tasks",
    "parse_stat",
    "run_cold",
    "run_with_self_heal",
    "synthesize",
    "synthesize_task",
    "verify_solution",
    "__version__",
]
