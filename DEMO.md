# Demo Guide: Quick Desktop + DevOps Agent + ServiceNow

**Story:** A non-technical support analyst uses Amazon Quick Desktop as their
single interface. Behind it: the AWS DevOps Agent (investigation) and a
ServiceNow MCP server (ticketing). The analyst never opens the AWS console.

**The app:** "Orders API" — a Lambda that processes customer orders
(inventory + payment, ~1.2s each) with reserved concurrency 5, fed by a
traffic generator every minute.

**Three ways trouble arrives (that's the demo's structure):**

1. **User-reported capacity problem** (Workflow 1) — customers complain that
   checkout times out. The throttling alarm fires, but it is deliberately
   **excluded from auto-ticketing** — so no ticket exists. The agent searches
   ServiceNow, finds nothing, and **creates the incident** from a plain-English
   complaint.
2. **Alarm-driven code defect** (Workflow 2) — a bad deploy causes errors; the
   error-rate alarm auto-creates a ServiceNow incident via EventBridge. It
   arrives **unassigned** (the automation references an "Operations" group
   that doesn't exist on the instance — a realistic routing gap the analyst
   gets to fix on stage). The agent finds the guilty commit.
3. **User-reported silent config change** (Workflow 3) — someone changes a
   Lambda setting by hand. Nothing errors, nothing throttles, **no alarm ever
   fires** — only the users feel it. The agent creates the ticket and names
   **who changed what, and when**, from CloudTrail.

Workflow 2 shows automation filing tickets; workflows 1 and 3 show the agent
filing them — because most real problems arrive as a human complaint, not an
alarm.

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

# 3. Orders are FAST (scenario 3 leaves this at 9 if a restore was missed):
aws lambda get-function-configuration --function-name DevOpsDemo-orders-api \
  --query 'Environment.Variables.PROCESSING_TIME_SECONDS' --output text --region us-east-1
#    Must print 1.2 — if not, run ./scenarios/scenario-3-restore.sh

# 4. Wake the ServiceNow PDI (dev PDIs hibernate!) - log into
#    https://dev185337.service-now.com in a browser and confirm it loads.

# 5. Warm the Quick connections: in Quick, ask "list open incidents" (ServiceNow
#    MCP) and any trivial DevOps Agent question. First uvx launch is slow;
#    this absorbs it now instead of on stage.

# 6. Reset state: close any demo incidents from previous runs — both the
#    auto-created "AWS CloudWatch Alarm: DevOpsDemo*" ones and any
#    agent-created checkout / slow-orders tickets (in Quick: "resolve all
#    open demo incidents"). On stage, ALWAYS work with the NEWEST incident.

# 7. Pre-launch a DevOps Agent investigation for each pre-staged scenario
#    during preflight (in Quick, describe the symptom and ask it to
#    investigate). Investigations take 5-8 minutes, and the agent is
#    turn-based — it can't poll. The v3 prompt matches COMPLETED
#    investigations by alarm/resource/recency, so on-stage asks return the
#    finished report instantly instead of "still running."

