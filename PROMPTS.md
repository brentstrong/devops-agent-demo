# Prompt Pack: Quick Desktop + DevOps Agent + ServiceNow Demo

The analyst persona is **non-technical** — every prompt is phrased the way a
support analyst would actually talk. That's the demo's core claim: plain
English in, expert triage out. Resist the urge to use AWS vocabulary in your
prompts; the wow moment is the agent *translating* jargon into evidence, not
you speaking jargon at it.

---

## Warm-up (during T-30 preflight, off stage)

These absorb uvx cold-start and prove both MCP connections work:

> "List any open incidents in ServiceNow."

> "List any open change requests in ServiceNow."

(The second one doubles as the **variant check** for workflow 3: what comes
back must match the variant you prepped — a CHG naming the orders API for
variant A, nothing orders-related for variant B. Stale CHG? Run
`./scenarios/cleanup-changes.sh` before going on.)

> "What AWS services are you able to investigate?"

> "Send me a test Teams message to confirm notifications work."

(If the Teams test fails, remove the notification expectation from your
narration — the agent is instructed to skip notifications when Teams is
unavailable rather than apologize on stage.)

If either stalls, restart Quick and re-run. Do not go on stage without both
returning cleanly.

**Workflow 3 go/no-go:** CloudTrail Event history can lag 5–15 minutes. If you
ran `scenario-3-slow-orders.sh` less than ~15 minutes ago, verify the config
change is visible before asking the agent "what changed":

```bash
aws cloudtrail lookup-events --lookup-attributes \
  AttributeKey=ResourceName,AttributeValue=DevOpsDemo-orders-api \
  --region us-east-1 --max-results 3
```

If it returns nothing yet, stall with workflow beats that don't need
attribution (symptom confirmation, ticket creation) until it appears. The
same caveat covers the **"was that change authorized?"** beat — the agent
can't correlate a change request to a config change it can't see in
CloudTrail yet.

---

## Workflow 1 — Traffic surge (user-reported: create + triage + route)

### Beat 1 — Report the symptom (ServiceNow MCP)
> "Customers are calling saying checkout keeps timing out. Can you check if
> anyone is already looking at this?"

*Expect:* **nothing found** — the throttling problem deliberately doesn't
auto-ticket — and the agent offers to create an incident. Point at that on
screen: **"The monitoring saw this, but nothing filed a record. This is how
most real problems arrive — a phone call, not an alarm."**

### Beat 2 — Create + investigate (ServiceNow MCP → DevOps Agent)
> "Yes — open a ticket and investigate what's going on."

*Expect:* a fresh INC number minted on screen (call it out — that's the
beat) and confirmation the investigation launched (it takes 5–8 minutes to
complete — see the interim beat below).

**Interim beat (while the investigation runs):**
> "Any findings yet? Check on the investigation."

*Expect:* a sub-agent progress summary; the full answer lands in 5–8 min.
Narrate the sub-agents (metrics, change history, deployments) while you
wait — or cut to a pre-completed investigation (DEMO.md preflight step 7).

**Once complete, expect the evidence chain:** throttle spike, concurrency
limit of 5, traffic surge, error rate flat, no recent deployment → capacity
issue, not broken code.

**Follow-up that makes the evidence land (use it even if the first answer is
good):**
> "How do you know it's not caused by a bad code change?"

*Expect:* errors flat before/during the surge; no deploy in the window. This
is the credibility beat — the agent showing its work.

### Beat 3 — Act (ServiceNow MCP)
Split compound asks — one action per prompt is far more reliable:

> "Add a work note to INC00xxxxx summarizing your diagnosis in plain language
> for the team that will pick it up."

> "Now assign INC00xxxxx to the Application Development group, and bump it
> up — this is hitting lots of customers."

(Persona-natural and habit-safe: the agent raises impact/urgency and lets
ServiceNow derive priority, rather than writing the often read-only
priority field directly.)

*Say the payoff:* "No alarm filed that ticket — a customer complaint did.
Three questions later it's an evidence-backed incident in the right team's
queue, and no engineer got paged to do the routing."

