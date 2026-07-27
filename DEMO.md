# Demo Guide: Quick Desktop + DevOps Agent + ServiceNow

**Story:** A non-technical support analyst uses Amazon Quick Desktop as their
single interface. Behind it: the AWS DevOps Agent (investigation) and a
ServiceNow MCP server (ticketing). The analyst never opens the AWS console.

**The app:** "Orders API" — a Lambda that processes customer orders
(inventory + payment, ~1.2s each) with reserved concurrency 5, fed by a
traffic generator every minute. Alarms auto-create ServiceNow incidents via
EventBridge. Incidents arrive **unassigned** (the automation references an
"Operations" group that doesn't exist on the instance — a realistic routing
gap the analyst gets to fix on stage).

---

## T-30 preflight (do this 30 minutes before you present)

```bash
# 1. Fresh AWS credentials (Isengard/Midway can expire mid-demo)
#    Re-mint now; verify:
aws sts get-caller-identity

# 2. Baseline is green
aws cloudwatch describe-alarms \
  --alarm-names DevOpsDemo-OrdersAPI-Throttles DevOpsDemo-OrdersAPI-HighErrorRate \
  --query 'MetricAlarms[].{a:AlarmName,s:StateValue}' --output table --region us-east-1

# 3. Wake the ServiceNow PDI (dev PDIs hibernate!) - log into
#    https://dev185337.service-now.com in a browser and confirm it loads.

# 4. Warm the Quick connections: in Quick, ask "list open incidents" (ServiceNow
#    MCP) and any trivial DevOps Agent question. First uvx launch is slow;
#    this absorbs it now instead of on stage.

# 5. Reset state: close any open "AWS CloudWatch Alarm: DevOpsDemo*" incidents
#    from previous runs (in Quick: "resolve all open CloudWatch alarm incidents").
#    On stage, ALWAYS work with the NEWEST incident.
```

**Recommended run-of-show: pre-stage the incidents.** Fire each scenario
during the preflight window so the incident already exists when you present;
the on-stage story starts at "a customer reported a problem — let's look."
Live-firing works too (timings below) but adds dead-air risk.

---

## Workflow 1 — "Checkout is failing" → triage advice → route to the right team

**Prep:**
```bash
./scenarios/scenario-1-load-surge.sh          # sustained 12-min surge (default)
# ./scenarios/scenario-1-load-surge.sh 20     # longer window if presenting slowly
# ./scenarios/stop-surge.sh                   # stop early
```
Sustained bursts (200 orders / 45s) throttle the API continuously, so the
alarm **stays red while you talk**. First alarm in 2–4 min; incident <1 min later.

**On stage, in Quick:**
1. *"Customers are saying checkout is timing out. Are there any open incidents
   about this?"* → Quick lists the throttling incident (note it's unassigned —
   nobody is working it).
2. *"Can you investigate what's going on with the orders API?"* → DevOps Agent
   investigates. Let the **evidence chain** land: throttle count spiked at
   HH:MM, concurrency is capped at 5, error rate is flat, no deploy happened —
   so it's a traffic surge, not a code defect. The runbook routes capacity
   changes to Application Development.
3. *"Add a work note summarizing that, raise the priority, and assign it to
   Application Development."* → ServiceNow MCP updates the ticket.
   - If the agent stalls on a compound ask, split it: work note first, then
     *"now assign it to Application Development and set priority 2."*

**Wow beat:** the analyst triaged and correctly routed an infrastructure
incident without knowing what "reserved concurrency" means. **Say the payoff:**
"That's a fifteen-minute Sev2 turned into three questions — and nobody
paged an engineer to do the routing."

**Recovery:** run `./scenarios/stop-surge.sh` (or let the window end); alarm
clears ~5 min after the last burst. Close the ticket from Quick as the
closing beat: *"Resolve the incident — traffic surge has passed, capacity
increase requested."*

## Workflow 2 — "Orders are erroring" → agent finds the guilty commit

**Prep (~6 min before you need it):**
```bash
./scenarios/scenario-2-bad-deploy.sh
```
Pushes a realistic commit — *"Add fraud screening to order processing"* — that
reads a field checkout traffic doesn't send. The script **watches the GitHub
Actions deploy and fails loudly** if the pipeline doesn't go green. Then:
errors on the next traffic cycle → alarm → incident.

**On stage, in Quick:**
1. *"We're getting reports that every order is failing. What's happening?"*
   → lists the error-rate incident.
2. *"Investigate the orders API errors — what changed?"* → DevOps Agent digs
   into CloudWatch logs and GitHub. Narrate the **evidence chain**, don't
   assert the conclusion: errors are `KeyError: 'shipping_address'` starting
   at HH:MM; the *Deploy Orders Application* workflow finished at HH:MM-1;
   that deploy shipped commit *"Add fraud screening to order processing"*,
   which added the line reading `shipping_address`. Same minute, same line.
3. *"Update the ticket with the root cause and the commit responsible, and
   assign it to Application Development to revert."* → work note + routing.

**Wow beat:** from "orders are failing" to *the exact commit and line* in
three questions. **Say the payoff:** "The person who found the guilty commit
never opened the AWS console or read a line of code."

**The fix (offstage, framed as "App Dev picked up the ticket"):**
```bash
./scenarios/scenario-2-revert.sh   # revert commit, CI redeploys, watches it green
```
Then the closing beat in Quick: *"Check the orders API again"* → healthy →
*"Resolve the incident: bad deploy reverted."* Full loop: detect → diagnose →
route → fix → verify → close, all through the ticket.

---

## Timing cheat sheet

| Step | Latency |
|---|---|
| Surge start → Throttles ALARM | 2–4 min |
| Alarm ALARM → ServiceNow incident | < 1 min |
| Surge stop → alarm OK | ~5 min after last burst |
| Bad-deploy push → CI deploy green | ~2 min |
| Deploy → first errors → alarm | 1–2 min |
| Revert push → alarm OK | ~5 min |

## Failure contingencies

- **Scenario script exits non-zero** → the pipeline/stack has a problem; do
  NOT improvise on stage. Both scripts tell you exactly what failed.
- **Incident doesn't appear** → check the PDI is awake (step 3 of preflight);
  the EventBridge→Lambda automation fails silently against a hibernating PDI.
- **Agent gives a shallow answer** → ask a follow-up ("what do the logs show
  around the time the errors started?"). The evidence is all there.
- **Two incidents on screen** (throttle + error) → always name the incident
  number you want updated.

## After every demo session

Run the post-demo check — it catches the "bad commit left deployed" trap:
```bash
./scenarios/end-of-demo-check.sh
```
If you ran scenario 2 during the session, the revert is part of the demo's
closing beat — but if the session got cut short, this check reminds you.

## Reset / teardown

- Between runs: close demo incidents (from Quick), confirm both alarms OK,
  `git log` should end on a revert commit (healthy code deployed).
- Full teardown: **Cleanup** workflows in GitHub Actions (ec2-test stack), and
  `aws cloudformation delete-stack --stack-name devops-agent-orders-app`.
- Idle cost is ~$0 (Lambda free tier); the traffic generator runs 24/7 —
  disable the `DevOpsDemo-orders-traffic-schedule` EventBridge rule if you
  want it quiet between demo days:
  `aws events disable-rule --name DevOpsDemo-orders-traffic-schedule --region us-east-1`
