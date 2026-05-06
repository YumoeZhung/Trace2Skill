#!/bin/bash
cd /Users/yumeng/Documents/Projects/trace2skill-official

echo "=== $(date) === Starting v2 CREATION experiment pipeline ==="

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

STAGE1_DIR="outputs/v2_stage1_creation_122b_seed41"
STAGE2_ERROR_DIR="outputs/v2_stage2_creation_error_analysis_122b_seed41"
STAGE2_SUCCESS_DIR="outputs/v2_stage2_creation_success_analysis_122b_seed41"
STAGE3_ERROR_DIR="outputs/v2_stage3_creation_error_evolution_122b_seed41"
STAGE3_SUCCESS_DIR="outputs/v2_stage3_creation_success_evolution_122b_seed41"
STAGE3_COMBINED_DIR="outputs/v2_stage3_creation_combined_evolution_122b_seed41"

# ============================================================
# Stage 1: Trajectory generation on evolving set (0-199) with No Skill
# ============================================================
echo ""
echo "=== $(date) === Stage 1: Trajectory Generation (No Skill) ==="

mkdir -p "${STAGE1_DIR}"/{spreadsheetbench,logs}

python3 run_spreadsheetbench.py \
  --data_path data/spreadsheetbench_verified_400 \
  --model "qwen/qwen3.5-122b-a10b" \
  --llm_client nodesk \
  --skills_dir "experiments/skills/no_skill" \
  --output_dir "${STAGE1_DIR}/spreadsheetbench" \
  --log_dir "${STAGE1_DIR}/logs" \
  --log_format jsonl \
  --start_idx 0 --end_idx 200 \
  --seeds 41 \
  --max_turns 100 \
  --workers 2 \
  --verbose \
  >> "${STAGE1_DIR}/run.log" 2>&1

echo "  Stage 1 exit_code=$?"
echo "  Output files: $(ls ${STAGE1_DIR}/spreadsheetbench/spreadsheet/ 2>/dev/null | wc -l)"
echo "  Log files: $(ls ${STAGE1_DIR}/logs/ 2>/dev/null | wc -l)"

# ============================================================
# Stage 1.5: Official evaluation + prepare analysis logs
# ============================================================
echo ""
echo "=== $(date) === Stage 1.5: Official Evaluation + Prepare Logs ==="

python3 evaluate_with_official.py \
  --data_path data/spreadsheetbench_verified_400 \
  --output_dir "${STAGE1_DIR}/spreadsheetbench" \
  --start_idx 0 --end_idx 200 \
  >> "${STAGE1_DIR}/eval.log" 2>&1

echo "  Eval exit_code=$?"

python3 scripts/prepare_analysis_logs.py \
  --logs_dir "${STAGE1_DIR}/logs" \
  --eval_results "${STAGE1_DIR}/spreadsheetbench/eval_official_results.json" \
  --output_dir "${STAGE1_DIR}/analysis_logs" \
  >> "${STAGE1_DIR}/prepare_logs.log" 2>&1

echo "  Prepare logs exit_code=$?"
echo "  Analysis logs: $(ls ${STAGE1_DIR}/analysis_logs/ 2>/dev/null | wc -l)"

SUCCEED_COUNT=$(ls ${STAGE1_DIR}/analysis_logs/ 2>/dev/null | grep -c SUCCEED)
FAILED_COUNT=$(ls ${STAGE1_DIR}/analysis_logs/ 2>/dev/null | grep -c FAILED)
echo "  SUCCEED: $SUCCEED_COUNT, FAILED: $FAILED_COUNT"

# ============================================================
# Stage 2: Error Analysis + Success Analysis (parallel)
# ============================================================
echo ""
echo "=== $(date) === Stage 2: Error + Success Analysis ==="

mkdir -p "${STAGE2_ERROR_DIR}" "${STAGE2_SUCCESS_DIR}"

