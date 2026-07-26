# Demo Guide: Quick Desktop + DevOps Agent + ServiceNow

**Story:** A non-technical support analyst uses Amazon Quick Desktop as their
single interface. Behind it: the AWS DevOps Agent (investigation) and a
ServiceNow MCP server (ticketing). The analyst never opens the AWS console.

**The app:** "Orders API" — a Lambda that processes customer orders
(inventory + payment, ~1.2s each) with reserved concurrency 5, fed by a
traffic generator every minute. Alarms auto-create ServiceNow incidents via
EventBridge (existing snow-automation stack). Incidents arrive **unassigned**.

---

## Workflow 1 — "Checkout is failing" → triage advice → route to the right team

**Prep (2-4 min before you need the incident):**
```bash
./scenarios/scenario-1-load-surge.sh
```
This sends a 600-order surge. The API throttles (concurrency cap 5),
`DevOpsDemo-OrdersAPI-Throttles` fires, and an incident appears in ServiceNow.

**On stage, in Quick:**
1. *"Customers are saying checkout is timing out. Are there any open incidents
   about this?"* → Quick lists the throttling incident (ServiceNow MCP).
2. *"Can you investigate what's going on with the orders API?"* → DevOps Agent
   MCP investigates: throttle metrics, reserved concurrency 5 exceeded,
   traffic surge — **not a code defect**. Runbook says capacity request goes
   to Application Development.
3. *"Update the ticket with what you found and assign it to the right team."*
   → Quick adds a work note summarizing the diagnosis and sets
   `assignment_group: Application Development`, priority raised.

**Wow beat:** the analyst triaged and correctly routed an infrastructure
incident without knowing what "reserved concurrency" means.

**Recovery:** traffic normalizes on its own within ~5 min (surge is one-shot).
Close the incident from Quick: *"Resolve the ticket — traffic surge has
passed, capacity increase requested."*

## Workflow 2 — "Orders are erroring" → agent finds the guilty commit

**Prep (~5 min before you need the incident):**
```bash
./scenarios/scenario-2-bad-deploy.sh
```
Pushes a realistic commit — *"Add fraud screening to order processing"* — that
reads a field checkout traffic doesn't send. GitHub Actions deploys it; every
order then fails with `KeyError: 'shipping_address'`;
`DevOpsDemo-OrdersAPI-HighErrorRate` fires; incident auto-created.

**On stage, in Quick:**
1. *"We're getting reports that every order is failing. What's happening?"*
   → lists the error-rate incident.
2. *"Investigate the orders API errors — what changed?"* → DevOps Agent digs
   into CloudWatch logs (KeyError traceback), correlates timing with the
   GitHub commit "Add fraud screening to order processing" — names the commit,
   author, and the exact line reading `shipping_address`.
3. *"Update the ticket: root cause, the commit responsible, and assign to
   Application Development to revert."* → work note + routing via ServiceNow MCP.

**Wow beat:** from "orders are failing" to *the exact commit* in three
questions, then the fix:
```bash
./scenarios/scenario-2-revert.sh   # revert + redeploy; alarm clears ~5 min
```

---

## Timing cheat sheet

| Step | Latency |
|---|---|
| Surge script → Throttles alarm | 2–4 min |
| Bad-deploy push → deploy done | ~2 min |
| Deploy → first errors → alarm | 1–2 min |
| Alarm → ServiceNow incident | < 1 min |
| Revert push → alarm OK | ~5 min |

## Reset / teardown

- Both scenarios self-recover (surge is one-shot; revert script rolls back).
- Close demo incidents from Quick (good closing beat) or leave them.
- Full teardown: run the **Cleanup** workflows in GitHub Actions.
- The orders stack idles at ~$0/month (Lambda free tier; traffic gen is tiny).
