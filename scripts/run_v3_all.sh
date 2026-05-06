#!/bin/bash
cd /Users/yumeng/Documents/Projects/trace2skill-official

echo "=== $(date) === V3 Master Pipeline ==="
echo "Running Deepening and Creation experiments sequentially."
echo "Proxy will be managed by this master script."

# Start proxy
if curl -s http://127.0.0.1:8100/v1/models > /dev/null 2>&1; then
  echo "[Proxy] Already running."
  PROXY_PID=""
else
  echo "[Proxy] Starting..."
  python3 nodesk_proxy.py --port 8100 &
  PROXY_PID=$!
  sleep 3
  if ! curl -s http://127.0.0.1:8100/v1/models > /dev/null 2>&1; then
    echo "[Proxy] Failed to start"; exit 1
  fi
  echo "[Proxy] Running (PID=$PROXY_PID)"
fi

# Run Deepening (the paper's primary experiment)
echo ""
echo "=========================================="
echo "=== $(date) === Starting DEEPENING ==="
echo "=========================================="
bash scripts/run_v3_deepening.sh >> outputs/v3_deepening_pipeline.log 2>&1
echo "=== $(date) === DEEPENING finished ==="

# Run Creation
echo ""
echo "=========================================="
echo "=== $(date) === Starting CREATION ==="
echo "=========================================="
bash scripts/run_v3_creation.sh >> outputs/v3_creation_pipeline.log 2>&1
echo "=== $(date) === CREATION finished ==="

# Cleanup
echo ""
echo "=== $(date) === ALL V3 EXPERIMENTS COMPLETE ==="
if [ -n "$PROXY_PID" ]; then
  kill $PROXY_PID 2>/dev/null
  echo "[Proxy] Stopped."
fi
echo "DONE."