python3 analysis/run_error_analysis_llm.py \
  --logs_dir "${STAGE1_DIR}/analysis_logs" \
  --output_dir "${STAGE2_ERROR_DIR}" \
  --model "qwen/qwen3.5-122b-a10b" \
  --base_url http://127.0.0.1:8100/v1 \
  --api_key "nd-placeholder" \
  --max_workers 4 \
  >> "${STAGE2_ERROR_DIR}/run.log" 2>&1 &
PID_ERR=$!

python3 analysis/run_success_analysis_llm.py \
  --logs_dir "${STAGE1_DIR}/analysis_logs" \
  --output_dir "${STAGE2_SUCCESS_DIR}" \
  --model "qwen/qwen3.5-122b-a10b" \
  --base_url http://127.0.0.1:8100/v1 \
  --api_key "nd-placeholder" \
  --max_workers 4 \
  >> "${STAGE2_SUCCESS_DIR}/run.log" 2>&1 &
PID_SUC=$!

echo "  Error Analysis PID=$PID_ERR, Success Analysis PID=$PID_SUC"
wait $PID_ERR; echo "  Error Analysis done (exit=$?)"
wait $PID_SUC; echo "  Success Analysis done (exit=$?)"

# ============================================================
# Stage 3: Skill Evolution (sequential: Error, Success, Combined)
# ============================================================
echo ""
echo "=== $(date) === Stage 3: Skill Evolution ==="

mkdir -p "${STAGE3_ERROR_DIR}" "${STAGE3_SUCCESS_DIR}" "${STAGE3_COMBINED_DIR}"

echo "  [3a] +Error Evolution..."
python3 -m skill_evolver.run_parallel_skill_evolution \
  --input-json "${STAGE2_ERROR_DIR}" \
  --skill-dir experiments/skills/no_skill/empty_skill \
  --model "qwen/qwen3.5-122b-a10b" \
  --base-url http://127.0.0.1:8100/v1 \
  --api-key "nd-placeholder" \
  --batch-size 1 --merge-batch-size 32 --max-workers 4 \
  --seed 41 --max-skill-lines 500 --temperature 0.6 \
  --output-dir "${STAGE3_ERROR_DIR}" \
  --save-intermediates --verbose \
  >> "${STAGE3_ERROR_DIR}/run.log" 2>&1
echo "  [3a] +Error done (exit=$?)"

echo "  [3b] +Success Evolution..."
python3 -m skill_evolver.run_parallel_skill_evolution \
  --input-json "${STAGE2_SUCCESS_DIR}/parsed_success_records.json" \
  --skill-dir experiments/skills/no_skill/empty_skill \
  --model "qwen/qwen3.5-122b-a10b" \
  --base-url http://127.0.0.1:8100/v1 \
  --api-key "nd-placeholder" \
  --batch-size 1 --merge-batch-size 32 --max-workers 4 \
  --seed 41 --max-skill-lines 500 --temperature 0.6 \
  --output-dir "${STAGE3_SUCCESS_DIR}" \
  --save-intermediates --verbose \
  >> "${STAGE3_SUCCESS_DIR}/run.log" 2>&1
echo "  [3b] +Success done (exit=$?)"

echo "  [3c] +Combined Evolution..."
python3 -m skill_evolver.run_parallel_combined_skill_evolution \
  --error-json "${STAGE2_ERROR_DIR}" \
  --success-json "${STAGE2_SUCCESS_DIR}" \
  --skill-dir experiments/skills/no_skill/empty_skill \
  --model "qwen/qwen3.5-122b-a10b" \
  --base-url http://127.0.0.1:8100/v1 \
  --api-key "nd-placeholder" \
  --batch-size 1 --merge-batch-size 32 --max-workers 4 \
  --seed 41 --max-skill-lines 500 --temperature 0.6 \
  --output-dir "${STAGE3_COMBINED_DIR}" \
  --save-intermediates --verbose \
  >> "${STAGE3_COMBINED_DIR}/run.log" 2>&1
echo "  [3c] +Combined done (exit=$?)"

