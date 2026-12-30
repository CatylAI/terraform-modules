#!/usr/bin/env python3
"""Writes a week of metrics as OpenMetrics, chiefly for two services: "healthy" and "broken".

Both take 120 requests a minute. One request in 20,000 fails on healthy. On broken, 30% fail and all
are slow for the last two hours. Data runs an hour past now, so alerts that read "now" find some.
"""

import sys
import time

STEP = 60
NOW = int(time.time()) // STEP * STEP
START, END = NOW - 8 * 86400, NOW + 3600
OUTAGE = NOW - 2 * 3600
RATE = 120
LE = [100, 250, 500, 1000, 2500, 5000]
out = sys.stdout.write


def series(name, labels, values):
    text = ",".join(f'{k}="{v}"' for k, v in labels.items())
    for t, v in values:
        out(f"{name}{{{text}}} {v:g} {t}\n")


# Every minute for the last nine hours, every ten minutes before that: only long windows look there.
TICKS = [(t, 10) for t in range(START, NOW - 9 * 3600, 10 * STEP)]
TICKS += [(t, 1) for t in range(TICKS[-1][0] + 10 * STEP, END, STEP)]


def counter(per_minute):
    total = 0.0
    for t, minutes in TICKS:
        total += per_minute(t) * minutes
        yield t, round(total, 4)


def gauge(at):
    return ((t, at(t)) for t, _ in TICKS)


def bad(svc, t):
    return svc == "broken" and t >= OUTAGE


def failing(svc):
    return lambda t: RATE * (0.3 if bad(svc, t) else 0.00005)


def passing(svc):
    return lambda t: RATE - failing(svc)(t)


def share_below(svc, le):  # share of requests faster than le milliseconds
    fast = {100: 0.6, 250: 0.9, 500: 0.98, 1000: 0.999}
    slow = {1000: 0.05, 2500: 0.7, 5000: 0.98}
    return (
        lambda t: (slow.get(le, 0) if le < 5001 else 1)
        if bad(svc, t)
        else fast.get(le, 1)
    )


families = {}


def add(name, labels, values):
    # Evaluated now: the values close over the loop variables below.
    families.setdefault(name, []).append((labels, list(values)))


