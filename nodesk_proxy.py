#!/usr/bin/env python3
"""
Local proxy that translates OpenAI-compatible /v1/chat/completions requests
into NoDesk AI Gateway passthrough calls, with retry and rate-limit handling.

Usage:
    python nodesk_proxy.py                    # default port 8100
    python nodesk_proxy.py --port 8200

Then point any OpenAI-compatible client at http://localhost:8100/v1
"""

import argparse
import json
import os
import sys
import time
import threading
from http.server import HTTPServer, BaseHTTPRequestHandler

import requests as req_lib

GATEWAY_URL = os.getenv(
    "NODESK_GATEWAY_URL",
    "https://llm-gateway-api.nodesk.tech/default/passthrough",
)
GATEWAY_API_KEY = os.getenv(
    "NODESK_API_KEY",
    "nd-9f27abd1325015b7932ea4c8b54c4fdc889f0496c1f5f2b3bf24e80fd7f19895",
)
CHANNEL = os.getenv("NODESK_CHANNEL", "OneRouter")
CHANNEL_URL = os.getenv(
    "NODESK_CHANNEL_URL",
    "https://llm.onerouter.pro/v1/chat/completions",
)

MAX_RETRIES = 5
RETRY_DELAYS = [3, 8, 15, 30, 60]

_rate_lock = threading.Lock()
_last_request_time = 0.0
MIN_INTERVAL = 0.5


class ProxyHandler(BaseHTTPRequestHandler):
    def do_POST(self):
        content_length = int(self.headers.get("Content-Length", 0))
        body = self.rfile.read(content_length)

        try:
            payload = json.loads(body)
        except json.JSONDecodeError:
            self.send_error(400, "Invalid JSON")
            return

        proxy_timeout = payload.pop("timeout", 1800)
        payload["channel"] = CHANNEL
        payload["channel_url"] = CHANNEL_URL

        headers = {
            "Authorization": f"Bearer {GATEWAY_API_KEY}",
            "Content-Type": "application/json",
        }

        for attempt in range(MAX_RETRIES):
            global _last_request_time
            with _rate_lock:
                now = time.time()
                wait = MIN_INTERVAL - (now - _last_request_time)
                if wait > 0:
                    time.sleep(wait)
                _last_request_time = time.time()

            try:
                resp = req_lib.post(
                    GATEWAY_URL,
                    json=payload,
                    headers=headers,
                    timeout=proxy_timeout,
                )

                if resp.status_code in (403, 429, 500, 502, 503):
                    delay = RETRY_DELAYS[min(attempt, len(RETRY_DELAYS) - 1)]
                    self.log_message(
                        "Retry %d/%d (HTTP %d): waiting %ds",
                        attempt + 1, MAX_RETRIES, resp.status_code, delay,
                    )
                    time.sleep(delay)
                    continue

                self.send_response(resp.status_code)
                self.send_header("Content-Type", "application/json")
                self.end_headers()
                self.wfile.write(resp.content)
                return

            except req_lib.exceptions.Timeout:
                delay = RETRY_DELAYS[min(attempt, len(RETRY_DELAYS) - 1)]
                self.log_message(
                    "Retry %d/%d (timeout): waiting %ds",
                    attempt + 1, MAX_RETRIES, delay,
                )
                time.sleep(delay)
                continue
            except Exception as exc:
                delay = RETRY_DELAYS[min(attempt, len(RETRY_DELAYS) - 1)]
                self.log_message(
                    "Retry %d/%d (%s): waiting %ds",
                    attempt + 1, MAX_RETRIES, str(exc)[:80], delay,
                )
                time.sleep(delay)
                continue

        error = json.dumps({"error": {"message": "All retries exhausted", "type": "proxy_error"}})
        self.send_response(502)
        self.send_header("Content-Type", "application/json")
        self.end_headers()
        self.wfile.write(error.encode("utf-8"))

    def do_GET(self):
        if self.path in ("/v1/models", "/models"):
            body = json.dumps({"data": [{"id": "qwen/qwen3.5-122b-a10b", "object": "model"}]})
            self.send_response(200)
            self.send_header("Content-Type", "application/json")
            self.end_headers()
            self.wfile.write(body.encode("utf-8"))
        else:
            self.send_response(200)
            self.send_header("Content-Type", "text/plain")
            self.end_headers()
            self.wfile.write(b"NoDesk Gateway Proxy OK")

    def log_message(self, format, *args):
        sys.stderr.write(f"[proxy] {format % args}\n")
        sys.stderr.flush()


class ThreadedHTTPServer(HTTPServer):
    allow_reuse_address = True

    def process_request(self, request, client_address):
        t = threading.Thread(target=self.process_request_thread, args=(request, client_address))
        t.daemon = True
        t.start()

    def process_request_thread(self, request, client_address):
        try:
            self.finish_request(request, client_address)
        except Exception:
            self.handle_error(request, client_address)
        finally:
            self.shutdown_request(request)


def main():
    parser = argparse.ArgumentParser(description="NoDesk Gateway local proxy")
    parser.add_argument("--port", type=int, default=8100)
    args = parser.parse_args()

    server = ThreadedHTTPServer(("127.0.0.1", args.port), ProxyHandler)
    print(f"NoDesk proxy listening on http://127.0.0.1:{args.port}/v1")
    print(f"  Gateway: {GATEWAY_URL}")
    print(f"  Channel: {CHANNEL} -> {CHANNEL_URL}")
    print(f"  Retries: {MAX_RETRIES}, delays: {RETRY_DELAYS}")
    server.serve_forever()


if __name__ == "__main__":
    main()
