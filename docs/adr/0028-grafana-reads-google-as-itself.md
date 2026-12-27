# ADR-0028: Grafana reads Google Cloud with its own identity, and monitoring is itself monitored

Status: Accepted
Decided by: Shawn LoPresto, 2026-12-27 (direction: Grafana dashboards and alerting, configured in Google
Cloud); the mechanism was chosen in the implementing change

## Context

Google already collects metrics for Cloud Run, load balancers, Cloud SQL, Pub/Sub and its own services,
free to store. Grafana can query them in PromQL through its Cloud Monitoring data source. That data
source evaluates alerts in the background, where no user is signed in, so it accepts two credentials
only: a service account key, or the identity of the machine it runs on. MS-6 and the usual organization
policy rule out the key.

Tested against Grafana 13.4 with a stand-in for Google's API, the data source reports a refused request
as an error, but a dropped connection or a failed token as an empty result. To a rule, that is
indistinguishable from "nothing is wrong".

## Decision

- `grafana/platform` configures the data source with the machine's identity (`gce`) and offers no input
  for a key. Grafana therefore runs on Google Cloud, as a service account with
  `roles/monitoring.viewer` on the project whose metrics scope covers the rest.
- Rules read four minutes behind now, because Google publishes some metrics that late.
- A heartbeat's query supplies its own firing value when the answer holds no series. No answer at all
  leaves the rule in its last state, so a fault at Google does not page for every service.
- A canary, always present, pages for that instead, once, when a metric that always has data cannot be
  read for 10 minutes.
- A watchdog, on request, is an alert that always fires. An outside service raises the alarm when it
  stops arriving.
- A rule whose query fails is posted, never paged.
- The module owns the whole notification policy or none of it, because Grafana has only one. Contact
  points that need a secret are made in Grafana and referred to by name.
- Notification resources use the provider's `grafana_apps_*` generation. The older ones are to be
  removed in Grafana 14.
- Hosting is not part of the module. The root that runs Grafana needs at least one instance with its CPU
  always on, since rules are evaluated between requests, and a database that outlives the instance.

## Consequences

- Grafana Cloud cannot use this module to alert on Google's metrics without a key. If that is chosen
  later, it needs an ADR of its own.
- Running Grafana costs an always-on instance and a small database, whatever the traffic. A root that
  wants no fixed cost uses `gcp/monitoring`.
- An alert comes about four minutes after the fact, as it does in Cloud Monitoring itself.

## Alternatives

- **Copy Google's metrics into a Prometheus of our own.** Rejected: it stores again what Google stores
  for free, and adds a server that has to be watched.
- **Alert in Cloud Monitoring and only draw in Grafana.** Rejected as the default: thresholds would live
  in two places. It remains possible, with `gcp/monitoring` for alerts.
