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

> "What AWS services are you able to investigate?"

If either stalls, restart Quick and re-run. Do not go on stage without both
returning cleanly.

---

## Workflow 1 — Traffic surge (triage + route)

### Beat 1 — Discover (ServiceNow MCP)
> "Customers are telling us checkout is really slow and some orders are
> failing. Are there any open incidents that might be related?"

*Expect:* the throttling incident (AWS CloudWatch Alarm:
DevOpsDemo-OrdersAPI-Throttles), unassigned. Point at that on screen:
**"Notice nobody owns this yet."**

### Beat 2 — Investigate (DevOps Agent)
> "Can you investigate incident INC00xxxxx — what's actually going on with
> the orders system?"

*Expect:* throttle spike, concurrency limit of 5, traffic surge, error rate
flat, no recent deployment → capacity issue, not broken code.

**Follow-up that makes the evidence land (use it even if the first answer is
good):**
> "How do you know it's not caused by a bad code change?"

*Expect:* errors flat before/during the surge; no deploy in the window. This
is the credibility beat — the agent showing its work.

### Beat 3 — Act (ServiceNow MCP)
Split compound asks — one action per prompt is far more reliable:

> "Add a work note to INC00xxxxx summarizing your diagnosis in plain language
> for the team that will pick it up."

> "Now assign INC00xxxxx to the Application Development group and set the
> priority to 2."

*Say the payoff:* "A fifteen-minute Sev2 triage became three questions, and
no engineer got paged to do the routing."

### Beat 4 — Close (after stop-surge, optional closing beat)
> "Check the orders system again — has the surge passed?"

> "Resolve INC00xxxxx: traffic surge has subsided, capacity increase has been
> requested from Application Development."

---

## Workflow 2 — Bad deploy (find the guilty commit)

### Beat 1 — Discover
> "We're getting reports that every single order is failing. Is there an
> incident for that?"

### Beat 2 — Investigate (the money prompt)
> "Investigate INC00xxxxx. Orders were working fine an hour ago — what
> changed?"

*"What changed?" is the key phrase* — it points the agent at deploy history
and GitHub, not just metrics.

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

### Beat 4 — Verify the fix (after scenario-2-revert.sh runs off stage)
> "Application Development says they've reverted the change. Can you confirm
> orders are processing normally again?"

> "Great — resolve INC00xxxxx: bad deployment reverted, orders confirmed
> healthy."

Full loop on screen: detect → diagnose → route → fix → verify → close, all
through a ticket.

---

## Phrasing principles (why these work)

1. **Name the incident number** once you have it. Two demo incidents may
   exist; ambiguity is the #1 live-demo failure.
2. **One action per prompt** for ServiceNow writes. Compound asks ("add a
   note and assign and set priority") sometimes drop an action.
3. **Ask "what changed?"** not "check the logs" — it cues deployment
   correlation, which is the wow.
4. **Ask "how do you know?"** — the evidence-chain answer is more impressive
   than the conclusion, and it inoculates against "it's staged" skepticism.
5. **Stay in persona.** No "Lambda", no "concurrency", no "CloudWatch" in
   your prompts. If the audience hears you speak AWS, the "non-technical
   analyst" claim dies.

## Recovery prompts (when something goes sideways live)

| Symptom | Prompt |
|---|---|
| Agent gives a shallow answer | "Dig deeper — what do the logs show right around the time the problem started?" |
| Agent investigates the wrong thing | "Focus on the orders system specifically — incident INC00xxxxx." |
| ServiceNow update seems ignored | "Did the update to INC00xxxxx succeed? Show me its current state." |
| Two incidents confuse it | "Only look at INC00xxxxx — ignore the other incidents for now." |
| Agent won't commit to a root cause | "Based on the timing evidence, what is the most likely cause? It's OK to give your best assessment." |
