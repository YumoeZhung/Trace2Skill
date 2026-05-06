#!/bin/bash
cd /Users/yumeng/Documents/Projects/trace2skill-official

echo "=== $(date) === V3 DEEPENING experiment pipeline ==="

export OPENAI_BASE_URL=http://127.0.0.1:8100/v1
export OPENAI_API_KEY=nd-placeholder

DATA_PATH=data/spreadsheetbench_verified/spreadsheetbench_verified_400
MODEL="qwen/qwen3.5-122b-a10b"
WORKERS=2
SEED=41
GENERATION_CONFIG=gen_config/qwen3.5_35B_122B_instruct_reasoning.json
THINK_GENERATION_CONFIG=gen_config/qwen3.5_35B_122B_thinking_reasoning.json

ROOT=outputs/v3_deepening
BASELINE_DIR="$ROOT/baseline_run"
EVOLVE_ROOT="$ROOT/skill_evolution_seed_${SEED}"
EVOLUTION_DIR="$EVOLVE_ROOT/error_driven_skill_evolution"
EVOLVED_SKILLS="$EVOLUTION_DIR/skills"
EVOLVED_RUN_DIR="$ROOT/evolved_run_seed_${SEED}"
BASELINE_EVAL_DIR="$ROOT/baseline_eval"
CLI_ONLY_DIR="$ROOT/cli_only_baseline"

# Step 0: Check proxy
if ! curl -s http://127.0.0.1:8100/v1/models > /dev/null 2>&1; then
  echo "[0] WARNING: Proxy not running! Starting..."
  python3 nodesk_proxy.py --port 8100 &
  sleep 3
fi
echo "[0] Proxy OK."

# ============================================================
# Stage 1: Trajectory generation on evolving set (0-200) with Human-Written skill
# ============================================================
echo ""
echo "=== $(date) === Stage 1: Trajectory Generation (cli_skill_preloaded) ==="

mkdir -p "$BASELINE_DIR"/{logs,work,outputs}

python3 run_spreadsheetbench.py \
  --data_path "$DATA_PATH" \
  --model "$MODEL" \
  --agent cli_skill_preloaded \
  --skills_dir spreadsheet_agent/skills \
  --log_dir "$BASELINE_DIR/logs" \
  --log_format markdown \
  --working_dir "$BASELINE_DIR/work" \
  --output_dir "$BASELINE_DIR/outputs" \
  --max_turns 100 \
  --workers "$WORKERS" \
  --seeds "$SEED" \
  --generation_config "$GENERATION_CONFIG" \
  --start_idx 0 \
  --end_idx 200 \
  >> "$BASELINE_DIR/stage1.log" 2>&1

echo "  Stage 1 exit=$? logs=$(ls $BASELINE_DIR/logs/ 2>/dev/null | wc -l)"

# ============================================================
# Stage 1.5: Official eval + analyze results
# ============================================================
echo ""
echo "=== $(date) === Stage 1.5: Official Eval + Analyze Results ==="

python3 evaluate_with_official.py \
  --data_path "$DATA_PATH" \
  --output_dir "$BASELINE_DIR/outputs" \
  --verbose \
  --start_idx 0 --end_idx 200 \
  >> "$BASELINE_DIR/eval.log" 2>&1
echo "  Eval exit=$?"

python3 analyze_results.py \
  --eval_results "$BASELINE_DIR/outputs/eval_official_results.json" \
  --log_dir "$BASELINE_DIR/logs" \
  >> "$BASELINE_DIR/analyze.log" 2>&1
echo "  Analyze exit=$?"

# ============================================================
# Stage 2: Error Analysis (agentic) + Success Analysis (LLM)
# ============================================================
echo ""
echo "=== $(date) === Stage 2: Error + Success Analysis ==="

mkdir -p "$BASELINE_DIR/error_analysis" "$BASELINE_DIR/success_analysis"

python3 analysis/run_error_analysis.py \
  --data_path "$DATA_PATH" \
  --work_dir "$BASELINE_DIR/work" \
  --logs_dir "$BASELINE_DIR/logs" \
  --output_dir "$BASELINE_DIR/error_analysis" \
  --model "$MODEL" \
  --workers "$WORKERS" \
  --generation_config "$GENERATION_CONFIG" \
  --max_turns 100 \
  >> "$BASELINE_DIR/error_analysis/run.log" 2>&1 &
PID_ERR=$!

