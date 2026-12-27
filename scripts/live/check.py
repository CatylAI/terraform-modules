#!/usr/bin/env python3
"""Compares the alerts Grafana raises with the ones the seeded data must raise. Exit 1 on a difference.

Every rule is run through Grafana's own evaluator now, instead of waiting for its schedule.
"""

import concurrent.futures
import datetime
import json
import sys
import urllib.request

BASE = "http://127.0.0.1:13000"
PREFIX = "acme-uat-live-"
HEARTBEATS = {
    "no-traffic",
    "instances",
    "uptime-site",
    "database-main-down",
    "job-import-missing",
}
FAULTS = {
    "error-ratio",
    "latency-p95",
    "memory",
    "database-main-disk",
    "queue-outbox-age",
    "queue-outbox-dead",
    "job-import-failed",
    "job-import-missing",
    "instances",
    "uptime-site",
    "database-main-down",
}
STANDARD = {"slo-page-fast", "slo-page-slow", "slo-ticket"}
LOW_TRAFFIC = {"slo-page", "slo-ticket"}
EXPECTED = {
    "healthy-google": set(),
    "healthy-otel": set(),
    "healthy-lb": set(),
    "broken-google": FAULTS | STANDARD,
    "broken-otel": FAULTS | STANDARD,
    "broken-lb": FAULTS | LOW_TRAFFIC,
    "silent-google": HEARTBEATS,
    # Every request fails, but only one comes in 15 minutes: the SLO has to notice.
    "tiny-google": HEARTBEATS - {"no-traffic"} | LOW_TRAFFIC,
    "tiny-otel": HEARTBEATS - {"no-traffic"} | LOW_TRAFFIC,
    # One failure is not an incident, though increase() counts it as more than one.
    "blip-google": HEARTBEATS - {"no-traffic"},
    "blip-otel": HEARTBEATS - {"no-traffic"},
    # Grafana reports a refusal as an error on every rule, but a dropped connection as no data. So when
    # Google is out of reach only the canary may notice, or every service would page for it.
    "platform": {"sink-bad", "nat-bad", "collector-failing", "collector-queue"},
    "denied-google": "error",
    "offline-google": set(),
    "blind": {"canary"},
}


def call(path, body=None):
    request = urllib.request.Request(
        BASE + path,
        json.dumps(body).encode() if body else None,
        {"Content-Type": "application/json"},
    )
    with urllib.request.urlopen(request) as r:
        return json.load(r)


def evaluate(rule):
    """Returns firing, quiet or error, the way the scheduler would."""
    now = datetime.datetime.now(datetime.timezone.utc).isoformat()
    results = call(
        "/api/v1/eval",
        {"condition": rule["condition"], "data": rule["data"], "now": now},
    )["results"]
    result = results[rule["condition"]]
    if result.get("error"):
        return "error", next(r["error"] for r in results.values() if r.get("error"))[
            :160
        ]
    values = [
        v for f in result["frames"] for column in f["data"]["values"] for v in column
    ]
    if not values:
        return ("firing" if rule["noDataState"] == "Alerting" else "quiet"), "no data"
    return ("firing" if any(values) else "quiet"), str(
        results["B"]["frames"][0]["data"]["values"]
    )


rules = [r for r in call("/api/v1/provisioning/alert-rules") if "alert" in r["labels"]]
with concurrent.futures.ThreadPoolExecutor(8) as pool:
    outcomes = list(pool.map(evaluate, rules))

seen = {}
for rule, (state, why) in zip(rules, outcomes):
    seen.setdefault(rule["labels"]["service"].removeprefix(PREFIX), {})[
        rule["labels"]["alert"]
    ] = (state, why)

wrong = 0
for case, alerts in sorted(seen.items()):
    want = EXPECTED.get(case)
    if want is None:
        print(f"FAIL {case}: no expectation written down")
        wrong += 1
        continue
    for alert, (state, why) in sorted(alerts.items()):
        should = "error" if want == "error" else "firing" if alert in want else "quiet"
        if state != should:
            wrong += 1
            print(f"FAIL {case} {alert}: {state}, should be {should} {why}")
    if want != "error" and want - set(alerts):
        wrong += 1
        print(f"FAIL {case}: no such alert {sorted(want - set(alerts))}")
for case in set(EXPECTED) - set(seen):
    wrong += 1
    print(f"FAIL {case}: not applied")
if "-v" in sys.argv:
    for case, alerts in sorted(seen.items()):
        for alert, (state, why) in sorted(alerts.items()):
            print(f"{case:16} {alert:22} {state:7} {why}")
print(f"{len(rules)} rules in {len(seen)} services, {wrong} wrong")
sys.exit(bool(wrong))