# ============================================================
# Stage 3.5: Prepare evolved skill directories for evaluation
# ============================================================
echo ""
echo "=== $(date) === Stage 3.5: Prepare skill directories ==="

prepare_skill_dir() {
  local src=$1
  local dst=$2
  mkdir -p "${dst}/xlsx"
  if [ -f "${src}/SKILL.md" ]; then
    cp "${src}/SKILL.md" "${dst}/xlsx/"
    [ -d "${src}/references" ] && cp -r "${src}/references" "${dst}/xlsx/"
    [ -f "${src}/recalc.py" ] && cp "${src}/recalc.py" "${dst}/xlsx/"
    [ -f "${src}/LICENSE.txt" ] && cp "${src}/LICENSE.txt" "${dst}/xlsx/"
    echo "  Prepared: ${dst}/xlsx/ ($(wc -l < "${dst}/xlsx/SKILL.md") lines)"
  else
    echo "  WARNING: ${src}/SKILL.md not found!"
  fi
}

prepare_skill_dir "${STAGE3_ERROR_DIR}" "outputs/v2_creation_skills_error"
prepare_skill_dir "${STAGE3_SUCCESS_DIR}" "outputs/v2_creation_skills_success"
prepare_skill_dir "${STAGE3_COMBINED_DIR}" "outputs/v2_creation_skills_combined"

# ============================================================
# Stage 4: Evaluation on test set (200-399)
# ============================================================
echo ""
echo "=== $(date) === Stage 4: Evaluation ==="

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
    >> "${output_base}/run.log" 2>&1

  local exit_code=$?
  echo "  [$label] Finished (exit_code=$exit_code)"
  return $exit_code
}

# Batch 1: Baseline (No Skill) + Error
echo "--- Batch 1: Baseline + Error ---"

run_eval "Creation-Baseline" \
  "experiments/skills/no_skill" \
  "outputs/v2_eval_creation_baseline_122b_seed41" &
PID1=$!

run_eval "Creation-Error" \
  "outputs/v2_creation_skills_error" \
  "outputs/v2_eval_creation_error_skill_122b_seed41" &
PID2=$!

echo "  Batch 1 PIDs: Baseline=$PID1, Error=$PID2"
wait $PID1; echo "=== $(date) === Creation-Baseline DONE ==="
wait $PID2; echo "=== $(date) === Creation-Error DONE ==="

# Batch 2: Success + Combined
echo ""
echo "--- Batch 2: Success + Combined ---"

run_eval "Creation-Success" \
  "outputs/v2_creation_skills_success" \
  "outputs/v2_eval_creation_success_skill_122b_seed41" &
PID3=$!

run_eval "Creation-Combined" \
  "outputs/v2_creation_skills_combined" \
  "outputs/v2_eval_creation_combined_skill_122b_seed41" &
PID4=$!

echo "  Batch 2 PIDs: Success=$PID3, Combined=$PID4"
wait $PID3; echo "=== $(date) === Creation-Success DONE ==="
wait $PID4; echo "=== $(date) === Creation-Combined DONE ==="

# ============================================================
# Stage 5: Official evaluation for all 4 conditions
# ============================================================
echo ""
echo "=== $(date) === Stage 5: Official Evaluation ==="

for condition in baseline error_skill success_skill combined_skill; do
  out_dir="outputs/v2_eval_creation_${condition}_122b_seed41/spreadsheetbench"
  echo "  Evaluating: $condition"
  python3 evaluate_with_official.py \
    --data_path data/spreadsheetbench_verified_400 \
    --output_dir "$out_dir" \
    --start_idx 200 --end_idx 400 \
    >> "outputs/v2_eval_creation_${condition}_122b_seed41/eval_results.log" 2>&1
  echo "  $condition eval exit=$?"
done

# ============================================================
# Done
# ============================================================
echo ""
echo "=== $(date) === ALL CREATION STAGES COMPLETE ==="
if [ -n "$PROXY_PID" ]; then
  kill $PROXY_PID 2>/dev/null
  echo "Proxy stopped."
fi
echo "DONE."
