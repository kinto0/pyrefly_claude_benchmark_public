#!/bin/bash
set -euo pipefail

# =============================================================================
# Benchmark: Claude Code WITH vs WITHOUT Pyrefly type checking
#
# Compares token usage and wall-clock time when an AI agent fixes
# broken callsites after an API change, with and without type error feedback.
#
# Prerequisites: claude CLI, pyrefly
# Usage: ./run_benchmark.sh [--runs N] [--parallel] [--three-way] [--four-way] [--help]
# =============================================================================

SCRIPT_DIR=$(cd "$(dirname "$0")" && pwd)
RESULTS_DIR="$SCRIPT_DIR/results"
PROJECT_SRC="$SCRIPT_DIR/project_modified"

NUM_RUNS=1
PARALLEL=false
THREE_WAY=false
FOUR_WAY=false
BATCH_SIZE=0

usage() {
    cat <<EOF
Usage: $(basename "$0") [OPTIONS]

Compare Claude Code token usage WITH vs WITHOUT Pyrefly type checking.

Options:
  --runs N      Number of runs per approach (default: 1). Higher = more stable averages.
  --parallel    Launch all Claude runs simultaneously (faster, uses more resources).
  --batch-size N  Launch N runs at a time in parallel (default: all at once).
                  E.g. --batch-size 4 runs one iteration of all approaches, waits, then next.
  --three-way   Run 3 approaches: A (no Pyrefly), B (original skill), C (optimized skill).
                Implies --parallel.
  --four-way    Run 4 approaches: A, B, C, D (min-text output format).
                Implies --parallel.
  --help        Show this help message.

Prerequisites:
  - claude CLI (Claude Code)
  - pyrefly (Python type checker)

Output:
  results/run_a_<N>.json   — Raw Claude output without Pyrefly
  results/run_b_<N>.json   — Raw Claude output with Pyrefly (original skill)
  results/run_c_<N>.json   — Raw Claude output with Pyrefly (optimized skill)
  results/run_d_<N>.json   — Raw Claude output with Pyrefly (min-text skill)
  results/comparison.md    — Markdown comparison table
EOF
    exit 0
}

while [[ $# -gt 0 ]]; do
    case "$1" in
        --runs) NUM_RUNS="$2"; shift 2 ;;
        --parallel) PARALLEL=true; shift ;;
        --batch-size) BATCH_SIZE="$2"; PARALLEL=true; shift 2 ;;
        --three-way) THREE_WAY=true; PARALLEL=true; shift ;;
        --four-way) FOUR_WAY=true; THREE_WAY=true; PARALLEL=true; shift ;;
        --help) usage ;;
        *) echo "Unknown option: $1"; usage ;;
    esac
done

# --- Check dependencies ---
command -v claude >/dev/null 2>&1 || { echo "Error: 'claude' CLI not found in PATH"; exit 1; }
command -v pyrefly >/dev/null 2>&1 || { echo "Error: 'pyrefly' not found in PATH"; exit 1; }
[[ -d "$PROJECT_SRC" ]] || { echo "Error: project_modified/ not found at $PROJECT_SRC"; exit 1; }

PROMPT='The get_user() function in api/user_service.py changed its return type from User to User | None. Find and fix ALL callers that do not handle the None case. Do not modify api/user_service.py itself.'

mkdir -p "$RESULTS_DIR"

if $FOUR_WAY; then
    APPROACHES=4
    MODE_STR="four-way parallel"
elif $THREE_WAY; then
    APPROACHES=3
    MODE_STR="three-way parallel"
elif $PARALLEL; then
    APPROACHES=2
    MODE_STR="parallel"
else
    APPROACHES=2
    MODE_STR="sequential"
fi

# Default batch size: all at once (0 means no batching)
if [[ $BATCH_SIZE -eq 0 ]]; then
    BATCH_SIZE=$((NUM_RUNS * APPROACHES))
fi

if [[ $BATCH_SIZE -lt $((NUM_RUNS * APPROACHES)) ]]; then
    MODE_STR="$MODE_STR, batch-size=$BATCH_SIZE"
