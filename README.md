# Pyrefly + Claude Code Benchmark

**Does feeding type errors to an AI coding agent improve performance?**

This benchmark measures [Claude Code](https://docs.anthropic.com/en/docs/claude-code)'s ability to fix broken Python callsites after an API change, comparing four approaches: no type checker, and three variations of [Pyrefly](https://github.com/facebook/pyrefly) type error feedback.

## The Scenario

A mock Python project with 22 files. The `get_user()` function changes its return type:

```python
# BEFORE
def get_user(user_id: int) -> User:

# AFTER
def get_user(user_id: int, include_deleted: bool = False) -> User | None:
```

14 consumer files break with 64 total type errors. The agent must find and fix all of them.

## The 4 Approaches

| Approach | Strategy | Skill File |
|----------|----------|-----------|
| **A: No Pyrefly** | Agent reads code and reasons about what's broken | None |
| **B: Original** | Agent runs `pyrefly check` before and after every edit | Verbose output |
| **C: Optimized** | Agent runs `pyrefly check` once, fixes all, verifies once | Verbose output |
| **D: Min-Text** | Same as C but with `--output-format min-text` | Compact output |

Approaches B–D inject a `.claude/skills/pyrefly-check.md` file that tells the agent how to use Pyrefly.

## Quick Start

### Prerequisites

- [`claude`](https://docs.anthropic.com/en/docs/claude-code) CLI on PATH
- [`pyrefly`](https://github.com/facebook/pyrefly) on PATH
- `python3`

### Run

```bash
# Full 4-way comparison, 3 runs each (12 Claude invocations, parallel)
./run_benchmark.sh --runs 3 --four-way

# Basic 2-way (A vs B), sequential
./run_benchmark.sh --runs 3

# 3-way (A vs B vs C), parallel
./run_benchmark.sh --runs 3 --three-way

# See all options
./run_benchmark.sh --help
```

### Flags

| Flag | Description |
|------|-------------|
| `--runs N` | Runs per approach (default: 1). Higher = more stable averages. |
| `--parallel` | Launch all runs simultaneously. |
| `--three-way` | Run A, B, C. Implies `--parallel`. |
| `--four-way` | Run A, B, C, D. Implies `--parallel`. |

## Project Structure

```
.
├── run_benchmark.sh         # Benchmark runner
├── project/                 # Original working codebase
├── project_modified/        # Codebase after API change (broken callers)
├── LICENSE                  # MIT
└── results/                 # Output (created by benchmark, gitignored)
    ├── run_{a,b,c,d}_N.json     # Claude JSON output per run
    ├── run_{a,b,c,d}_N_wall_ms.txt  # Wall clock times
    └── comparison.md            # Auto-generated comparison table
```

## How It Works

1. The script copies `project_modified/` into isolated working directories
2. For approaches B–D, it injects a skill file into `.claude/skills/`
3. Each run invokes `claude -p` with the fix prompt, capturing JSON output
4. After all runs complete, it runs `pyrefly check` on each workdir for correctness
5. A Python script parses the JSON, averages metrics, and generates a comparison table

## Interpreting Results

Each `.json` output contains:
- **`modelUsage`** — token breakdown (input, output, cache creation, cache read)
- **`num_turns`** — agent iterations
- **`duration_ms`** — API processing time

Key metrics: **total tokens** (resource consumption), **remaining errors** (0 = all fixed correctly).

## License

[MIT](LICENSE)
