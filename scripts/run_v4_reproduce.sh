#!/bin/bash
cd /Users/yumeng/Documents/Projects/trace2skill-official

echo "=== $(date) === V4 Reproduction Pipeline ==="
echo "Strictly following README §4 Reproduction Note"
echo "API: Dashscope direct OpenAI-compatible"
echo ""

# ============================================================
# Environment
# ============================================================
export OPENAI_BASE_URL="https://dashscope.aliyuncs.com/compatible-mode/v1"
export OPENAI_API_KEY="sk-dcae1026f5f34f748183bd66fcaaae89"

DATA_PATH=data/spreadsheetbench_verified/spreadsheetbench_verified_400
MODEL="qwen3.5-122b-a10b"
WORKERS=2
GENERATION_CONFIG=gen_config/qwen3.5_35B_122B_instruct_reasoning.json
THINK_GENERATION_CONFIG=gen_config/qwen3.5_35B_122B_thinking_reasoning.json

ROOT=outputs/v4_reproduce
BASELINE_DIR="$ROOT/baseline_run"

mkdir -p "$ROOT"

# ============================================================
# Phase 2: Shared stages (run once)
# ============================================================

# 2.1 Training-set baseline trajectory generation (0:200)
echo "=== $(date) === [2.1] Baseline trajectory generation (train 0:200) ==="
if [ -f "$BASELINE_DIR/outputs/results.json" ]; then
  echo "  SKIP: already exists"
else
  python3 run_spreadsheetbench.py \
    --data_path "$DATA_PATH" \
    --model "$MODEL" \
    --agent cli_skill_preloaded \
    --log_dir "$BASELINE_DIR/logs" \
    --log_format markdown \
    --working_dir "$BASELINE_DIR/work" \
    --output_dir "$BASELINE_DIR/outputs" \
    --max_turns 100 \
    --workers "$WORKERS" \
    --skills_dir spreadsheet_agent/skills \
    --seeds 41 \
    --generation_config "$GENERATION_CONFIG" \
    --start_idx 0 \
    --end_idx 200
  echo "  [2.1] exit=$?"
fi

# 2.2 Evaluate baseline on training set
echo "=== $(date) === [2.2] Evaluate baseline (train 0:200) ==="
python3 evaluate_with_official.py \
  --data_path "$DATA_PATH" \
  --output_dir "$BASELINE_DIR/outputs" \
  --verbose \
  --start_idx 0 \
  --end_idx 200
echo "  [2.2] exit=$?"

# 2.3 Analyze results
echo "=== $(date) === [2.3] Analyze results ==="
python3 analyze_results.py \
  --eval_results "$BASELINE_DIR/outputs/eval_official_results.json" \
  --log_dir "$BASELINE_DIR/logs"
echo "  [2.3] exit=$?"

# 2.4 Error analysis (agentic, instruct config)
echo "=== $(date) === [2.4] Error analysis (agentic) ==="
if [ -d "$BASELINE_DIR/error_analysis" ] && [ -n "$(ls -A "$BASELINE_DIR/error_analysis" 2>/dev/null)" ]; then
  echo "  SKIP: already populated"
else
  python3 analysis/run_error_analysis.py \
    --data_path "$DATA_PATH" \
    --work_dir "$BASELINE_DIR/work" \
    --logs_dir "$BASELINE_DIR/logs" \
    --output_dir "$BASELINE_DIR/error_analysis" \
    --model "$MODEL" \
    --workers "$WORKERS" \
    --generation_config "$GENERATION_CONFIG" \
    --max_turns 100
  echo "  [2.4] exit=$?"
fi

# 2.5 Success analysis (single-call, thinking config)
echo "=== $(date) === [2.5] Success analysis ==="
if [ -d "$BASELINE_DIR/success_analysis" ] && [ -n "$(ls -A "$BASELINE_DIR/success_analysis" 2>/dev/null)" ]; then
  echo "  SKIP: already populated"
else
  python3 analysis/run_success_analysis_llm.py \
    --logs_dir "$BASELINE_DIR/logs" \
    --output_dir "$BASELINE_DIR/success_analysis" \
    --model "$MODEL" \
    --max_workers "$WORKERS" \
    --generation_config "$THINK_GENERATION_CONFIG"
  echo "  [2.5] exit=$?"
fi

# 2.6 Parse analysis outputs
echo "=== $(date) === [2.6] Parse analysis outputs ==="
python3 analysis/parse_error_analysis_outputs.py \
  --input_dir "$BASELINE_DIR/error_analysis" \
  --output "$BASELINE_DIR/error_analysis_parsed.json" \
  > "$BASELINE_DIR/error_analysis_parsed.log" 2>&1