fi

echo "============================================"
echo "Benchmark: Claude WITH vs WITHOUT Pyrefly"
echo "Runs per approach: $NUM_RUNS"
echo "Approaches: $APPROACHES (A=no pyrefly, B=original skill$(if $THREE_WAY; then echo ', C=optimized skill'; fi)$(if $FOUR_WAY; then echo ', D=min-text skill'; fi))"
echo "Mode: $MODE_STR"
echo "Total Claude invocations: $((NUM_RUNS * APPROACHES))"
echo "============================================"
echo ""

# --- Skill file contents ---
SKILL_B='# Pyrefly Type Checker

Before making any edits, ALWAYS run `pyrefly check` first in the project directory to get type errors.
Use the type error output to guide your fixes — it tells you the exact file, line, and problem.
After fixing all files, run `pyrefly check` again to verify no errors remain.'

SKILL_C='# Pyrefly Type Checker

Run `pyrefly check .` to get all type errors with exact file, line, and problem.

Workflow:
1. Run `pyrefly check .` once at the start to get the full error list
2. Fix ALL reported errors in a single pass — do not re-run pyrefly check between files
3. After fixing everything, run `pyrefly check .` once to verify — if clean, you are done'

SKILL_D='# Pyrefly Type Checker

Run `pyrefly check --output-format min-text .` to get type errors (one per line).

Workflow:
1. Run pyrefly check once at the start to get the full error list
2. Fix ALL reported errors in a single pass — do not re-run pyrefly check between files
3. After fixing everything, run `pyrefly check --output-format min-text .` once to verify — if clean, you are done'

# run_claude WORKDIR OUTFILE
# Runs claude -p from inside WORKDIR, extracts the JSON result line to OUTFILE.
run_claude() {
    local workdir="$1"
    local outfile="$2"
    local raw
    raw=$(cd "$workdir" && claude -p "$PROMPT" \
        --output-format json \
        --dangerously-skip-permissions \
        --max-turns 40 \
        --model sonnet \
        --no-session-persistence \
        2>/dev/null) || true
    echo "$raw" | grep '^\s*{' | tail -1 > "$outfile"
}

# run_timed LABEL WORKDIR OUTFILE WALL_FILE
run_timed() {
    local label="$1"
    local workdir="$2"
    local outfile="$3"
    local wall_file="$4"

    local start end wall_ms
    start=$(date +%s%3N)
    run_claude "$workdir" "$outfile"
    end=$(date +%s%3N)

    wall_ms=$(( end - start ))
    echo "$wall_ms" > "$wall_file"
    echo "  [$label] Wall time: $((wall_ms / 1000))s (${wall_ms}ms)"
}

# --- Prepare a working directory, optionally injecting a skill file ---
# prepare_workdir DEST_DIR [SKILL_CONTENT]
prepare_workdir() {
    local dest="$1"
    local skill="${2:-}"
    rm -rf "$dest"
    cp -r "$PROJECT_SRC" "$dest"
    if [[ -n "$skill" ]]; then
        mkdir -p "$dest/.claude/skills"
        echo "$skill" > "$dest/.claude/skills/pyrefly-check.md"
    fi
}

