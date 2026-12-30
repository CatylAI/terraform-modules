# Objectives and error budgets

For services that answer requests and scale to zero, such as Cloud Run. An objective is the share of
requests that must succeed over 30 days. The error budget is the rest: what may fail before the team
stops shipping and repairs.

A job or a queue has no request ratio. Alert on the last success being too old, or on the oldest message
waiting too long.

## 1. Decide what counts

- **Good:** every answer the service meant to give. A 404 for a missing page is good. A 5xx, a timeout
  and a 429 sent because the service was full are bad.
- **Where:** as close to the user as you can measure. Cloud Run's own `request_count` leaves out
  requests that never reached an instance, including those turned away at the maximum number of
  instances. If you measure there, add an uptime check.
- **Not mixed in:** latency gets its own alert. Health checks and test traffic hide real failures when
  they are counted.

## 2. Choose the target

| Target | Full outage it allows in 30 days | Failures allowed in 100,000 requests |
|---|---|---|
| 99% | 7 h 12 min | 1,000 |
| 99.5% | 3 h 36 min | 500 |
| 99.9% | 43 min | 100 |
| 99.95% | 22 min | 50 |

Start from what the last month achieved and what users notice. A service cannot promise more than what
it depends on. If the budget comes to fewer than about ten failures a month, the target is too high for
the traffic: lower it.

## 3. Alert on the burn rate

Burn rate 1 spends exactly the whole budget in 30 days. An alert fires when the failed share is above
`burn rate x (100 - target)` in both windows. The long window shows that it matters, and the short one
clears the alert soon after the fault ends. The values are fixed in `modules/_internal/observability`, so every
service alerts the same way.

| Traffic | Tier | Burn rate | Long window | Short window | Budget spent | Action |
|---|---|---|---|---|---|---|
| Normal | page-fast | 14.4 | 1 hour | 5 minutes | 2% | page |
| Normal | page-slow | 6 | 6 hours | 30 minutes | 5% | page |
| Normal | ticket | 1 | 3 days | 6 hours | 10% | fix this week |
| Low | page | 3 | 3 days | 6 hours | 30% | page, from 5 failures |
| Low | ticket | 1 | 7 days | 1 day | 23% | fix this week, from 2 failures |

At 99.9%, page-fast fires above 1.44% failed. A backend that cannot look back 3 days uses 1.5 over 2
days for the ticket.

**Low traffic** means below a few hundred requests an hour. There, one failure in a quiet hour looks
like an outage, so the windows are longer and a tier needs a number of failures. Never require a number
of requests instead: that hides a small service that fails every time. The price is slower notice, so
pair it with an uptime check, which pages within minutes.

**With Cloud Monitoring alone** (`gcp/monitoring`), looking back more than 25 hours is a preview feature.
It needs `for_seconds = 0` and `evaluation_interval_seconds = 300`, and cannot read
`custom.googleapis.com` or log-based metrics
([limits](https://docs.cloud.google.com/monitoring/promql/promql-in-alerting)).

**Silence is not health.** A query on a metric that does not exist never fires, and a scheduled check
with nothing left to run it reports nothing. Run each query against live data before trusting it, and
alert when an expected signal is missing.

## 4. Agree on the policy

Fill this in before the first alert, and link it from the alert (`slo.policy_url` in the Datadog and
Grafana modules).

```markdown
# Error budget policy: <service>

Owner: <name>            Agreed by: <product owner>            Review on: <date, within 3 months>

Objective: <99.5>% of <requests to the public API> succeed over 30 days.
Counted as failed: <5xx, timeouts, 429 when full>. Measured at: <load balancer / Cloud Run / app>.
Traffic: <normal / low>. Budget: about <n> failed requests a month.

| Budget left | What we do |
|---|---|
| More than 50% | Ship as usual. |
| 10% to 50% | The next fix for the largest cause goes ahead of features. |
| Less than 10% | Only fixes and security changes ship, until it is above <25>%. |
| One incident spent more than 20% | Write a review, with an owner and date for each action. |

A fault in <dependency> counts, because users feel it.
Exceptions: <name> may allow a release, in writing, with the reason.
```

At each review, change the target if the budget was never touched, or was empty while nobody complained.
