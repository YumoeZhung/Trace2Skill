#!/usr/bin/env python3
"""
Prepare log files for the analysis pipeline.

Reads evaluation results to classify instances as SUCCEED/FAILED,
converts JSONL logs to markdown format, and renames with the
appropriate suffix expected by run_error_analysis_llm.py and
run_success_analysis_llm.py.

Expected output filename: <agent_name>_<instance_id>_<SUCCEED|FAILED>.md
"""

import argparse
import json
import os
import re
import sys
from pathlib import Path


def jsonl_to_markdown(jsonl_path: str) -> str:
    """Convert a JSONL log file to markdown format."""
    lines = Path(jsonl_path).read_text(encoding="utf-8", errors="replace").strip().split("\n")
    parts = []
    msg_idx = 0
    for line in lines:
        try:
            record = json.loads(line)
        except json.JSONDecodeError:
            continue

        rtype = record.get("type")
        if rtype == "session_start":
            agent_name = record.get("agent_name", "agent")
            ts = record.get("timestamp", "")
            parts.append(f"# Chat History: {agent_name}\n\n**Timestamp**: {ts}\n\n---\n\n")
        elif rtype == "message":
            msg_idx += 1
            role = record.get("role", "unknown").upper()
            content = record.get("content", "")
            parts.append(f"## [{msg_idx}] {role}\n\n{content}\n\n---\n\n")
        elif rtype == "result":
            success = record.get("success", False)
            turns = record.get("total_turns", 0)
            error = record.get("error")
            parts.append(f"## RESULT\n\n- Success: {success}\n- Total Turns: {turns}\n")
            if error:
                parts.append(f"- Error: {error}\n")

    return "".join(parts)


def main():
    parser = argparse.ArgumentParser(description="Prepare logs for analysis pipeline")
    parser.add_argument("--logs_dir", required=True, help="Directory with JSONL or MD agent logs")
    parser.add_argument("--eval_results", required=True, help="Path to eval_official_results.json")
    parser.add_argument("--output_dir", required=True, help="Directory to write renamed/converted logs")
    args = parser.parse_args()

    with open(args.eval_results, "r") as f:
        eval_data = json.load(f)

    outcome_map = {}
    for r in eval_data["results"]:
        outcome_map[r["id"]] = "SUCCEED" if r["success"] else "FAILED"

    os.makedirs(args.output_dir, exist_ok=True)

    id_pattern = re.compile(r"^(.+?)_([^_]+)\.(jsonl|md)$")

    converted = 0
    skipped = 0
    for fname in sorted(os.listdir(args.logs_dir)):
        fpath = os.path.join(args.logs_dir, fname)
        if not os.path.isfile(fpath):
            continue

        m = id_pattern.match(fname)
        if not m:
            skipped += 1
            continue

        prefix = m.group(1)
        instance_id = m.group(2)
        ext = m.group(3)

        outcome = outcome_map.get(instance_id)
        if outcome is None:
            skipped += 1
            continue

        if ext == "jsonl":
            md_content = jsonl_to_markdown(fpath)
        else:
            md_content = Path(fpath).read_text(encoding="utf-8", errors="replace")

        out_name = f"{prefix}_{instance_id}_{outcome}.md"
        out_path = os.path.join(args.output_dir, out_name)
        Path(out_path).write_text(md_content, encoding="utf-8")
        converted += 1

    print(f"Converted: {converted}, Skipped: {skipped}")
    succeed_count = sum(1 for v in outcome_map.values() if v == "SUCCEED")
    failed_count = sum(1 for v in outcome_map.values() if v == "FAILED")
    print(f"Evaluation: {succeed_count} SUCCEED, {failed_count} FAILED (total {len(outcome_map)})")


if __name__ == "__main__":
    main()