python3 analysis/run_success_analysis_llm.py \
  --logs_dir "$BASELINE_DIR/logs" \
  --output_dir "$BASELINE_DIR/success_analysis" \
  --model "$MODEL" \
  --max_workers "$WORKERS" \
  --generation_config "$THINK_GENERATION_CONFIG" \
  >> "$BASELINE_DIR/success_analysis/run.log" 2>&1 &
PID_SUC=$!

echo "  Error PID=$PID_ERR, Success PID=$PID_SUC"
wait $PID_ERR; echo "  Error Analysis done (exit=$?)"
wait $PID_SUC; echo "  Success Analysis done (exit=$?)"

# ============================================================
# Stage 2.5: Parse analysis outputs
# ============================================================
echo ""
echo "=== $(date) === Stage 2.5: Parse Analysis Outputs ==="

python3 analysis/parse_error_analysis_outputs.py \
  --input_dir "$BASELINE_DIR/error_analysis" \
  --output "$BASELINE_DIR/error_analysis_parsed.json" \
  >> "$BASELINE_DIR/parse_error.log" 2>&1
echo "  Parse error exit=$?"

python3 analysis/parse_success_analysis_outputs.py \
  --input_dir "$BASELINE_DIR/success_analysis" \
  --output "$BASELINE_DIR/success_analysis_parsed.json" \
  >> "$BASELINE_DIR/parse_success.log" 2>&1
echo "  Parse success exit=$?"

# ============================================================
# Stage 3: Skill Evolution (+Error)
# ============================================================
echo ""
echo "=== $(date) === Stage 3: Skill Evolution (+Error) ==="

mkdir -p "$EVOLVED_SKILLS"
cp -r spreadsheet_agent/skills/. "$EVOLVED_SKILLS"

python3 -m skill_evolver.run_parallel_skill_evolution \
  --input-json "$BASELINE_DIR/error_analysis_parsed.json" \
  --skill-dir "$EVOLVED_SKILLS/xlsx" \
  --model "$MODEL" \
  --verbose \
  --batch-size 1 \
  --changelog "$EVOLUTION_DIR/change.log" \
  --save-intermediates \
  --intermediates-dir "$EVOLUTION_DIR/intermediates" \
  --max-workers "$WORKERS" \
  --prompt generic \
  --generation-config "$THINK_GENERATION_CONFIG" \
  --parse-failure-dir "$EVOLUTION_DIR/parse_failures" \
  --patch-pipeline json \
  --seed "$SEED" \
  >> "$EVOLUTION_DIR/run.log" 2>&1
echo "  +Error Evolution exit=$?"
echo "  Evolved SKILL.md lines: $(wc -l < "$EVOLVED_SKILLS/xlsx/SKILL.md" 2>/dev/null || echo 'N/A')"

# ============================================================
# Stage 3b: +Success and +Combined Evolution
# ============================================================
echo ""
echo "=== $(date) === Stage 3b: +Success and +Combined Evolution ==="

SUCCESS_EVOLUTION_DIR="$EVOLVE_ROOT/success_driven_skill_evolution"
SUCCESS_EVOLVED_SKILLS="$SUCCESS_EVOLUTION_DIR/skills"
mkdir -p "$SUCCESS_EVOLVED_SKILLS"
cp -r spreadsheet_agent/skills/. "$SUCCESS_EVOLVED_SKILLS"

python3 -m skill_evolver.run_parallel_skill_evolution \
  --input-json "$BASELINE_DIR/success_analysis_parsed.json" \
  --skill-dir "$SUCCESS_EVOLVED_SKILLS/xlsx" \
  --model "$MODEL" \
  --verbose \
  --batch-size 1 \
  --save-intermediates \
  --intermediates-dir "$SUCCESS_EVOLUTION_DIR/intermediates" \
  --max-workers "$WORKERS" \
  --prompt generic \
  --generation-config "$THINK_GENERATION_CONFIG" \
  --patch-pipeline json \
  --seed "$SEED" \
  >> "$SUCCESS_EVOLUTION_DIR/run.log" 2>&1
echo "  +Success Evolution exit=$?"

COMBINED_EVOLUTION_DIR="$EVOLVE_ROOT/combined_skill_evolution"
COMBINED_EVOLVED_SKILLS="$COMBINED_EVOLUTION_DIR/skills"
mkdir -p "$COMBINED_EVOLVED_SKILLS"
cp -r spreadsheet_agent/skills/. "$COMBINED_EVOLVED_SKILLS"

