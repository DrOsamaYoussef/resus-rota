#!/usr/bin/env python3
"""Regression checks for the Resus-Rota solve engine.

Run:  python3 engine-checks.py
Talks to the live service. Each check prints PASS or FAIL with the numbers it saw.
The base department is the repo's sample-request.json (9 doctors, Jan 2027, seed
202701). Requests go through curl because Cloudflare refuses the bare python
user agent with error 1010.

ENGINE_BASE overrides the host, so the same suite can be run against a service
started from the source before it is deployed:

    ENGINE_BASE=http://localhost:8899 python3 engine-checks.py

Checks 1 to 5 are the original suite, unchanged: plain month, fixed days, a
contradicting pin, and the surplus at S=3 and S=8. Checks 6 to 16 cover rules 26,
32, 35, 51, 67, 68 and 69 - the overtime card, the month that cannot reach its
cover, and a doctor who joins or is absent mid-month.
"""
import json, os, subprocess, sys, time

BASE = os.environ.get("ENGINE_BASE", "https://resus-rota-engine.elbzar.workers.dev")
BASE_BODY = {'config': {'id': 'example-department', 'name': 'Emergency Department', 'hospital': 'Example Hospital', 'weekendDays': [5, 6], 'coverage': {'1': ['A', 'A*', 'B*', 'C'], '2': ['A', 'A*', 'B*', 'C'], '3': ['A', 'A*', 'B*', 'C'], '4': ['A', 'A*', 'B*', 'C'], '5': ['A', 'A*', 'B*', 'C'], '6': ['A', 'A*', 'B*', 'C'], '7': ['A', 'A', 'B', 'B*', 'C']}, 'shiftCodes': [{'code': 'A', 'label': 'Morning', 'start': '07:00', 'end': '15:00'}, {'code': 'A*', 'label': 'Late morning', 'start': '11:00', 'end': '19:00'}, {'code': 'B', 'label': 'Evening', 'start': '15:00', 'end': '23:00'}, {'code': 'B*', 'label': 'Late evening', 'start': '19:00', 'end': '03:00'}, {'code': 'C', 'label': 'Night', 'start': '23:00', 'end': '07:00'}], 'rules': {'maxConsecutiveShifts': 5, 'maxConsecutiveNights': 4, 'minRestHours': 11, 'noBackwardShiftWithoutDayOff': True, 'targetTolerance': 0, 'blockTarget': 3}, 'doctors': [{'id': 'd1', 'name': 'Dr. Layla Haddad', 'role': 'Consultant', 'targetShifts': 15, 'allowedCodes': ['A'], 'preferredCodes': ['A'], 'worksWeekends': False, 'pins': [{'date': '2027-01-03', 'code': 'A'}, {'date': '2027-01-10', 'code': 'A'}, {'date': '2027-01-17', 'code': 'A'}, {'date': '2027-01-24', 'code': 'A'}, {'date': '2027-01-31', 'code': 'A'}]}, {'id': 'd2', 'name': 'Dr. Omar Farouk', 'targetShifts': 15, 'allowedCodes': ['A', 'A*', 'B*', 'C'], 'preferredCodes': ['C'], 'role': 'Specialist'}, {'id': 'd3', 'name': 'Dr. Samir Khoury', 'targetShifts': 15, 'allowedCodes': ['A', 'A*', 'B', 'B*', 'C'], 'role': 'Registrar'}, {'id': 'd4', 'name': 'Dr. Nadia Aziz', 'targetShifts': 15, 'allowedCodes': ['A', 'A*', 'B', 'B*', 'C'], 'preferredCodes': ['B*'], 'role': 'Resident'}, {'id': 'd5', 'name': 'Dr. Karim Mansour', 'targetShifts': 14, 'allowedCodes': ['A', 'A*', 'B', 'B*', 'C'], 'role': 'Specialist'}, {'id': 'd6', 'name': 'Dr. Rana Habib', 'targetShifts': 14, 'allowedCodes': ['A', 'A*', 'B', 'B*', 'C'], 'preferredCodes': ['A*'], 'role': 'Registrar'}, {'id': 'd7', 'name': 'Dr. Yusuf Barakat', 'targetShifts': 14, 'allowedCodes': ['A', 'A*', 'B', 'B*', 'C'], 'role': 'Resident'}, {'id': 'd8', 'name': 'Dr. Dina Saleh', 'targetShifts': 14, 'allowedCodes': ['A', 'A*', 'B', 'B*', 'C'], 'role': 'Consultant'}, {'id': 'n9', 'name': 'Dr. Hana Zayed', 'role': 'Registrar', 'targetShifts': 13}], 'headName': 'Dr. Salma Al-Rashid', 'headTitle': 'Head of Department'}, 'year': 2027, 'month': 1, 'seed': 202701}

