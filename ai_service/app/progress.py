"""Redis pub/sub progress events for async ask runs."""

import json
import os

import redis

CHANNEL_PREFIX = "ai_ask_run:"


def publish(run_id: int, event: dict) -> None:
    r = redis.from_url(os.environ.get("REDIS_URL", "redis://localhost:6379/0"))
    payload = {**event, "run_id": run_id}
    r.publish(f"{CHANNEL_PREFIX}{run_id}", json.dumps(payload))