### Beat 4 — Close (after stop-surge, optional closing beat)
> "Check the orders system again — has the surge passed?"

> "Resolve INC00xxxxx: traffic surge has subsided, capacity increase has been
> requested from Application Development."

---

## Workflow 2 — Bad deploy (find the guilty commit)

### Beat 1 — Discover
> "We're getting reports that every single order is failing. Is there an
> incident for that?"

*Expect:* the auto-created error-rate incident, **unassigned** — the
automation filed it but nobody owns it. Point at that on screen.

### Beat 2 — Investigate (the money prompt)
> "Investigate INC00xxxxx. Orders were working fine an hour ago — what
> changed?"

*"What changed?" is the key phrase* — it points the agent at deploy history
and GitHub, not just metrics.

**Interim beat (while the investigation runs, 5–8 min):**
> "Any findings yet? Check on the investigation."

*Expect:* a sub-agent progress summary; narrate the sub-agents (metrics,
change history, deployments) while you wait — or cut to a pre-completed
investigation (DEMO.md preflight step 7).

*Expect the evidence chain:* KeyError: 'shipping_address' in the logs
starting HH:MM → Deploy Orders Application workflow finished HH:MM-1 →
commit **"Add fraud screening to order processing"** added the line that
reads the missing field.

**If the agent names the commit but not the line, cash in the wow with:**
> "Show me exactly what that change did and why it breaks orders."

### Beat 3 — Act
> "Update INC00xxxxx with the root cause — include the commit name and what
> it broke — and assign it to Application Development to revert."

*Say the payoff:* "The person who just found the exact guilty commit never
opened the AWS console and never read a line of code."

### Beat 3b — Drive the change process (new)
> "File an emergency change request to revert this, and link it to the
> incident."

*Expect:* the agent creates a **type=emergency** change request whose short
description names the revert and the guilty commit, whose description
references INC00xxxxx — and then adds a work note to INC00xxxxx citing the
new CHG number. Call out both numbers on screen: the incident and the
change, **linked both ways**. ("Change request" is fine in persona — that's
ITSM language a support analyst uses every day.)

**If it creates the CHG but doesn't note the incident (or vice versa), split
the ask — one action per prompt:**
> "Now add a work note to INC00xxxxx referencing that change request number."

*Say the payoff:* "The agent isn't just reading tickets — it's driving the
change process: incident triaged AND an emergency change raised for the fix,
linked both ways."

### Beat 4 — Verify the fix (after scenario-2-revert.sh runs off stage)
> "Application Development says they've reverted the change. Can you confirm
> orders are processing normally again?"

> "Great — resolve INC00xxxxx: bad deployment reverted, orders confirmed
> healthy."

Full loop on screen: detect → diagnose → route → fix → verify → close, all
through a ticket.

---

## Workflow 3 — Silent config change (who, what, when)

### Beat 1 — Report the symptom
> "People are complaining that placing an order takes forever today — like
> 10 seconds. Is anything wrong?"

*Expect:* no incident found — by every alarm's definition, nothing is
broken — and the agent offers to create one. Say yes and let it launch the
investigation:

> "Yes — open a ticket and find out what's going on."

Watch the new INC number get minted on screen.

### Beat 2 — The attribution prompt (after ticket created + investigation)
> "What changed, and who changed it?"

**Interim beat (while the investigation runs, 5–8 min):**
> "Any findings yet? Check on the investigation."

*Expect:* a sub-agent progress summary; narrate the sub-agents (metrics,
change history, deployments) while you wait — or cut to a pre-completed
investigation (DEMO.md preflight step 7).

*Expect the evidence chain:* average order time jumped from ~1 second to
~9 seconds at HH:MM → at that exact minute, CloudTrail shows an
`UpdateFunctionConfiguration` change to the orders system made by a named
person — no deployment, no code change. A human changed a setting.

*Say the payoff:* "No alarm ever fired — a human changed a setting and only
the users noticed. The agent just named who, what, and when."