def post(body):
    out = subprocess.run(["curl", "-s", "-m", "60", "-w", "\n%{http_code}",
                          "-X", "POST", BASE + "/solve",
                          "-H", "content-type: application/json",
                          "--data-binary", "@-"],
                         input=json.dumps(body).encode(), capture_output=True)
    text = out.stdout.decode()
    body_text, _, code = text.rpartition("\n")
    return int(code or 0), json.loads(body_text) if body_text.strip() else {}

def collect(job):
    # 225 polls at 0.4 s keeps the original ninety-second patience while answering a
    # fast job quickly; cutting the interval without raising the count would have
    # failed any month that honestly took twenty seconds.
    for _ in range(225):
        out = subprocess.run(["curl", "-s", "-m", "30", BASE + "/solve/" + job],
                             capture_output=True)
        d = json.loads(out.stdout.decode())
        if d.get("status") != "running":
            return d
        time.sleep(0.4)
    return {"status": "timeout"}

def solve(name, body):
    code, first = post(body)
    if code != 202:
        print(f"FAIL {name}: POST {code} {first}", flush=True)
        # A check that could not run is a failed check, not a check that vanishes
        # from the count.
        results.append(False)
        return None
    done = collect(first["jobId"])
    if done.get("status") != "done":
        print(f"FAIL {name}: job {done}", flush=True)
        results.append(False)
        return None
    return done["result"]

def check(name, ok, detail):
    print(("PASS " if ok else "FAIL ") + name + " - " + detail, flush=True)
    return ok

def copy():
    return json.loads(json.dumps(BASE_BODY))

def short_month(**kw):
    """The sample department with one doctor's number cut, so capacity 125 < 129."""
    b = copy()
    for d in b["config"]["doctors"]:
        if d["id"] == "d5":
            d["targetShifts"] = 10
    b.update(kw)
    return b

results = []

# ---------------------------------------------------------------- 1 to 5: the
# original suite, unchanged.
r = solve("plain", copy())
if r:
    results.append(check("plain month is unchanged",
        r["status"] == "OPTIMAL" and len(r["assignments"]) == 129
        and r["objective"] == 62142.0 and r["fixedAssignments"] == []
        and r.get("uncoveredCount", 0) == 0
        and r.get("weekendSpread") == 0 and r.get("over") == {},
        f"status={r['status']} assignments={len(r['assignments'])} objective={r['objective']} "
        f"weekendSpread={r.get('weekendSpread')} over={r.get('over')}"))

b = copy()
b["fixedAssignments"] = [{"date": "2027-01-05", "code": "C", "doctorId": "d3"},
                         {"date": "2027-01-12", "code": "B*", "doctorId": "d4"}]
r = solve("pinned", b)
if r:
    have = {(a["date"], a["code"], a["doctorId"]) for a in r["assignments"]}
    ok = all((f["date"], f["code"], f["doctorId"]) in have for f in b["fixedAssignments"])
    results.append(check("fixed days come back untouched", ok,
        f"present={ok} status={r['status']} assignments={len(r['assignments'])}"))

b = copy()
b["fixedAssignments"] = [{"date": "2027-01-01", "code": "A", "doctorId": "d1"}]
code, first = post(b)
results.append(check("contradicting pin is refused", code == 400 and "weekends" in first.get("error", ""),
    f"{code} {first.get('error')}"))

for k, want_rows in ((3, [3, 0]), (8, [5, 3])):
    b = copy()
    for d in b["config"]["doctors"][:k]:
        d["targetShifts"] += 1
    b["surplus"] = {"distributable": ["C"],
                    "order": [{"code": "C", "weekday": 5}, {"code": "C", "weekday": 3}]}
    r = solve(f"surplus S={k}", b)
    if r:
        rows = [row["placed"] for row in r["surplusOrder"]]
        results.append(check(f"surplus S={k} places {want_rows[0]} then {want_rows[1]}",
            rows == want_rows and r["surplusUnplaced"] == 0
            and len(r["assignments"]) == 129 + k,
            f"rows={rows} unplaced={r['surplusUnplaced']} "
            f"assignments={len(r['assignments'])} gap={r['surplusFairnessGap']} "
            f"days={sorted(r['surplusPerDay'])}"))