# 8. Priority-write check: in Quick, ask the agent to bump a scratch demo
#    incident's urgency/impact and confirm the derived priority via a
#    re-read. Many SN instances (incl. PDI defaults) derive Priority from
#    Impact x Urgency and ignore direct priority writes — confirm which
#    behavior this PDI has so the W1 Beat 3 "bump it up" ask lands.
```

> **Exact on-stage lines live in PROMPTS.md; this doc is run-of-show.** If
> the two ever disagree, PROMPTS.md wins.

**Recommended run-of-show: pre-stage the symptoms.** Fire each scenario
during the preflight window so the problem is live when you present. For
workflow 2 the incident will already exist ("a ticket came in — let's look").
For workflows 1 and 3 there is **deliberately no ticket** — the on-stage story
starts with the analyst reporting the complaint, and the agent minting the
ticket *is* the beat. Live-firing works too (timings below) but adds dead-air
risk.

---

## Workflow 1 — "Checkout is timing out" → no ticket exists → agent creates it → route

**Prep:**
```bash
./scenarios/scenario-1-load-surge.sh          # sustained 12-min surge (default)
# ./scenarios/scenario-1-load-surge.sh 20     # longer window if presenting slowly
# ./scenarios/stop-surge.sh                   # stop early
```
Sustained bursts (200 orders / 45s) throttle the API continuously, so the
alarm **stays red while you talk**. First alarm in 2–4 min — but no incident
appears: the Throttles alarm is excluded from the auto-ticketing rule.

**On stage, in Quick:**
1. *"Customers are calling saying checkout keeps timing out. Can you check if
   anyone is already looking at this?"* → the agent searches ServiceNow and
   finds **nothing**. That's not a failure — say why: this alarm doesn't
   auto-ticket, so the monitoring saw it but nothing filed a record. "This is
   how most real problems arrive: a phone call, not an alarm."
2. *"Yes — open a ticket and investigate what's going on."* → the agent
   **creates the incident** (point at the new INC number on screen) and
   launches the investigation. Let the **evidence chain** land: throttle count
   spiked at HH:MM, concurrency is capped at 5, error rate is flat, no deploy
   happened — so it's a traffic surge, not a code defect. The runbook routes
   capacity changes to Application Development.
3. Two split prompts (one action per prompt — compound asks sometimes drop
   an action; see PROMPTS.md Phrasing Principle #2):
   *"Add a work note to INC00xxxxx summarizing your diagnosis in plain
   language for the team that will pick it up."* then
   *"Now assign INC00xxxxx to the Application Development group, and bump
   it up — this is hitting lots of customers."* → ServiceNow MCP updates
   the ticket.

**Wow beat:** a plain-English complaint became a filed, diagnosed, correctly
routed incident — and the analyst never learned what "reserved concurrency"
means. **Say the payoff:** "No alarm filed that ticket — a customer complaint
did. Three questions later it's an evidence-backed incident sitting in the
right team's queue, and nobody paged an engineer to do the routing."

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

> **Caveat: if you ran scenario 3 first, run `./scenarios/scenario-3-restore.sh`
> BEFORE this.** Scenario 2 redeploys the stack, which would silently reset
> `PROCESSING_TIME_SECONDS` anyway — your slow-orders symptom would vanish
> mid-story if workflow 3 were still pending.

**On stage, in Quick:**
1. *"We're getting reports that every single order is failing. Is there an
   incident for that?"* → lists the error-rate incident. Note it's **unassigned** — the automation
   filed it but nobody owns it. Point at that on screen.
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

## Workflow 3 — "Orders are really slow" → no alarm ever fired → agent names who, what, when

**Prep (3–4 min before you need it):**
```bash
./scenarios/scenario-3-slow-orders.sh   # config change takes effect ~1 min
```
An "operator" runs `update-function-configuration` by hand, setting order
processing time to 9 seconds — exactly the kind of quick CLI tweak that never
goes through a pipeline. Orders keep **succeeding**: no errors, no throttles
(at 4 orders/min × 9s each, concurrency stays well under the cap), so **no
alarm fires and no ticket is auto-created**. Order confirmation just takes
~9s instead of ~1s — only the users feel it. Give it 3–4 minutes of normal
traffic before going on stage so the Duration metric shows the step change.

**On stage, in Quick:**
1. *"People are complaining that placing an order takes forever today — like
   10 seconds. Is anything wrong?"* → the agent searches ServiceNow and finds
   **nothing** — because by every alarm's definition, nothing is broken.
2. The agent offers to create a ticket; say yes → incident created + the
   investigation launches. Let the **evidence chain** land: average Duration
   jumped from ~1,200ms to ~9,000ms at HH:MM — and CloudTrail records an
   `UpdateFunctionConfiguration` call on the orders function by *<principal>*
   at that exact minute. No deployment in the window, no code change: a
   person changed a setting.
3. *"Put all of that in the ticket and assign it to Application Development."*
   → work note + routing.

**Wow beat:** **say the payoff:** "No alarm ever fired — a human changed a
setting and only the users noticed. The agent just named who, what, and
when, from a complaint that said nothing more than 'orders are slow.'"

**Recovery:**
```bash
./scenarios/scenario-3-restore.sh   # back to ~1.2s, effective ~1 min
```
Then the closing beat in Quick: *"The change has been rolled back — confirm
orders are fast again, then resolve the ticket."*

> **Caveat: always restore before running scenario 2.** The stack redeploy in
> scenario 2 would silently undo the config change anyway, killing the
> symptom. Run `scenario-3-restore.sh` first, every time.

---

## Timing cheat sheet

| Step | Latency |
|---|---|
| Surge start → Throttles ALARM | 2–4 min |
| Error-rate ALARM → ServiceNow incident (workflow 2 only) | < 1 min |
| Surge stop → alarm OK | ~5 min after last burst |
| Bad-deploy push → CI deploy green | ~2 min |
| Deploy → first errors → alarm | 1–2 min |
| Revert push → alarm OK | ~5 min |
| Scenario 3 config change → slow orders live | ~1 min |
| Slow orders → Duration step visible in metrics | 2–3 min |
| Scenario 3 restore → orders fast again | ~1 min |
| Investigation launch → completed report | 5–8 min |

## Failure contingencies

- **Scenario script exits non-zero** → the pipeline/stack has a problem; do
  NOT improvise on stage. The scripts tell you exactly what failed.
- **Agent can't find a ticket for a user report** → that's correct behavior
  in workflows 1 and 3 — those problems deliberately don't auto-ticket. The
  agent should offer to create one; if it doesn't, ask it to.
- **Incident doesn't appear (workflow 2)** → check the PDI is awake (step 4
  of preflight); the EventBridge→Lambda automation fails silently against a
  hibernating PDI.
- **Agent gives a shallow answer** → ask a follow-up ("what do the logs show
  around the time the errors started?"). The evidence is all there.
- **Two incidents on screen** → always name the incident number you want
  updated.

## After every demo session

Run the post-demo check — it catches the "bad commit left deployed" trap:
```bash
./scenarios/end-of-demo-check.sh
```
If you ran scenario 2 during the session, the revert is part of the demo's
closing beat — but if the session got cut short, this check reminds you.
Same for scenario 3: the restore is the closing beat, but verify
`PROCESSING_TIME_SECONDS` is back to `1.2` (preflight step 3 shows the
command) if the session ended early.

## Reset / teardown

- Between runs: close demo incidents (from Quick), confirm both alarms OK,
  `PROCESSING_TIME_SECONDS` is `1.2`, and `git log` should end on a revert
  commit (healthy code deployed).
- Full teardown: **Cleanup** workflows in GitHub Actions (ec2-test stack), and
  `aws cloudformation delete-stack --stack-name devops-agent-orders-app`.
- Idle cost is ~$0 (Lambda free tier); the traffic generator runs 24/7 —
  disable the `DevOpsDemo-orders-traffic-schedule` EventBridge rule if you
  want it quiet between demo days:
  `aws events disable-rule --name DevOpsDemo-orders-traffic-schedule --region us-east-1`
