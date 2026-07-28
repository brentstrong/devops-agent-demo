# Orders API Runbook

**Service:** DevOpsDemo-orders-api (Lambda, us-east-1)
**Owner:** Application Development team
**Escalation:** Service Desk → Application Development (code defects) or Network (connectivity)

## Architecture

Customer orders are processed by the `DevOpsDemo-orders-api` Lambda function
(inventory reservation + payment authorization, ~1.2s per order). Steady
traffic arrives via `DevOpsDemo-orders-traffic-gen` (EventBridge, every minute).
The function runs with **reserved concurrency of 5** to protect the downstream
payment processor.

Deployments are automated: a push to `main` that changes
`cloudformation/orders-app-stack.yaml` triggers the **Deploy Orders Application**
GitHub Actions workflow, which updates the CloudFormation stack
`devops-agent-orders-app`.

## Alarms

### DevOpsDemo-OrdersAPI-Throttles
Orders are being rejected because concurrent executions exceed the reserved
concurrency limit (5). Customer impact: checkout timeouts and failed orders.

**Note:** this alarm does NOT auto-create ServiceNow tickets — user reports
arrive via the service desk instead. Search ServiceNow for an existing
incident before opening a new one.

**Triage:**
1. Check invocation volume: is this a legitimate traffic surge (sale event,
   marketing campaign) or a runaway client?
2. Check `ConcurrentExecutions` and `Throttles` metrics for the function.
3. Short-term mitigation: raise reserved concurrency (Application Development
   approves; consider downstream payment-processor capacity first).
4. If traffic is anomalous/abusive, engage the Network team to identify the source.

**Routing:** Application Development (capacity change). Before considering a
rollback, check whether the error rate changed with a recent deployment — if
errors are flat and only Throttles is breaching, treat it as a capacity issue,
not a code defect.

### DevOpsDemo-OrdersAPI-HighErrorRate
Order processing is failing with exceptions. Customer impact: orders error out
at checkout.

**Triage:**
1. Check CloudWatch Logs (`/aws/lambda/DevOpsDemo-orders-api`) for tracebacks.
2. Correlate the error start time with recent deployments — check the
   GitHub repo `brentstrong/devops-agent-demo` for commits that changed
   `cloudformation/orders-app-stack.yaml` shortly before errors began.
3. If a recent code change caused the errors, identify the change and engage
   the owning team to revert it; the deploy workflow redeploys `main`
   automatically on push.

**Routing:** Application Development (code defect).

## Slow order processing (no alarm)

Orders succeed but take many seconds instead of ~1.2s. No alarm fires: there
are no errors, and steady traffic at higher latency rarely breaches the
concurrency limit. Reports arrive from users ("checkout confirmation is slow")
via the service desk.

**Triage:**
1. Check the `Duration` metric for the function — look for a step change
   (e.g. average jumping from ~1200ms to several thousand ms) and note the
   exact minute it began.
2. Check CloudTrail for recent `UpdateFunctionConfiguration` or
   `UpdateFunctionCode` events on `DevOpsDemo-orders-api` — a direct config
   change bypasses the deploy pipeline, so GitHub will show no corresponding
   commit.
3. Compare the change timestamp (and the calling principal) from CloudTrail to
   the minute slowness began. A match attributes the slowdown to that change.

**Routing:** Application Development.

**Note:** the `PROCESSING_TIME_SECONDS` environment variable controls the
per-order processing time (inventory reservation + payment authorization).
The baseline value is `1.2`.