# ---------------------------------------------------------------- 6 to 9: the
# overtime card, rules 26, 32, 35 and 69.
r = solve("short, no card", short_month())
if r:
    ot = r.get("overtime") or {}
    results.append(check("a short month with no card leaves the posts empty",
        len(r["assignments"]) == 125 and r.get("uncoveredCount") == 4
        and r["over"] == {} and ot.get("gap") == 4 and ot.get("unfilled") == 4
        and ot.get("placed") == [] and ot.get("refused") == [],
        f"assignments={len(r['assignments'])} uncovered={r.get('uncoveredCount')} "
        f"over={r['over']} overtime={ot}"))

r = solve("short, card covers it", short_month(overtime={"perDoctor": {"d2": 2, "d3": 2}}))
if r:
    ot = r.get("overtime") or {}
    results.append(check("the card fills the gap, and the month is whole",
        len(r["assignments"]) == 129 and r.get("uncoveredCount") == 0
        and ot.get("unfilled") == 0 and len(ot.get("placed") or []) == 4
        and ot.get("refused") == [] and sum(r["over"].values()) == 4,
        f"assignments={len(r['assignments'])} placed={ot.get('placed')} over={r['over']}"))

r = solve("short, card is partial", short_month(overtime={"perDoctor": {"d2": 1}}))
if r:
    ot = r.get("overtime") or {}
    results.append(check("a partial card fills what it can and reports the rest",
        len(r["assignments"]) == 126 and ot.get("gap") == 4
        and len(ot.get("placed") or []) == 1 and ot.get("unfilled") == 3,
        f"assignments={len(r['assignments'])} placed={len(ot.get('placed') or [])} "
        f"unfilled={ot.get('unfilled')}"))

card_days = ["2027-01-11", "2027-01-12", "2027-01-13", "2027-01-14"]
r = solve("short, days on the card", short_month(overtime={"days": card_days}))
if r:
    ot = r.get("overtime") or {}
    placed = ot.get("placed") or []
    results.append(check("the card's days are the only days overtime lands on",
        len(r["assignments"]) == 129 and ot.get("unfilled") == 0 and len(placed) == 4
        and all(p["date"] in card_days for p in placed),
        f"assignments={len(r['assignments'])} placed={placed}"))

# ---------------------------------------------------------------- 10 to 11: the
# card's own rules.
b = short_month(overtime={"days": card_days, "perDoctor": {"d2": 1}})
code, first = post(b)
results.append(check("days and perDoctor together are refused",
    code == 400 and "both" in first.get("error", ""), f"{code} {first.get('error')}"))

b = short_month(overtime={"perDoctor": {"nobody": 1}})
code, first = post(b)
results.append(check("a card naming an unknown doctor is refused",
    code == 400 and "unknown doctor" in first.get("error", ""), f"{code} {first.get('error')}"))

# ---------------------------------------------------------------- 12 to 13: a
# doctor who joins or is absent mid-month, rules 67 and 68.
b = copy()
for d in b["config"]["doctors"]:
    if d["id"] == "d3":
        d["startDate"] = "2027-01-15"
r = solve("joiner", b)
if r:
    early = [a for a in r["assignments"] if a["doctorId"] == "d3" and a["date"] < "2027-01-15"]
    ot = r.get("overtime") or {}
    results.append(check("a joiner is given nothing before his start date, quota prorated",
        not early and r.get("capacity") == 122 and ot.get("gap") == 7
        and r.get("uncoveredCount") == 7,
        f"early={len(early)} capacity={r.get('capacity')} gap={ot.get('gap')} "
        f"uncovered={r.get('uncoveredCount')}"))

b = copy()
for d in b["config"]["doctors"]:
    if d["id"] == "d3":
        d["absent"] = [{"from": "2027-01-10", "to": "2027-01-14"}]