### Beat 3 — Was it authorized? (the change-request beat)
> "Was that change authorized? Is there a change request for it?"

Pick ONE variant per audience — only one prep script runs (see DEMO.md).

**Variant A — Authorized change** (prep `./scenarios/scenario-3-authorized-change.sh`):
*Expect:* the agent finds a change request covering today's window that names
the Orders API processing-time tuning, reports the change was **approved** (the record's State may read "New" on this demo instance — that's expected; the "Approval: approved" field is what matters),
and — the wow — reads that change request's **own backout plan** back as the
fix. Follow up to land it:

> "What does the change request say the rollback steps are?"

*Say the payoff:* "The agent didn't just find who changed it — it found the
approved plan, and read that plan's own rollback steps back as the fix. This
was an authorized change with an unintended side effect, and the fix was
already written down."

**Variant B — Unauthorized / out-of-process** (prep `./scenarios/scenario-3-unauthorized-change.sh`):
*Expect:* the agent searches change requests, finds **none** covering the
window, and raises a governance flag — this change was made outside the
change-management process, with no approved change request.

*Say the payoff (the compliance angle for a regulated environment):* "For a
regulated environment, that's the finding that matters — not just what
changed, but that it changed *without authorization*. A governance gap no
alarm and no pipeline would ever have caught."

### Beat 4 — Act
> "Put all of that in the ticket — include whether the change was authorized —
> and assign it to Application Development."

(Variant B: add *"and flag that there was no change request for it"* so the
governance finding lands in the work note.)

### Beat 5 — Close (after scenario-3-restore.sh runs off stage)
> "The change has been rolled back — confirm orders are fast again, then
> resolve the ticket."

---

## Phrasing principles (why these work)

1. **Name the incident number** once you have it. Two demo incidents may
   exist; ambiguity is the #1 live-demo failure.
2. **One action per prompt** for ServiceNow writes. Compound asks ("add a
   note and assign and set priority") sometimes drop an action.
3. **Ask "what changed?"** not "check the logs" — it cues deployment and
   config-change correlation, which is the wow.
4. **Ask "how do you know?"** — the evidence-chain answer is more impressive
   than the conclusion, and it inoculates against "it's staged" skepticism.
5. **If no ticket exists, that's a feature** — the agent creates it. Don't
   rush past the moment; let the audience see the ticket number get minted.
6. **Stay in persona.** No "Lambda", no "concurrency", no "CloudWatch" in
   your prompts. If the audience hears you speak AWS, the "non-technical
   analyst" claim dies.

## Recovery prompts (when something goes sideways live)

| Symptom | Prompt |
|---|---|
| Agent gives a shallow answer | "Dig deeper — what do the logs show right around the time the problem started?" |
| Agent finds no ticket but doesn't offer to create one | "There's no existing ticket? Please open a new incident for this and start investigating." |
| Agent investigates the wrong thing | "Focus on the orders system specifically — incident INC00xxxxx." |
| ServiceNow update seems ignored | "Did the update to INC00xxxxx succeed? Show me its current state." |
| Two incidents confuse it | "Only look at INC00xxxxx — ignore the other incidents for now." |
| Agent won't commit to a root cause | "Based on the timing evidence, what is the most likely cause? It's OK to give your best assessment." |
| Investigation still running | "Check status — summarize anything you've found so far." |
| Agent cites a config change from the wrong time (workflow 3) | "Which change happened at the same minute the slowdown started? Earlier changes were before the problem began — ignore those." |
| Agent finds the slowdown but not the cause (workflow 3) | "Nothing was deployed, so what else could have changed? Check for any configuration or settings changes around that time." |
| Agent doesn't check for a change request (workflow 3) | "Is there a change request in ServiceNow that authorized that change? Check the change-management record, not just the technical logs." |
| Agent cites the wrong change request | "Which change request actually covers the orders API and today's window? Ignore ones for other systems or other days." |
| Agent files the wrong change type (workflow 2) | "This is an urgent production fix — make it an emergency change request." |
