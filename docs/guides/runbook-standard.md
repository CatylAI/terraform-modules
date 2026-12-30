# Runbook standard

A runbook is read by someone tired who may not know the service. It gets them from the alert to a safe
state. It explains the design only where a step needs it.

## When an alert needs one

| Alert | Needs |
|---|---|
| Pages someone | A runbook section, before the alert is switched on |
| Posts to a channel | A runbook section, or one full instruction in the alert itself |
| Only shows on a dashboard | Nothing |

If you cannot write the first step, there is nothing for a person to do, so it should not page.

- One runbook per service, in the service's own repository, with a section for each alert, titled
  exactly as the alert is.
- Every notification carries the link, "no data" included. That one is the hardest to understand
  without it.

## Sections, always in this order

1. **Meaning.** What users notice, and what happens if nobody acts.
2. **Confirm.** How to tell a real fault from a false alarm, in under five minutes.
3. **Act.** Steps from safe to disruptive, as below.
4. **Recovered.** What to look at, and for how long, before closing.
5. **Escalate.** Who, how, and after how many minutes without progress.

## Order of the steps

| Level | Examples | Before you start |
|---|---|---|
| 1. Look | Logs, dashboard, last release, the dependency's status page | Nothing |
| 2. Undo or add | Send traffic to the previous revision, raise the instance limit, pause a schedule | Note the current value |
| 3. Interrupt | Turn a feature off, restart, fail over | Tell the channel |
| 4. Risk data | Restore, purge or replay a queue, edit rows | A second person agrees, and a backup is confirmed |

Never put a step before a safer one that could work. Each step has the command, what you should see, and
how to undo it. A step with no undo says so in its first words.

- Commands can be pasted. Placeholders are in capitals and listed at the top. No secret values.
- Say which identity a command needs, and test that the person on call has it.
- A change made by hand is put into Terraform the same day, or the next apply reverts it.
- Someone who did not write the runbook tries levels 1 and 2 in a test environment, and dates it. Repeat
  after every use and every six months.

## Template

````markdown
# Runbook: SERVICE

Owner: <team>. Dashboard: <link>. Last tried: <date> by <name>.
Set first: PROJECT=<...> REGION=<...> SERVICE=<...>

## <alert title>

**Meaning.** <Users cannot ... If ignored, ...>

**Confirm.** <Open the dashboard. Real if ...; false alarm if ...>

**Act.**
1. (look) Read the errors. Expect <...>.
   ```bash
   gcloud logging read "resource.labels.service_name=$SERVICE AND severity>=ERROR" \
     --project "$PROJECT" --freshness 1h --limit 20
   ```
2. (undo) If it began with a release, send traffic to the previous revision.
   ```bash
   gcloud run services update-traffic "$SERVICE" --to-revisions REVISION=100 \
     --project "$PROJECT" --region "$REGION"
   ```
   Expect errors to fall within 5 minutes. Undo: the same command with `--to-latest`. Until then, new
   releases get no traffic.
3. (interrupt) <...> Undo: <...>
4. (risks data, no undo) <...> Agree with <name> first.

**Recovered.** <Error share below ... for 15 minutes.>

**Escalate.** After <15> minutes without progress: <name>, <how>.
````