r = solve("absence", b)
if r:
    inside = [a for a in r["assignments"]
              if a["doctorId"] == "d3" and "2027-01-10" <= a["date"] <= "2027-01-14"]
    results.append(check("an absence takes its days out and leaves the number alone",
        not inside and r.get("capacity") == 129 and len(r["assignments"]) == 129
        and r.get("uncoveredCount") == 0,
        f"inside={len(inside)} capacity={r.get('capacity')} "
        f"assignments={len(r['assignments'])}"))

# ---------------------------------------------------------------- 14 to 16: rule
# 51's report, the percentage, and the card on a month that needs none.
b = copy()
for d in b["config"]["doctors"]:
    d["allowedCodes"] = ["A"]
    d.pop("preferredCodes", None)
r = solve("impossible", b)
if r:
    reasons = sorted({u["reason"] for u in r.get("uncovered") or []})
    results.append(check("a month nothing can cover comes back partial and named",
        r["status"] in ("OPTIMAL", "FEASIBLE") and r.get("uncoveredCount", 0) > 0
        and len(r["assignments"]) > 0 and reasons == ["no eligible doctor"],
        f"status={r['status']} assignments={len(r['assignments'])} "
        f"uncovered={r.get('uncoveredCount')} reasons={reasons}"))

a = solve("card, percent 50", short_month(overtime={"perDoctor": {"d2": 2, "d3": 2},
                                                 "acceptPercent": 50}))
b2 = solve("card, percent 10", short_month(overtime={"perDoctor": {"d2": 2, "d3": 2},
                                                   "acceptPercent": 10}))
if a and b2:
    results.append(check("the acceptance percentage changes nothing",
        (a.get("overtime") or {}).get("placed") == (b2.get("overtime") or {}).get("placed")
        and a["objective"] == b2["objective"],
        f"objective {a['objective']} vs {b2['objective']}"))

b = copy()
b["overtime"] = {"perDoctor": {"d2": 5}}
r = solve("card, no gap", b)
if r:
    results.append(check("a card on a month that needs none is not read",
        "overtime" not in r and r["over"] == {} and len(r["assignments"]) == 129
        and r["objective"] == 62142.0,
        f"overtime_key={'overtime' in r} objective={r['objective']} over={r['over']}"))

# ---------------------------------------------------------------- 17 to 18: pins
# that push a doctor past his number, and pins that contradict each other.
b = short_month()
pins = [{"date": f"2027-01-{n:02d}", "code": "A*", "doctorId": "d5"}
        for n in (4, 6, 8, 11, 13, 15, 18, 20, 22, 25, 27)]
b["fixedAssignments"] = pins
r = solve("pins above the number", b)
if r:
    have = {(a["date"], a["code"], a["doctorId"]) for a in r["assignments"]}
    kept = all((p["date"], p["code"], p["doctorId"]) in have for p in pins)
    results.append(check("days already worked above his number are kept and counted",
        kept and r["over"] == {"d5": 1} and r["status"] in ("OPTIMAL", "FEASIBLE"),
        f"pins_present={kept} over={r['over']} assignments={len(r['assignments'])}"))

b = copy()
b["fixedAssignments"] = [{"date": "2027-01-05", "code": "C", "doctorId": "d3"},
                         {"date": "2027-01-06", "code": "A", "doctorId": "d3"}]
code, first = post(b)
done = collect(first["jobId"]) if code == 202 and first.get("jobId") else {}
results.append(check("pins that contradict each other are refused, named",
    code == 202 and done.get("status") == "error"
    and "fixed days" in (done.get("error") or ""),
    f"{done.get('status')} {done.get('error')}"))

# ---------------------------------------------------------------- 19 to 20: rule
# 33 item 3 and rule 34 - no order to follow, so the least-covered days first.
def with_surplus(inc, count, surplus):
    b = copy()
    for d in b["config"]["doctors"][:count]:
        d["targetShifts"] += inc
    b["surplus"] = surplus
    return b

r = solve("empty order, S=8", with_surplus(1, 8, {"distributable": ["C"], "order": []}))
if r:
    days = sorted(r["surplusPerDay"])
    results.append(check("an empty order fills the least-covered days first",
        r["surplusUnplaced"] == 0 and len(r["surplusPerDay"]) == 8
        and max(r["surplusPerDay"].values()) == 1
        and r["surplusPerCode"] == {"C": 8}
        and r["surplusFairnessGap"]["days"] == 1
        and len(r["assignments"]) == 137 and days[0] == "2027-01-01",
        f"unplaced={r['surplusUnplaced']} days={len(r['surplusPerDay'])} "
        f"perCode={r['surplusPerCode']} gap={r['surplusFairnessGap']} "
        f"assignments={len(r['assignments'])} first={days[:3]}"))