for svc in ("healthy", "broken"):
    run = {
        "monitored_resource": "cloud_run_revision",
        "service_name": svc,
        "project_id": "acme-prod",
    }
    # broken released a new revision when its outage began.
    for rev, live in (
        ("00001", lambda t: not (svc == "broken" and t >= OUTAGE)),
        ("00002", lambda t: svc == "broken" and t >= OUTAGE),
    ):
        if svc == "healthy" and rev == "00002":
            continue
        r = {**run, "revision_name": f"{svc}-{rev}"}

        def gate(f, live=live):
            return lambda t: f(t) if live(t) else 0

        add(
            "run_googleapis_com:request_count",
            {**r, "response_code": "200", "response_code_class": "2xx"},
            counter(gate(passing(svc))),
        )
        add(
            "run_googleapis_com:request_count",
            {**r, "response_code": "503", "response_code_class": "5xx"},
            counter(gate(failing(svc))),
        )
        for le in [*LE, "+Inf"]:
            f = share_below(svc, le if le != "+Inf" else 10**9)
            add(
                "run_googleapis_com:request_latencies_bucket",
                {**r, "le": le},
                counter(gate(lambda t, f=f: RATE * f(t))),
            )

    for route, share in (("/orders", 0.7), ("/orders/{id}", 0.3)):
        o = {"job": svc, "http_route": route, "service_version": "1.0"}
        add(
            "http_server_request_duration_seconds_count",
            {**o, "http_response_status_code": "200"},
            counter(lambda t, s=share, f=passing(svc): f(t) * s),
        )
        add(
            "http_server_request_duration_seconds_count",
            {**o, "http_response_status_code": "500"},
            counter(lambda t, s=share, f=failing(svc): f(t) * s),
        )
        for le in [*LE, "+Inf"]:
            f = share_below(svc, le if le != "+Inf" else 10**9)
            add(
                "http_server_request_duration_seconds_bucket",
                {
                    **o,
                    "http_response_status_code": "200",
                    "le": le if le == "+Inf" else le / 1000,
                },
                counter(lambda t, f=f, s=share: RATE * f(t) * s),
            )
        d = {"job": svc, "server_address": "payments.example.com"}
    add("http_client_request_duration_seconds_count", d, counter(lambda t: 60))
    for le in (0.1, 0.5, 1, "+Inf"):
        add(
            "http_client_request_duration_seconds_bucket",
            {**d, "le": le},
            counter(lambda t, le=le: 60 * {0.1: 0.8, 0.5: 0.97}.get(le, 1)),
        )

    add(
        "run_googleapis_com:container_instance_count",
        {**run, "state": "active"},
        gauge(lambda t: 0 if bad(svc, t) else 2),
    )
    add(
        "run_googleapis_com:container_instance_count",
        {**run, "state": "idle"},
        gauge(lambda t: 0 if bad(svc, t) else 1),
    )
    for le, usual, full in (
        (0.25, 0.5, 0),
        (0.5, 1, 0),
        (0.9, 1, 0),
        (0.95, 1, 0),
        ("+Inf", 1, 1),
    ):
        for kind in ("cpu", "memory"):
            add(
                f"run_googleapis_com:container_{kind}_utilizations_bucket",
                {**run, "le": le},
                counter(lambda t, u=usual, f=full: f if bad(svc, t) else u),
            )
    for le, share in ((500, 0.5), (2000, 0.95), ("+Inf", 1)):
        add(
            "run_googleapis_com:container_startup_latencies_bucket",
            {**run, "le": le},
            counter(lambda t, s=share: s),
        )
    for sev, base in (("INFO", 100), ("ERROR", 0.01)):
        add(
            "logging_googleapis_com:log_entry_count",
            {**run, "severity": sev},
            counter(lambda t, b=base, s=sev: 36 if bad(svc, t) and s == "ERROR" else b),
        )
    add(
        "logging_googleapis_com:user_payment_refused",
        {"monitored_resource": "cloud_run_revision", "service_name": svc},
        counter(lambda t: 2),
    )

    lb = {
        "monitored_resource": "https_lb_rule",
        "url_map_name": svc,
        "project_id": "acme-prod",
        "matched_url_path_rule": "/*",
    }
    for name in ("https_request_count", "https_backend_request_count"):
        add(
            f"loadbalancing_googleapis_com:{name}",
            {**lb, "response_code": "200", "response_code_class": "200"},
            counter(passing(svc)),
        )
        add(
            f"loadbalancing_googleapis_com:{name}",
            {**lb, "response_code": "502", "response_code_class": "500"},
            counter(failing(svc)),
        )
    for name in ("https_total_latencies", "https_backend_latencies"):
        for le in [*LE, "+Inf"]:
            f = share_below(svc, le if le != "+Inf" else 10**9)
            add(
                f"loadbalancing_googleapis_com:{name}_bucket",
                {**lb, "le": le},
                counter(lambda t, f=f: RATE * f(t)),
            )

    for region in ("usa", "europe", "asia"):
        add(
            "monitoring_googleapis_com:uptime_check_check_passed",
            {
                "monitored_resource": "uptime_url",
                "check_id": svc,
                "checker_location": region,
            },
            gauge(lambda t: 0 if bad(svc, t) else 1),
        )
    db = {"database_id": f"acme-prod:{svc}"}
    add(
        "cloudsql_googleapis_com:database_up",
        db,
        gauge(lambda t: 0 if bad(svc, t) else 1),
    )
    add("cloudsql_googleapis_com:database_cpu_utilization", db, gauge(lambda t: 0.2))
    add("cloudsql_googleapis_com:database_memory_utilization", db, gauge(lambda t: 0.4))
    add(
        "cloudsql_googleapis_com:database_disk_utilization",
        db,
        gauge(lambda t: 0.97 if bad(svc, t) else 0.3),
    )
    sub = {"subscription_id": svc, "project_id": "acme-prod"}
    add(
        "pubsub_googleapis_com:subscription_oldest_unacked_message_age",
        sub,
        gauge(lambda t: 5000 if bad(svc, t) else 2),
    )
    add(
        "pubsub_googleapis_com:subscription_dead_letter_message_count",
        sub,
        counter(lambda t: 1 if bad(svc, t) else 0),
    )
    job = {
        "monitored_resource": "cloud_run_job",
        "job_name": svc,
        "project_id": "acme-prod",
    }
    add(
        "run_googleapis_com:job_completed_execution_count",
        {**job, "result": "succeeded"},
        counter(lambda t: 0 if bad(svc, t) else (t % 1800 == 0)),
    )
    add(
        "run_googleapis_com:job_completed_execution_count",
        {**job, "result": "failed"},
        counter(lambda t: (t % 600 == 0) if bad(svc, t) else 0),
    )
    add(
        "agent_tool_calls_total",
        {"job": svc, "tool": "search", "outcome": "ok"},
        counter(lambda t: 10),
    )
    add(
        "agent_tool_calls_total",
        {"job": svc, "tool": "search", "outcome": "error"},
        counter(lambda t: 5 if bad(svc, t) else 0),
    )