echo "  error parse exit=$?"

python3 analysis/parse_success_analysis_outputs.py \
  --input_dir "$BASELINE_DIR/success_analysis" \
  --output "$BASELINE_DIR/success_analysis_parsed.json" \
  > "$BASELINE_DIR/success_analysis_parsed.log" 2>&1
echo "  success parse exit=$?"

echo ""
echo "=== $(date) === Phase 2 COMPLETE ==="
echo ""

# ============================================================
# Phase 3: Multi-seed evolution + validation + final eval
# ============================================================

SEEDS="41 42 43"

# 3.1 Skill evolution for each seed
for SEED_I in $SEEDS; do
  echo "=== $(date) === [3.1] Skill evolution seed=$SEED_I ==="

  EVOLVE_ROOT="$ROOT/skill_evolution_seed_${SEED_I}"
  EVOLUTION_DIR="$EVOLVE_ROOT/error_driven"
  EVOLVED_SKILLS="$EVOLUTION_DIR/skills"

  if [ -f "$EVOLUTION_DIR/change.log" ]; then
    echo "  SKIP: already completed for seed $SEED_I"
    continue
  fi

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
    --seed "$SEED_I"
  echo "  [3.1] seed=$SEED_I exit=$?"
done

# 3.2 Training-set validation for each seed
echo ""
echo "=== $(date) === [3.2] Training-set validation ==="

for SEED_I in $SEEDS; do
  echo "  --- Validating seed=$SEED_I ---"

  EVOLVED_SKILLS="$ROOT/skill_evolution_seed_${SEED_I}/error_driven/skills"
  VALIDATION_DIR="$ROOT/validation_seed_${SEED_I}"

  # Remove backup dirs left by evolution
  find "$EVOLVED_SKILLS" -maxdepth 1 -name "xlsx_backup_*" -type d -exec rm -rf {} + 2>/dev/null || true

  if [ -f "$VALIDATION_DIR/evolved_outputs/results.json" ]; then
    echo "  SKIP: already exists for seed $SEED_I"
  else
    python3 run_spreadsheetbench.py \
      --data_path "$DATA_PATH" \
      --model "$MODEL" \
      --log_dir "$VALIDATION_DIR/evolved_logs" \
      --working_dir "$VALIDATION_DIR/evolved_work" \
      --output_dir "$VALIDATION_DIR/evolved_outputs" \
      --max_turns 100 \
      --workers "$WORKERS" \
      --skills_dir "$EVOLVED_SKILLS" \
      --seeds "$SEED_I" \
      --generation_config "$GENERATION_CONFIG" \
      --start_idx 0 \
      --end_idx 200
    echo "  seed=$SEED_I run exit=$?"
  fi

  python3 evaluate_with_official.py \
    --data_path "$DATA_PATH" \
    --output_dir "$VALIDATION_DIR/evolved_outputs" \
    --start_idx 0 \
    --end_idx 200
  echo "  seed=$SEED_I eval exit=$?"
done

# 3.3 Select best seed
echo ""
echo "=== $(date) === [3.3] Selecting best seed ==="

BEST_SEED=""
BEST_SCORE="-1"