r = solve("empty order, S=40", with_surplus(5, 8, {"distributable": ["C"], "order": []}))
if r:
    results.append(check("the rounds repeat until the surplus is used up, and stop",
        r["surplusUnplaced"] == 0 and sum(r["surplusPerDay"].values()) == 40
        and len(r["surplusPerDay"]) == 31 and max(r["surplusPerDay"].values()) == 2
        and r["surplusFairnessGap"]["days"] == 1
        and len(r["assignments"]) == 169,
        f"placed={sum(r['surplusPerDay'].values())} days={len(r['surplusPerDay'])} "
        f"max/day={max(r['surplusPerDay'].values())} "
        f"gap={r['surplusFairnessGap']} assignments={len(r['assignments'])}"))

# ---------------------------------------------------------------- 21: rule 36,
# weekends spread so that no doctor is more than one ahead of another.
b = copy()
for d in b["config"]["doctors"][:3]:
    d["worksWeekends"] = False
r = solve("weekend spread", b)
if r:
    wk = r.get("weekendsPerDoctor") or {}
    workers = {k: v for k, v in wk.items() if v}
    spread = (max(workers.values()) - min(workers.values())) if workers else 0
    results.append(check("weekends are spread, not left to whoever the solver liked",
        r.get("weekendSpread") == spread and spread <= 1
        and all(v == 0 for d_id, v in wk.items() if d_id in ("d1", "d2", "d3"))
        and len(r["assignments"]) == 129,
        f"weekends={wk} spread={spread} weekendSpread={r.get('weekendSpread')} "
        f"assignments={len(r['assignments'])}"))

# ---------------------------------------------------------------- 22: rule 44,
# the month opens on the family the previous one ended on.
b = copy()
b["previousFamily"] = {"d2": "evening", "d3": "morning", "d5": "evening"}
r = solve("previous family", b)
if r:
    fam = r.get("familyOfCode") or {}
    order = r.get("familyOrder") or {}
    bad = copy()
    bad["previousFamily"] = {"d2": "nights"}
    code, first = post(bad)
    results.append(check("the previous month's family is read, reported and refused when wrong",
        fam.get("A") == "morning" and fam.get("A*") == "morning"
        and fam.get("B") == "evening" and fam.get("C") == "evening"
        and r.get("familyOrdering") == "reported"
        and order.get("d2", {}).get("carried") == "evening"
        and len(r["assignments"]) == 129 and r["objective"] == 62142.0
        and code == 400 and "morning" in first.get("error", ""),
        f"familyOfCode={fam} ordering={r.get('familyOrdering')} order={order} "
        f"assignments={len(r['assignments'])} refusal={code} {first.get('error')}"))

# ---------------------------------------------------------------- 23: rule 40,
# the search says what it tried and why it refused the rest.
b = copy()
for d in b["config"]["doctors"]:
    d["allowedCodes"] = ["A"]
    d.pop("preferredCodes", None)
r = solve("arrangements", b)
plain = solve("arrangements, plain", copy())
if r and plain:
    tried = r.get("arrangements") or []
    kept = plain.get("arrangements") or []
    results.append(check("the search reports every arrangement and why",
        r.get("arrangementsTried") == 3 and r.get("arrangementsRefused") == 2
        and len(tried) == 3 and all(a.get("reason") for a in tried)
        and sum(1 for a in tried if a["accepted"]) == 1
        and plain.get("arrangementsTried") == 1
        and len(kept) == 1 and kept[0].get("reason"),
        f"impossible tried={r.get('arrangementsTried')} "
        f"refused={r.get('arrangementsRefused')} "
        f"reasons={[a.get('reason') for a in tried]} "
        f"plain tried={plain.get('arrangementsTried')} "
        f"reason={kept[0].get('reason') if kept else None}"))