for name in ("good", "bad"):
    add(
        "logging_googleapis_com:exports_log_entry_count",
        {"name": name},
        counter(lambda t: 50),
    )
    add(
        "logging_googleapis_com:exports_error_count",
        {"name": name},
        counter(lambda t: 3 if name == "bad" else 0),
    )
    nat = {"gateway_name": name}
    add(
        "router_googleapis_com:nat_dropped_sent_packets_count",
        {**nat, "reason": "OUT_OF_RESOURCES"},
        counter(lambda t: 3 if name == "bad" else 0),
    )
    add("router_googleapis_com:nat_open_connections", nat, gauge(lambda t: 40))
    add("router_googleapis_com:nat_sent_bytes_count", nat, counter(lambda t: 1e6))
add(
    "logging_googleapis_com:billing_bytes_ingested",
    {"resource_type": "cloud_run_revision"},
    counter(lambda t: 1e5),
)
col = {"job": "collector"}
add("otelcol_process_uptime", col, counter(lambda t: 60))
for signal in (
    "spans",
    "metric_points",
):  # no log records: a signal without a series must count as 0
    add(f"otelcol_receiver_accepted_{signal}", col, counter(lambda t: 100))
    add(f"otelcol_exporter_sent_{signal}", col, counter(lambda t: 100))
add(
    "otelcol_exporter_send_failed_spans",
    col,
    counter(lambda t: 30 if t >= OUTAGE else 0),
)
add("otelcol_exporter_queue_size", col, gauge(lambda t: 950 if t >= OUTAGE else 5))
add("otelcol_exporter_queue_capacity", col, gauge(lambda t: 1000))

# Two small services. tiny takes a request every 15 minutes and fails every one. blip takes two a minute
# and failed once, five minutes ago.
COARSE = NOW - 9 * 3600
few = {
    "tiny": (
        lambda t: 0,
        lambda t: 1 / 15 if t < COARSE else (t % 900 == 0),
    ),
    "blip": (lambda t: 2, lambda t: t == NOW - 300),
}
for svc, (good, wrong) in few.items():
    for code, group, count in (("200", "2xx", good), ("500", "5xx", wrong)):
        run = {
            "monitored_resource": "cloud_run_revision",
            "service_name": svc,
            "project_id": "acme-prod",
            "revision_name": f"{svc}-00001",
        }
        add(
            "run_googleapis_com:request_count",
            {**run, "response_code": code, "response_code_class": group},
            counter(count),
        )
        add(
            "http_server_request_duration_seconds_count",
            {"job": svc, "http_route": "/", "http_response_status_code": code},
            counter(count),
        )

for name, members in families.items():
    out(f"# TYPE {name} unknown\n")
    for labels, values in members:
        series(name, labels, values)
out("# EOF\n")
