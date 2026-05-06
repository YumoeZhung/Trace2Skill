#!/bin/bash
cd /Users/yumeng/Documents/Projects/trace2skill-official

echo "=== $(date) === Starting v2 evaluation pipeline ==="

# Step 0: Start proxy (skip if already running)
if curl -s http://127.0.0.1:8100/v1/models > /dev/null 2>&1; then
  echo "[0] Proxy already running, skipping start."
  PROXY_PID=""
else
  echo "[0] Starting proxy..."
  python3 nodesk_proxy.py --port 8100 &
  PROXY_PID=$!
  sleep 3
  if ! curl -s http://127.0.0.1:8100/v1/models > /dev/null 2>&1; then
    echo "Proxy failed to start"
    kill $PROXY_PID 2>/dev/null
    exit 1
  fi
  echo "[0] Proxy running (PID=$PROXY_PID)"
fi

run_eval() {
  local label=$1
  local skills_dir=$2
  local output_base=$3

  mkdir -p "${output_base}"/{spreadsheetbench,logs}
  echo "  [$label] Starting... (skills_dir=$skills_dir)"

  python3 run_spreadsheetbench.py \
    --data_path data/spreadsheetbench_verified_400 \
    --model "qwen/qwen3.5-122b-a10b" \
    --llm_client nodesk \
    --skills_dir "$skills_dir" \
    --output_dir "${output_base}/spreadsheetbench" \
    --log_dir "${output_base}/logs" \
    --log_format jsonl \
    --start_idx 200 --end_idx 400 \
    --seeds 41 \
    --max_turns 100 \
    --workers 2 \
    --verbose \
    >> "${output_base}/run_final.log" 2>&1

  local exit_code=$?
  echo "  [$label] Finished (exit_code=$exit_code)"
  return $exit_code
}

# Batch 1: Baseline + Error
echo ""
echo "=== $(date) === Batch 1: Baseline + Error ==="

run_eval "Baseline" \
  "experiments/skills/human_written" \
  "outputs/v2_eval_baseline_122b_seed41" &
PID1=$!

run_eval "Error" \
  "outputs/v2_skills_error" \
  "outputs/v2_eval_error_skill_122b_seed41" &
PID2=$!

echo "[Batch 1] PIDs: Baseline=$PID1, Error=$PID2"
wait $PID1; echo "=== $(date) === Baseline DONE ==="
wait $PID2; echo "=== $(date) === Error DONE ==="

# Batch 2: Success + Combined
echo ""
echo "=== $(date) === Batch 2: Success + Combined ==="

run_eval "Success" \
  "outputs/v2_skills_success" \
  "outputs/v2_eval_success_skill_122b_seed41" &
PID3=$!

run_eval "Combined" \
  "outputs/v2_skills_combined" \
  "outputs/v2_eval_combined_skill_122b_seed41" &
PID4=$!

echo "[Batch 2] PIDs: Success=$PID3, Combined=$PID4"
wait $PID3; echo "=== $(date) === Success DONE ==="
wait $PID4; echo "=== $(date) === Combined DONE ==="

# Cleanup
echo ""
echo "=== $(date) === All evaluations complete ==="
if [ -n "$PROXY_PID" ]; then
  kill $PROXY_PID 2>/dev/null
  echo "Proxy stopped."
fi
echo "DONE."