# ---------------------------------------------------------------- 24: the family
# boundary is the department's, and a department that has not set one is told what
# it was given.
r = solve("boundary, derived", copy())
b = copy()
b["config"]["rules"]["familyBoundary"] = "14:00"
r2 = solve("boundary, set", b)
bad = copy()
bad["config"]["rules"]["familyBoundary"] = "25:00"
code, first = post(bad)
if r and r2:
    results.append(check("the family boundary is a setting, and its default is named",
        (r.get("familyBoundary") or {}).get("time") == "12:30"
        and (r.get("familyBoundary") or {}).get("source") == "derived"
        and r.get("familySplit") == "two families"
        and (r2.get("familyBoundary") or {}).get("time") == "14:00"
        and (r2.get("familyBoundary") or {}).get("source") == "set"
        and code == 400 and "time of day" in first.get("error", ""),
        f"derived={r.get('familyBoundary')} split={r.get('familySplit')} "
        f"set={r2.get('familyBoundary')} refusal={code} {first.get('error')}"))

# ---------------------------------------------------------------- 25: rule 33's
# fallback - a department that has marked nothing still gets its surplus placed.
b = copy()
for d in b["config"]["doctors"]:
    d["targetShifts"] = 18
r = solve("nothing flagged", b)
if r:
    gap = r.get("surplusFairnessGap") or {}
    results.append(check("nothing flagged still places the surplus, spread over the days",
        r.get("capacity") == 162 and r.get("requirement") == 129
        and len(r["assignments"]) == 162 and r["short"] == {} and r["over"] == {}
        and r.get("uncoveredCount") == 0 and r.get("surplusUnplaced") == 0
        and sum(r["surplusPerDay"].values()) == 33
        and gap.get("days", 9) <= 1 and "shifts" in gap,
        f"capacity={r.get('capacity')} requirement={r.get('requirement')} "
        f"filled={len(r['assignments'])} extras={sum(r['surplusPerDay'].values())} "
        f"gap={gap} short={r['short']} notice={r.get('surplusNotice')}"))

# ---------------------------------------------------------------- 26: the three
# stages - the priority code on the priority days, then the priority days, then the
# thinnest days evenly.
b = copy()
b["config"]["doctors"] = b["config"]["doctors"][:8]
for d in b["config"]["doctors"]:
    d["targetShifts"] = 18
for wd in range(1, 7):
    b["config"]["coverage"][str(wd)] = ["A", "A", "B", "C"]
b["config"]["coverage"]["7"] = ["A", "B", "C"]
b["surplus"] = {"distributable": ["C"], "order": [{"code": "C", "weekday": 2}]}
r = solve("staged order", b)
if r:
    rows = r.get("surplusOrder") or []
    per_day = r.get("surplusPerDay") or {}
    tuesdays = [ds for ds in per_day if ds in ("2027-01-05", "2027-01-12",
                                               "2027-01-19", "2027-01-26")]
    gap = r.get("surplusFairnessGap") or {}
    results.append(check("the stages run in order and the remainder still spreads",
        len(r["assignments"]) == 144 and r["short"] == {}
        and rows and rows[0]["placed"] == 4 and len(tuesdays) == 4
        and gap.get("days", 9) <= 1 and gap.get("shifts", 9) <= 1,
        f"filled={len(r['assignments'])} rows={rows} tuesdays={len(tuesdays)} "
        f"extras={sum(per_day.values())} gap={gap} short={r['short']}"))

# ------------------------------------------------------- 17: the number arrives
# prorated. The app computes Doctor.targetFor (model.dart) from the contract
# dates and the leave, and posts it as targetShifts; the engine takes that number
# as data. A doctor on 12 with a mid-month start and two days of leave must leave
# the engine reporting capacity 12 - a second proration here reports less.
b = copy()
b["config"]["doctors"] = [{
    "id": "d1", "name": "Dr. Invented One", "targetShifts": 12,
    "startDate": "2027-01-15", "unavailableDates": ["2027-01-05", "2027-01-06"],
    "allowedCodes": ["A"], "preferredCodes": ["A"]}]
for wd in range(1, 8):
    b["config"]["coverage"][str(wd)] = ["A"]
r = solve("the number is not prorated twice", b)
if r:
    results.append(check("a prorated number is taken as data",
        r.get("capacity") == 12,
        f"capacity={r.get('capacity')} (expected 12) short={r.get('short')} "
        f"requirement={r.get('requirement')}"))

print()
print(f"{sum(1 for x in results if x)}/{len(results)} checks passed")
sys.exit(0 if all(results) and results else 1)