if $PARALLEL; then
    # =========================================================================
    # PARALLEL MODE: launch runs in batches (default: all at once)
    # =========================================================================
    echo "--- Preparing working directories ---"

    for i in $(seq 1 "$NUM_RUNS"); do
        prepare_workdir "$SCRIPT_DIR/run_without_$i"
        prepare_workdir "$SCRIPT_DIR/run_with_$i" "$SKILL_B"
        if $THREE_WAY; then
            prepare_workdir "$SCRIPT_DIR/run_optimized_$i" "$SKILL_C"
        fi
        if $FOUR_WAY; then
            prepare_workdir "$SCRIPT_DIR/run_mintext_$i" "$SKILL_D"
        fi
    done

    # Build a flat list of all runs: "LABEL WORKDIR PREFIX INDEX"
    ALL_RUNS=()
    for i in $(seq 1 "$NUM_RUNS"); do
        ALL_RUNS+=("A-$i $SCRIPT_DIR/run_without_$i a $i")
        ALL_RUNS+=("B-$i $SCRIPT_DIR/run_with_$i b $i")
        if $THREE_WAY; then
            ALL_RUNS+=("C-$i $SCRIPT_DIR/run_optimized_$i c $i")
        fi
        if $FOUR_WAY; then
            ALL_RUNS+=("D-$i $SCRIPT_DIR/run_mintext_$i d $i")
        fi
    done

    TOTAL=${#ALL_RUNS[@]}
    BATCH_NUM=0

    echo "--- Launching $TOTAL Claude runs (batch size: $BATCH_SIZE) ---"

    for ((start=0; start<TOTAL; start+=BATCH_SIZE)); do
        BATCH_NUM=$((BATCH_NUM + 1))
        end=$((start + BATCH_SIZE))
        if [[ $end -gt $TOTAL ]]; then end=$TOTAL; fi
        batch_count=$((end - start))

        echo ""
        echo "--- Batch $BATCH_NUM: launching $batch_count runs ($(( start + 1 ))-$end of $TOTAL) ---"

        PIDS=()
        for ((j=start; j<end; j++)); do
            read -r label workdir prefix idx <<< "${ALL_RUNS[$j]}"
            run_timed "$label" "$workdir" "$RESULTS_DIR/run_${prefix}_${idx}.json" "$RESULTS_DIR/run_${prefix}_${idx}_wall_ms.txt" &
            PIDS+=($!)
        done

        FAILURES=0
        for pid in "${PIDS[@]}"; do
            if ! wait "$pid"; then
                FAILURES=$((FAILURES + 1))
            fi
        done

        if [[ $FAILURES -gt 0 ]]; then
            echo "  Warning: $FAILURES run(s) in batch $BATCH_NUM exited with non-zero status"
        fi

        echo "--- Batch $BATCH_NUM complete ---"
    done

    echo ""
    echo "--- All $TOTAL runs complete ---"

else
    # =========================================================================
    # SEQUENTIAL MODE (default): run one at a time
    # =========================================================================

    for i in $(seq 1 "$NUM_RUNS"); do
        echo "=== Run A (without Pyrefly) — iteration $i/$NUM_RUNS ==="
        prepare_workdir "$SCRIPT_DIR/run_without_$i"
        run_timed "A-$i" "$SCRIPT_DIR/run_without_$i" "$RESULTS_DIR/run_a_${i}.json" "$RESULTS_DIR/run_a_${i}_wall_ms.txt"
    done

    for i in $(seq 1 "$NUM_RUNS"); do
        echo "=== Run B (with Pyrefly) — iteration $i/$NUM_RUNS ==="
        prepare_workdir "$SCRIPT_DIR/run_with_$i" "$SKILL_B"
        run_timed "B-$i" "$SCRIPT_DIR/run_with_$i" "$RESULTS_DIR/run_b_${i}.json" "$RESULTS_DIR/run_b_${i}_wall_ms.txt"
    done

fi

echo ""
echo "=== Correctness check: running pyrefly on completed workdirs ==="

check_correctness() {
    local label="$1"
    local workdir="$2"
    local errors
    if [[ -d "$workdir" ]]; then
        errors=$(cd "$workdir" && pyrefly check . 2>&1 | tail -1)
        echo "  [$label] $errors"
    else
        echo "  [$label] workdir not found"
    fi
}

for i in $(seq 1 "$NUM_RUNS"); do
    check_correctness "A-$i" "$SCRIPT_DIR/run_without_$i"
    check_correctness "B-$i" "$SCRIPT_DIR/run_with_$i"
    if $THREE_WAY; then
        check_correctness "C-$i" "$SCRIPT_DIR/run_optimized_$i"
    fi
    if $FOUR_WAY; then
        check_correctness "D-$i" "$SCRIPT_DIR/run_mintext_$i"
    fi
done

echo ""
echo "=== Pyrefly check timing ==="
for i in 1 2 3; do
    start_ms=$(date +%s%3N)
    cd "$SCRIPT_DIR/project_modified" && pyrefly check . > /dev/null 2>&1
    end_ms=$(date +%s%3N)
    echo "  pyrefly check (full-text) run $i: $((end_ms - start_ms))ms"
done
for i in 1 2 3; do
    start_ms=$(date +%s%3N)
    cd "$SCRIPT_DIR/project_modified" && pyrefly check --output-format min-text . > /dev/null 2>&1
    end_ms=$(date +%s%3N)
    echo "  pyrefly check (min-text) run $i: $((end_ms - start_ms))ms"
done

echo ""
echo "=== Generating comparison ==="

# --- Compare results ---
RESULTS_DIR="$RESULTS_DIR" FOUR_WAY="$FOUR_WAY" THREE_WAY="$THREE_WAY" python3 << 'PYEOF'
import json
import os
import sys
from pathlib import Path

results_dir = Path(os.environ["RESULTS_DIR"])
three_way = os.environ.get("THREE_WAY", "false") == "true"
four_way = os.environ.get("FOUR_WAY", "false") == "true"


def parse_run(filepath):
    """Parse a Claude JSON output file and extract metrics."""
    try:
        with open(filepath) as f:
            data = json.load(f)
    except (json.JSONDecodeError, FileNotFoundError) as e:
        print(f"Warning: Could not parse {filepath}: {e}", file=sys.stderr)
        return None

    wall_path = str(filepath).replace(".json", "_wall_ms.txt")
    try:
        wall_ms = int(Path(wall_path).read_text().strip())
    except (FileNotFoundError, ValueError):
        wall_ms = 0

    mu = data.get("modelUsage", {})
    input_tok = sum(v.get("inputTokens", 0) for v in mu.values())
    output_tok = sum(v.get("outputTokens", 0) for v in mu.values())
    cache_create = sum(v.get("cacheCreationInputTokens", 0) for v in mu.values())
    cache_read = sum(v.get("cacheReadInputTokens", 0) for v in mu.values())

    return {
        "input_tokens": input_tok,
        "output_tokens": output_tok,
        "cache_create": cache_create,
        "cache_read": cache_read,
        "total_tokens": input_tok + output_tok + cache_create + cache_read,
        "num_turns": data.get("num_turns", 0),
        "duration_ms": data.get("duration_ms", 0),
        "wall_ms": wall_ms,
    }


def avg_results(results):
    if not results:
        return None
    n = len(results)
    return {key: sum(r[key] for r in results) / n for key in results[0]}


def collect_runs(prefix):
    runs = []
    i = 1
    while True:
        p = results_dir / f"run_{prefix}_{i}.json"
        if not p.exists():
            break
        r = parse_run(p)
        if r:
            runs.append(r)
        i += 1
    return runs


runs_a = collect_runs("a")
runs_b = collect_runs("b")
runs_c = collect_runs("c") if (three_way or four_way) else []
runs_d = collect_runs("d") if four_way else []

if not runs_a or not runs_b:
    print("Error: Need at least one result for A and B.", file=sys.stderr)
    sys.exit(1)

a = avg_results(runs_a)
b = avg_results(runs_b)
c = avg_results(runs_c) if runs_c else None
d = avg_results(runs_d) if runs_d else None


def delta(base_val, comp_val):
    if base_val == 0:
        return "—"
    pct = ((comp_val - base_val) / base_val) * 100
    return f"{pct:+.0f}%"


def fmt_ms(ms):
    return f"{ms/1000:.1f}s" if ms >= 1000 else f"{ms:.0f}ms"



if d is not None:
    # Four-way comparison
    table = f"""# Benchmark Results: 4-Way Comparison

Scenario: `get_user()` return type changed from `User` to `User | None`.
14 consumer files have broken callsites. Task: find and fix all of them.
Runs per approach: {len(runs_a)}

- **A: No Pyrefly** — agent uses only code reading and reasoning
- **B: Original Skill** — agent runs `pyrefly check` before edits and after edits
- **C: Optimized Skill** — agent runs `pyrefly check` once at start, fixes all in one pass, verifies once
- **D: Min-Text Skill** — like C but uses `--output-format min-text` for compact diagnostics

## Token Comparison (averaged)

| Metric | A: No Pyrefly | B: Original | C: Optimized | D: Min-Text | B vs A | C vs A | D vs A |
|--------|-------------:|-----------:|------------:|-----------:|-------:|-------:|-------:|
| Input tokens | {a['input_tokens']:,.0f} | {b['input_tokens']:,.0f} | {c['input_tokens']:,.0f} | {d['input_tokens']:,.0f} | {delta(a['input_tokens'], b['input_tokens'])} | {delta(a['input_tokens'], c['input_tokens'])} | {delta(a['input_tokens'], d['input_tokens'])} |
| Output tokens | {a['output_tokens']:,.0f} | {b['output_tokens']:,.0f} | {c['output_tokens']:,.0f} | {d['output_tokens']:,.0f} | {delta(a['output_tokens'], b['output_tokens'])} | {delta(a['output_tokens'], c['output_tokens'])} | {delta(a['output_tokens'], d['output_tokens'])} |
| Cache creation | {a['cache_create']:,.0f} | {b['cache_create']:,.0f} | {c['cache_create']:,.0f} | {d['cache_create']:,.0f} | {delta(a['cache_create'], b['cache_create'])} | {delta(a['cache_create'], c['cache_create'])} | {delta(a['cache_create'], d['cache_create'])} |
| Cache read | {a['cache_read']:,.0f} | {b['cache_read']:,.0f} | {c['cache_read']:,.0f} | {d['cache_read']:,.0f} | {delta(a['cache_read'], b['cache_read'])} | {delta(a['cache_read'], c['cache_read'])} | {delta(a['cache_read'], d['cache_read'])} |
| **Total tokens** | **{a['total_tokens']:,.0f}** | **{b['total_tokens']:,.0f}** | **{c['total_tokens']:,.0f}** | **{d['total_tokens']:,.0f}** | **{delta(a['total_tokens'], b['total_tokens'])}** | **{delta(a['total_tokens'], c['total_tokens'])}** | **{delta(a['total_tokens'], d['total_tokens'])}** |
| Turns | {a['num_turns']:.0f} | {b['num_turns']:.0f} | {c['num_turns']:.0f} | {d['num_turns']:.0f} | {delta(a['num_turns'], b['num_turns'])} | {delta(a['num_turns'], c['num_turns'])} | {delta(a['num_turns'], d['num_turns'])} |
| API duration | {fmt_ms(a['duration_ms'])} | {fmt_ms(b['duration_ms'])} | {fmt_ms(c['duration_ms'])} | {fmt_ms(d['duration_ms'])} | {delta(a['duration_ms'], b['duration_ms'])} | {delta(a['duration_ms'], c['duration_ms'])} | {delta(a['duration_ms'], d['duration_ms'])} |
| Wall time | {fmt_ms(a['wall_ms'])} | {fmt_ms(b['wall_ms'])} | {fmt_ms(c['wall_ms'])} | {fmt_ms(d['wall_ms'])} | {delta(a['wall_ms'], b['wall_ms'])} | {delta(a['wall_ms'], c['wall_ms'])} | {delta(a['wall_ms'], d['wall_ms'])} |
"""
elif c is not None:
    # Three-way comparison
    table = f"""# Benchmark Results: 3-Way Comparison

Scenario: `get_user()` return type changed from `User` to `User | None`.
14 consumer files have broken callsites. Task: find and fix all of them.
Runs per approach: {len(runs_a)}

- **A: No Pyrefly** — agent uses only code reading and reasoning
- **B: Original Skill** — agent runs `pyrefly check` before edits and after edits
- **C: Optimized Skill** — agent runs `pyrefly check` once at start, fixes all in one pass, verifies once

## Token Comparison (averaged)

| Metric | A: No Pyrefly | B: Original Skill | C: Optimized Skill | B vs A | C vs A |
|--------|-------------:|-----------------:|-------------------:|-------:|-------:|
| Input tokens | {a['input_tokens']:,.0f} | {b['input_tokens']:,.0f} | {c['input_tokens']:,.0f} | {delta(a['input_tokens'], b['input_tokens'])} | {delta(a['input_tokens'], c['input_tokens'])} |
| Output tokens | {a['output_tokens']:,.0f} | {b['output_tokens']:,.0f} | {c['output_tokens']:,.0f} | {delta(a['output_tokens'], b['output_tokens'])} | {delta(a['output_tokens'], c['output_tokens'])} |
| Cache creation | {a['cache_create']:,.0f} | {b['cache_create']:,.0f} | {c['cache_create']:,.0f} | {delta(a['cache_create'], b['cache_create'])} | {delta(a['cache_create'], c['cache_create'])} |
| Cache read | {a['cache_read']:,.0f} | {b['cache_read']:,.0f} | {c['cache_read']:,.0f} | {delta(a['cache_read'], b['cache_read'])} | {delta(a['cache_read'], c['cache_read'])} |
| **Total tokens** | **{a['total_tokens']:,.0f}** | **{b['total_tokens']:,.0f}** | **{c['total_tokens']:,.0f}** | **{delta(a['total_tokens'], b['total_tokens'])}** | **{delta(a['total_tokens'], c['total_tokens'])}** |
| Turns | {a['num_turns']:.0f} | {b['num_turns']:.0f} | {c['num_turns']:.0f} | {delta(a['num_turns'], b['num_turns'])} | {delta(a['num_turns'], c['num_turns'])} |
| API duration | {fmt_ms(a['duration_ms'])} | {fmt_ms(b['duration_ms'])} | {fmt_ms(c['duration_ms'])} | {delta(a['duration_ms'], b['duration_ms'])} | {delta(a['duration_ms'], c['duration_ms'])} |
| Wall time | {fmt_ms(a['wall_ms'])} | {fmt_ms(b['wall_ms'])} | {fmt_ms(c['wall_ms'])} | {delta(a['wall_ms'], b['wall_ms'])} | {delta(a['wall_ms'], c['wall_ms'])} |
"""
else:
    # Two-way comparison
    table = f"""# Benchmark Results: Claude WITH vs WITHOUT Pyrefly

Scenario: `get_user()` return type changed from `User` to `User | None`.
14 consumer files have broken callsites. Task: find and fix all of them.
Runs per approach: {len(runs_a)}

## Comparison

| Metric | Without Pyrefly | With Pyrefly | Delta |
|--------|----------------:|-------------:|------:|
| Input tokens | {a['input_tokens']:,.0f} | {b['input_tokens']:,.0f} | {delta(a['input_tokens'], b['input_tokens'])} |
| Output tokens | {a['output_tokens']:,.0f} | {b['output_tokens']:,.0f} | {delta(a['output_tokens'], b['output_tokens'])} |
| Cache creation tokens | {a['cache_create']:,.0f} | {b['cache_create']:,.0f} | {delta(a['cache_create'], b['cache_create'])} |
| Cache read tokens | {a['cache_read']:,.0f} | {b['cache_read']:,.0f} | {delta(a['cache_read'], b['cache_read'])} |
| **Total tokens** | **{a['total_tokens']:,.0f}** | **{b['total_tokens']:,.0f}** | **{delta(a['total_tokens'], b['total_tokens'])}** |
| Turns | {a['num_turns']:.0f} | {b['num_turns']:.0f} | {delta(a['num_turns'], b['num_turns'])} |
| API duration | {fmt_ms(a['duration_ms'])} | {fmt_ms(b['duration_ms'])} | {delta(a['duration_ms'], b['duration_ms'])} |
| Wall time | {fmt_ms(a['wall_ms'])} | {fmt_ms(b['wall_ms'])} | {delta(a['wall_ms'], b['wall_ms'])} |
"""

print(table)
out_path = results_dir / "comparison.md"
out_path.write_text(table)
print(f"Results written to {out_path}")
PYEOF

echo ""
echo "=== Benchmark complete ==="
echo "Raw results: $RESULTS_DIR/"
echo "Comparison:  $RESULTS_DIR/comparison.md"
