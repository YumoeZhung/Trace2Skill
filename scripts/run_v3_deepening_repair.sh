#!/bin/bash
cd /Users/yumeng/Documents/Projects/trace2skill-official

echo "=== $(date) === V3 Deepening Repair ==="

export OPENAI_BASE_URL=http://127.0.0.1:8100/v1
export OPENAI_API_KEY=nd-placeholder

DATA_PATH=data/spreadsheetbench_verified/spreadsheetbench_verified_400
MODEL="qwen/qwen3.5-122b-a10b"
WORKERS=2
SEED=41
GENERATION_CONFIG=gen_config/qwen3.5_35B_122B_instruct_reasoning.json

ROOT=outputs/v3_deepening
ERROR_EVOLVED_SKILLS="$ROOT/skill_evolution_seed_${SEED}/error_driven_skill_evolution/skills"
COMBINED_EVOLVED_SKILLS="$ROOT/skill_evolution_seed_${SEED}/combined_skill_evolution/skills"
SUCCESS_EVOLVED_SKILLS="$ROOT/skill_evolution_seed_${SEED}/success_driven_skill_evolution/skills"

if ! curl -s http://127.0.0.1:8100/v1/models > /dev/null 2>&1; then
  echo "Proxy not running! Starting..."
  python3 nodesk_proxy.py --port 8100 &
  sleep 3
fi
echo "Proxy OK."

run_eval() {
  local label=$1; local agent=$2; local skills_dir=$3; local out_dir=$4
  mkdir -p "$out_dir"/{logs,work,outputs}
  echo "  [$label] Starting at $(date)..."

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

  local ec=$?; echo "  [$label] Done (exit=$ec) at $(date)"; return $ec
}

# ============================================================
# Repair 1: +Error eval (test set)
# ============================================================
echo ""
echo "=== Repair 1: +Error Eval ==="
ERROR_EVAL_DIR="$ROOT/evolved_run_seed_${SEED}"
run_eval "+Error" "cli_skill_preloaded" "$ERROR_EVOLVED_SKILLS" "$ERROR_EVAL_DIR" &
PID_ERR=$!

# ============================================================
# Repair 2: +Combined eval (test set)
# ============================================================
echo ""
echo "=== Repair 2: +Combined Eval ==="
COMBINED_EVAL_DIR="$ROOT/combined_eval_seed_${SEED}"
run_eval "+Combined" "cli_skill_preloaded" "$COMBINED_EVOLVED_SKILLS" "$COMBINED_EVAL_DIR" &
PID_COMB=$!

echo "PIDs: +Error=$PID_ERR, +Combined=$PID_COMB"
wait $PID_ERR; echo "=== +Error DONE ==="
wait $PID_COMB; echo "=== +Combined DONE ==="

# ============================================================
# Official eval for ALL conditions
# ============================================================
echo ""
echo "=== $(date) === Official Evaluation for ALL ==="

for eval_dir in \
  "$ROOT/baseline_eval" \
  "$ERROR_EVAL_DIR" \
  "$ROOT/success_eval_seed_${SEED}" \
  "$COMBINED_EVAL_DIR"; do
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
echo "=== $(date) === FINAL RESULTS ==="
for eval_dir in \
  "$ROOT/baseline_eval" \
  "$ERROR_EVAL_DIR" \
  "$ROOT/success_eval_seed_${SEED}" \
  "$COMBINED_EVAL_DIR"; do
  label=$(basename "$eval_dir")
  if [ -f "$eval_dir/outputs/eval_official_results.json" ]; then
    acc=$(python3 -c "
import json
r=json.load(open('$eval_dir/outputs/eval_official_results.json'))
total=len(r['results'])
ok=sum(1 for x in r['results'] if x['success'])
print(f'{ok}/{total} = {ok/total*100:.1f}%')
" 2>/dev/null)
    echo "  $label: $acc"
  else
    echo "  $label: no results"
  fi
done
echo "REPAIR DONE."
