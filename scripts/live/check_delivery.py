#!/usr/bin/env python3
"""Checks who was told, right after run.sh, once the schedule has run each fast rule (about a minute)."""

import json
import sys
import time
import urllib.request

PREFIX = "acme-uat-live-"
started = time.time()
deadline = started + 150


def problems():
    with urllib.request.urlopen("http://127.0.0.1:18080/hooks") as r:
        got = {
            who: {(service.removeprefix(PREFIX), alert) for service, alert in seen}
            for who, seen in json.load(r).items()
        }
    chat, pager, deadman = (got.get(who, set()) for who in ("chat", "pager", "deadman"))
    paged = {("broken-google", "slo-page-fast")}
    posted = (
        paged
        | {
            (s, a)
            for s in ("broken-google", "broken-lb")
            for a in ("queue-outbox-dead", "job-import-failed")
        }
        | {("platform", "sink-bad")}
    )
    if paged - pager:
        yield f"not paged: {sorted(paged - pager)}"
    if posted - chat:
        yield f"not posted: {sorted(posted - chat)}"
    if not deadman:
        yield "the dead man's switch got nothing"
    minor = {
        "error-ratio",
        "latency-p95",
        "memory",
        "queue-outbox-age",
        "sink-bad",
        "slo-ticket",
    }
    if wrong := sorted(
        (s, a)
        for s, a in pager
        if a in minor
        or s in ("broken-lb", "broken-otel", "denied-google", "offline-google")
    ):
        yield f"FATAL paged wrongly: {wrong}"
    if wrong := sorted(
        (s, a) for s, a in chat if s == "broken-otel" or a == "latency-p95"
    ):
        yield f"FATAL posted wrongly: {wrong}"


while True:
    found = list(problems())
    if not found or any("FATAL" in f for f in found) or time.time() > deadline:
        break
    time.sleep(5)
print("\n".join(found) or "delivery: right people, nobody else")
sys.exit(bool(found))