python3 -m skill_evolver.run_parallel_combined_skill_evolution \
  --error-json "$BASELINE_DIR/error_analysis_parsed.json" \
  --success-json "$BASELINE_DIR/success_analysis_parsed.json" \
  --skill-dir "$COMBINED_EVOLVED_SKILLS/xlsx" \
  --model "$MODEL" \
  --verbose \
  --batch-size 1 \
  --save-intermediates \
  --intermediates-dir "$COMBINED_EVOLUTION_DIR/intermediates" \
  --max-workers "$WORKERS" \
  --prompt generic \
  --generation-config "$THINK_GENERATION_CONFIG" \
  --patch-pipeline json \
  --seed "$SEED" \
  >> "$COMBINED_EVOLUTION_DIR/run.log" 2>&1
echo "  +Combined Evolution exit=$?"

# ============================================================
# Stage 4: Evaluation on test set (200-400)
# ============================================================
echo ""
echo "=== $(date) === Stage 4: Evaluation on test set ==="

run_eval() {
  local label=$1; local agent=$2; local skills_dir=$3; local out_dir=$4
  mkdir -p "$out_dir"/{logs,work,outputs}
  echo "  [$label] Starting..."

  local agent_args="--agent $agent"
  if [ "$agent" = "cli_skill_preloaded" ]; then
    agent_args="$agent_args --skills_dir $skills_dir"
  fi

  python3 run_spreadsheetbench.py \
    --data_path "$DATA_PATH" \
    --model "$MODEL" \
    $agent_args \
    --log_dir "$out_dir/logs" \
    --log_format markdown \
    --working_dir "$out_dir/work" \
    --output_dir "$out_dir/outputs" \
    --max_turns 100 \
    --workers "$WORKERS" \
    --seeds "$SEED" \
    --generation_config "$GENERATION_CONFIG" \
    --start_idx 200 --end_idx 400 \
    >> "$out_dir/run.log" 2>&1

  local ec=$?; echo "  [$label] Done (exit=$ec)"; return $ec
}

# Batch 1: Baseline + Error
run_eval "Baseline" "cli_skill_preloaded" "spreadsheet_agent/skills" "$BASELINE_EVAL_DIR" &
PID1=$!

run_eval "+Error" "cli_skill_preloaded" "$EVOLVED_SKILLS" "$EVOLVED_RUN_DIR" &
PID2=$!

echo "  Batch 1 PIDs: Baseline=$PID1, +Error=$PID2"
wait $PID1; echo "=== $(date) === Baseline DONE ==="
wait $PID2; echo "=== $(date) === +Error DONE ==="

# Batch 2: Success + Combined
run_eval "+Success" "cli_skill_preloaded" "$SUCCESS_EVOLVED_SKILLS" "$ROOT/success_eval_seed_${SEED}" &
PID3=$!

run_eval "+Combined" "cli_skill_preloaded" "$COMBINED_EVOLVED_SKILLS" "$ROOT/combined_eval_seed_${SEED}" &
PID4=$!

echo "  Batch 2 PIDs: +Success=$PID3, +Combined=$PID4"
wait $PID3; echo "=== $(date) === +Success DONE ==="
wait $PID4; echo "=== $(date) === +Combined DONE ==="

# ============================================================
# Stage 5: Official evaluation
# ============================================================
echo ""
echo "=== $(date) === Stage 5: Official Evaluation ==="

for eval_dir in "$BASELINE_EVAL_DIR" "$EVOLVED_RUN_DIR" "$ROOT/success_eval_seed_${SEED}" "$ROOT/combined_eval_seed_${SEED}"; do
  label=$(basename "$eval_dir")
  echo "  Evaluating: $label"
  python3 evaluate_with_official.py \
    --data_path "$DATA_PATH" \
    --output_dir "$eval_dir/outputs" \
    --verbose \
    --start_idx 200 --end_idx 400 \
    >> "$eval_dir/eval_results.log" 2>&1
  echo "  $label eval exit=$?"
done

# ============================================================
# Summary
# ============================================================
echo ""
echo "=== $(date) === V3 DEEPENING COMPLETE ==="
echo "Results:"
for eval_dir in "$BASELINE_EVAL_DIR" "$EVOLVED_RUN_DIR" "$ROOT/success_eval_seed_${SEED}" "$ROOT/combined_eval_seed_${SEED}"; do
  label=$(basename "$eval_dir")
  if [ -f "$eval_dir/outputs/eval_official_results.json" ]; then
    acc=$(python3 -c "import json; r=json.load(open('$eval_dir/outputs/eval_official_results.json')); print(f\"{sum(1 for x in r['results'] if x['success'])}/{len(r['results'])}\")" 2>/dev/null)
    echo "  $label: $acc"
  else
    echo "  $label: no results"
  fi
done

echo "DONE."