for SEED_I in $SEEDS; do
  EVAL_FILE="$ROOT/validation_seed_${SEED_I}/evolved_outputs/eval_official_results.json"
  if [ ! -f "$EVAL_FILE" ]; then
    echo "  WARNING: missing eval for seed $SEED_I"
    continue
  fi

  SCORE=$(python3 -c "
import json
with open('$EVAL_FILE') as f:
    data = json.load(f)
s = data.get('summary', {})
acc = s.get('instance_accuracy', s.get('accuracy', 0))
print(f'{acc:.6f}')
")
  echo "  seed=$SEED_I  training_accuracy=$SCORE"

  IS_BETTER=$(python3 -c "print(1 if float('$SCORE') > float('$BEST_SCORE') else 0)")
  if [ "$IS_BETTER" = "1" ]; then
    BEST_SEED=$SEED_I
    BEST_SCORE=$SCORE
  fi
done

echo ""
echo "  >>> BEST SEED: $BEST_SEED (training accuracy: $BEST_SCORE)"
echo ""

if [ -z "$BEST_SEED" ]; then
  echo "ERROR: No valid seed found. Aborting."
  exit 1
fi

# 3.4 Final test-set evaluation (200:400)
echo "=== $(date) === [3.4] Final test-set evaluation ==="

BEST_EVOLVED_SKILLS="$ROOT/skill_evolution_seed_${BEST_SEED}/error_driven/skills"
EVOLVED_RUN_DIR="$ROOT/evolved_run_seed_${BEST_SEED}"
BASELINE_EVAL_DIR="$ROOT/baseline_test_eval"

find "$BEST_EVOLVED_SKILLS" -maxdepth 1 -name "xlsx_backup_*" -type d -exec rm -rf {} + 2>/dev/null || true

# Evolved skill on test set
echo "  Running evolved skill (seed=$BEST_SEED) on test set..."
python3 run_spreadsheetbench.py \
  --data_path "$DATA_PATH" \
  --model "$MODEL" \
  --agent cli_skill_preloaded \
  --log_dir "$EVOLVED_RUN_DIR/logs" \
  --log_format markdown \
  --working_dir "$EVOLVED_RUN_DIR/work" \
  --output_dir "$EVOLVED_RUN_DIR/outputs" \
  --max_turns 100 \
  --workers "$WORKERS" \
  --skills_dir "$BEST_EVOLVED_SKILLS" \
  --seeds "$BEST_SEED" \
  --generation_config "$GENERATION_CONFIG" \
  --start_idx 200 \
  --end_idx 400
echo "  evolved run exit=$?"

python3 evaluate_with_official.py \
  --data_path "$DATA_PATH" \
  --output_dir "$EVOLVED_RUN_DIR/outputs" \
  --verbose \
  --start_idx 200 \
  --end_idx 400
echo "  evolved eval exit=$?"

# Baseline on test set
echo "  Running baseline on test set..."
python3 run_spreadsheetbench.py \
  --data_path "$DATA_PATH" \
  --model "$MODEL" \
  --agent cli_skill_preloaded \
  --log_dir "$BASELINE_EVAL_DIR/logs" \
  --log_format markdown \
  --working_dir "$BASELINE_EVAL_DIR/work" \
  --output_dir "$BASELINE_EVAL_DIR/outputs" \
  --max_turns 100 \
  --workers "$WORKERS" \
  --skills_dir spreadsheet_agent/skills \
  --seeds "$BEST_SEED" \
  --generation_config "$GENERATION_CONFIG" \
  --start_idx 200 \
  --end_idx 400
echo "  baseline run exit=$?"

python3 evaluate_with_official.py \
  --data_path "$DATA_PATH" \
  --output_dir "$BASELINE_EVAL_DIR/outputs" \
  --verbose \
  --start_idx 200 \
  --end_idx 400
echo "  baseline eval exit=$?"

# ============================================================
# Summary
# ============================================================
echo ""
echo "=========================================="
echo "=== $(date) === V4 REPRODUCTION COMPLETE ==="
echo "=========================================="
echo ""
echo "Best seed: $BEST_SEED"
echo ""

echo "--- Baseline (Human-Written) test results ---"
python3 -c "
import json
with open('$BASELINE_EVAL_DIR/outputs/eval_official_results.json') as f:
    s = json.load(f).get('summary', {})
print(f\"  Instance Accuracy: {s.get('instance_accuracy', 'N/A')}\")
print(f\"  Soft Score: {s.get('soft_score', 'N/A')}\")
print(f\"  Hard Score: {s.get('hard_score', 'N/A')}\")
"

echo ""
echo "--- Evolved (+Error, seed=$BEST_SEED) test results ---"
python3 -c "
import json
with open('$EVOLVED_RUN_DIR/outputs/eval_official_results.json') as f:
    s = json.load(f).get('summary', {})
print(f\"  Instance Accuracy: {s.get('instance_accuracy', 'N/A')}\")
print(f\"  Soft Score: {s.get('soft_score', 'N/A')}\")
print(f\"  Hard Score: {s.get('hard_score', 'N/A')}\")
"

echo ""
echo "--- Validation scores (all seeds) ---"
for SEED_I in $SEEDS; do
  EVAL_FILE="$ROOT/validation_seed_${SEED_I}/evolved_outputs/eval_official_results.json"
  if [ -f "$EVAL_FILE" ]; then
    SCORE=$(python3 -c "
import json
with open('$EVAL_FILE') as f:
    s = json.load(f).get('summary', {})
print(s.get('instance_accuracy', 'N/A'))
")
    MARKER=""
    if [ "$SEED_I" = "$BEST_SEED" ]; then MARKER=" <<<< BEST"; fi
    echo "  seed=$SEED_I: $SCORE$MARKER"
  fi
done

echo ""
echo "=== DONE ==="
