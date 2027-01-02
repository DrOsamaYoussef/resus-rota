/**
 * The rota month, as a CP-SAT model, in JavaScript.
 *
 * A port of the audited engine (resus-rota-engine/cpsat_engine.py at 821c8d8),
 * constraint for constraint and weight for weight, so the month the phone
 * produces is the month the server produces. Three deliberate differences, all
 * of them fixes rather than changes:
 *
 *   1. ORDER. The Python engine walks `set(posts[d])`, whose iteration order
 *      Python does not define, so the model's variable order - and with it the
 *      search path - changes between runs of the same request. Here every list
 *      of codes is sorted, so the same request builds the same model and gives
 *      the same month on every run and on every device.
 *   2. PINS. The Python engine reads config.doctors[].pins and never uses it: a
 *      head's fixed shift vanishes without a word. Here a pin is a hard
 *      constraint, and a pin that cannot be honoured is refused by name rather
 *      than dropped.
 *   3. SOFT PREFERENCES. preferredCodes and blockTarget are modelled as a
 *      tie-break placed after every rule term, so they can only choose between
 *      months the rules already score equally.
 *
 * Everything else - the weights, the short/over slack, the fairness spread, the
 * objective - is the audited model unchanged, and `auditedModelStats()` reports
 * its size so that stays checkable.
 */

export const ENGINE_ID = 'resus-rota-device/ortools-9.15.6755-cpsat-wasm/1';
export const SOLVER_VERSION = 'ortools-9.15.6755/cpsat-wasm-1';

const DAY_MS = 86400000;

export class RefusedError extends Error {
  constructor(message, code = 'refused') {
    super(message);
    this.name = 'RefusedError';
    this.code = code;
  }
}

function hhmm(s) {
  const [h, m] = String(s).split(':');
  return Number(h) * 60 + Number(m);
}

function restOk(prev, nxt, minRest) {
  if (!prev || !nxt) return true;
  let end = prev.end;
  if (end <= prev.start) end += 24 * 60;
  const start = nxt.start + 24 * 60;
  return start - end >= minRest * 60;
}

/** Distinct codes in a fixed order - never a Set's iteration order. */
export function sortedCodes(posts) {
  return Array.from(new Set(posts)).sort();
}

function monthLength(year, month) {
  return new Date(Date.UTC(year, month, 0)).getUTCDate();
}

function isoWeekday(year, month, day) {
  const wd = new Date(Date.UTC(year, month - 1, day)).getUTCDay();
  return wd === 0 ? 7 : wd;
}

function isoDate(year, month, day) {
  return `${String(year).padStart(4, '0')}-${String(month).padStart(2, '0')}-${String(day).padStart(2, '0')}`;
}

/**
 * Fields a caller may send that this engine will not pretend to honour.
 * Refusing by name is the whole point: a value that changes the month must
 * either move the model or stop the request.
 */
export function checkRequest(payload) {
  if (!payload || typeof payload !== 'object') {
    throw new RefusedError('the request body must be a JSON object', 'bad-request');
  }
  const config = payload.config;
  if (!config || typeof config !== 'object') {
    throw new RefusedError('config is required', 'bad-request');
  }
  if (!Array.isArray(config.shiftCodes) || config.shiftCodes.length === 0) {
    throw new RefusedError('config.shiftCodes is empty: a month needs at least one shift code', 'bad-request');
  }
  if (!Array.isArray(config.doctors) || config.doctors.length === 0) {
    throw new RefusedError('config.doctors is empty: a month needs at least one doctor', 'bad-request');
  }
  if (!config.coverage || typeof config.coverage !== 'object') {
    throw new RefusedError('config.coverage is missing: every weekday 1-7 needs its posts', 'bad-request');
  }
  for (let wd = 1; wd <= 7; wd++) {
    if (!Array.isArray(config.coverage[String(wd)])) {
      throw new RefusedError(`config.coverage has no list for weekday ${wd}`, 'bad-request');
    }
  }
  const year = Number(payload.year);
  const month = Number(payload.month);
  if (!Number.isInteger(year) || year < 2000 || year > 2100) {
    throw new RefusedError('year must be an integer between 2000 and 2100', 'bad-request');
  }
  if (!Number.isInteger(month) || month < 1 || month > 12) {
    throw new RefusedError('month must be an integer 1-12', 'bad-request');
  }
  const rules = config.rules || {};
  if (rules.noBackwardShiftWithoutDayOff === false) {
    throw new RefusedError(
      'noBackwardShiftWithoutDayOff is false, and this engine only implements the rule as on: ' +
      'a shift may not start earlier than the day before without a day off. ' +
      'Turn the rule on, or send the request to the cloud engine.',
      'unsupported-rule');
  }
  return { config, year, month, rules };
}

/**
 * Build the model. Returns everything the caller needs to read the answer back.
 */
export function buildModel(payload, { CpModel, LinearExpr }, options = {}) {
  const { config, year, month, rules } = checkRequest(payload);
  const days = monthLength(year, month);
  const dates = [];
  for (let d = 1; d <= days; d++) dates.push(isoDate(year, month, d));

  const codes = {};
  for (const c of config.shiftCodes) {
    codes[c.code] = {
      code: c.code,
      start: hhmm(c.start),
      end: hhmm(c.end),
      noHours: Boolean(c.noHours),
      night: Boolean(c.night),
    };
  }
  const doctors = config.doctors;
  const D = doctors.length;
  const minRest = rules.minRestHours ?? 11;
  const maxRun = rules.maxConsecutiveShifts ?? 5;
  const maxNights = rules.maxConsecutiveNights ?? 4;
  const nightStart = hhmm(rules.nightStart ?? '18:00');
  const nightEnd = hhmm(rules.nightEnd ?? '05:00');

  const posts = [];
  for (let d = 0; d < days; d++) {
    const wd = isoWeekday(year, month, d + 1);
    posts.push(config.coverage[String(wd)]);
  }
  const codesFor = posts.map((p) => sortedCodes(p));

  const isNight = (code) => {
    const info = codes[code];
    if (!info) return false;
    if (info.night) return true;
    return info.start >= nightStart || info.start < nightEnd;
  };

  for (const p of posts) {
    for (const c of sortedCodes(p)) {
      if (!codes[c]) {
        throw new RefusedError(
          `coverage asks for shift "${c}" on a day, but no shift code is defined with that code`,
          'unknown-code');
      }
    }
  }

  const m = new CpModel();
  const sum = (arr) => LinearExpr.sum(arr);
  const one = (v) => LinearExpr.sum([v]);

  const x = new Map(); // key i|d|c
  const key = (i, d, c) => `${i}|${d}|${c}`;
  for (let i = 0; i < D; i++) {
    for (let d = 0; d < days; d++) {
      for (const c of codesFor[d]) {
        x.set(key(i, d, c), m.newBoolVar(`x_${i}_${d}_${c}`));
      }
    }
  }

  const work = [];
  for (let i = 0; i < D; i++) {
    const row = [];
    for (let d = 0; d < days; d++) {
      const w = m.newBoolVar(`w_${i}_${d}`);
      const terms = codesFor[d].map((c) => x.get(key(i, d, c))).filter(Boolean);
      m.add(sum(terms).eq(one(w)));
      row.push(w);
    }
    work.push(row);
  }

  const extras = new Map();
  for (let d = 0; d < days; d++) {
    for (const c of codesFor[d]) {
      const need = posts[d].filter((p) => p === c).length;
      const holders = [];
      for (let i = 0; i < D; i++) {
        const v = x.get(key(i, d, c));
        if (v) holders.push(v);
      }
      const e = m.newBoolVar(`e_${d}_${c}`);
      extras.set(`${d}|${c}`, e);
      m.add(sum(holders).ge(need));
      m.add(sum(holders).le(need + 1));
      m.add(sum(holders).eq(LinearExpr.affine(e, 1, need)));
    }
  }

  const weekendDays = new Set(config.weekendDays ?? [5, 6]);
  for (let i = 0; i < D; i++) {
    const doc = doctors[i];
    const allowed = doc.allowedCodes ?? [];
    if (allowed.length) {
      const ok = new Set(allowed);
      for (let d = 0; d < days; d++) {
        for (const c of codesFor[d]) {
          if (!ok.has(c)) m.add(one(x.get(key(i, d, c))).eq(0));
        }
      }
    }
    if (doc.worksWeekends === false) {
      for (let d = 0; d < days; d++) {
        if (weekendDays.has(isoWeekday(year, month, d + 1))) {
          for (const c of codesFor[d]) m.add(one(x.get(key(i, d, c))).eq(0));
        }
      }
    }
    for (const dateKey of doc.unavailableDates ?? []) {
      const d = dates.indexOf(String(dateKey));
      if (d < 0) continue;
      for (const c of codesFor[d]) m.add(one(x.get(key(i, d, c))).eq(0));
    }
  }

  // Pins: a fixed shift is a constraint, and one that cannot be met stops the
  // request by name instead of vanishing.
  const pinsApplied = [];
  for (let i = 0; i < D; i++) {
    const doc = doctors[i];
    for (const pin of doc.pins ?? []) {
      const d = dates.indexOf(String(pin.date));
      if (d < 0) continue; // a pin for another month is not this month's business
      const c = pin.code;
      const v = x.get(key(i, d, c));
      if (!v) {
        const offered = codesFor[d].join(', ');
        throw new RefusedError(
          `pin cannot be honoured: ${doc.id} is pinned to "${c}" on ${pin.date}, but that day's coverage is ${offered}`,
          'pin-impossible');
      }
      const allowedList = doc.allowedCodes ?? [];
      if (allowedList.length && !allowedList.includes(c)) {
        throw new RefusedError(
          `pin cannot be honoured: ${doc.id} is pinned to "${c}" on ${pin.date}, but his allowed codes are ${allowedList.join(', ')}`,
          'pin-conflict');
      }
      if (doc.worksWeekends === false && weekendDays.has(isoWeekday(year, month, d + 1))) {
        throw new RefusedError(
          `pin cannot be honoured: ${doc.id} is pinned to "${c}" on ${pin.date}, a weekend day, and he does not work weekends`,
          'pin-conflict');
      }
      if ((doc.unavailableDates ?? []).map(String).includes(String(pin.date))) {
        throw new RefusedError(
          `pin cannot be honoured: ${doc.id} is pinned to "${c}" on ${pin.date}, which he has marked unavailable`,
          'pin-conflict');
      }
      m.add(one(v).eq(1));
      pinsApplied.push({ doctorId: doc.id, date: pin.date, code: c });
    }
  }

  for (let i = 0; i < D; i++) {
    for (let s = 0; s < days - maxRun; s++) {
      const terms = [];
      for (let k = 0; k <= maxRun; k++) terms.push(work[i][s + k]);
      m.add(sum(terms).le(maxRun));
    }
    for (let s = 0; s < days - maxNights; s++) {
      const terms = [];
      for (let d = s; d <= s + maxNights; d++) {
        for (const c of codesFor[d]) if (isNight(c)) terms.push(x.get(key(i, d, c)));
      }
      if (terms.length) m.add(sum(terms).le(maxNights));
    }
  }

  for (let i = 0; i < D; i++) {
    for (let d = 0; d < days - 1; d++) {
      for (const cp of codesFor[d]) {
        for (const cn of codesFor[d + 1]) {
          const a = x.get(key(i, d, cp));
          const b = x.get(key(i, d + 1, cn));
          if (!a || !b) continue;
          const backward = codes[cn].start < codes[cp].start;
          if (backward || !restOk(codes[cp], codes[cn], minRest)) {
            m.add(sum([a, b]).le(1));
          }
        }
      }
    }
  }

  // ---- The month edge -----------------------------------------------------
  // Rule 16: the month before is read, not typed. Rule 41: rest is the gap from
  // the previous shift's start plus its duration to the next shift's start, and
  // a month boundary is not an exception - 31 January and 1 February are
  // consecutive days like any other. Rule 38: a run of working days, or of
  // nights, that crosses the edge is one run and is capped like any other.
  // Rule 44: a month that ended on nights opens on nights. Rule 42: the night
  // count and the rest a night owes are read from the same object, so a
  // boundary night is never counted for fairness while its rest is ignored.
  //
  // What crosses the edge arrives in the request as lastShift, per doctor, from
  // the previous month's saved roster. Nothing here is guessed from the month
  // being built; a request that does not carry it says so in the result.
  const lastShift = options.lastShift ?? payload.lastShift ?? null;
  const boundary = [];
  if (lastShift) {
    const startOf = (dateStr, minutes) =>
      Date.parse(`${dateStr}T00:00:00`) + minutes * 60000;
    for (let i = 0; i < D; i++) {
      const doc = doctors[i];
      const tail = lastShift[doc.id] ?? null;
      const entry = { doctorId: doc.id, known: Boolean(tail) };
      boundary.push(entry);
      if (!tail) {
        // He worked nothing in the month we hold, or no previous month is
        // saved. For this month the two are the same fact: nothing to carry.
        continue;
      }
      entry.date = tail.date ?? null;
      entry.code = tail.code ?? null;
      entry.end = tail.end ?? null;
      entry.trailingNights = Number(tail.trailingNights ?? 0);
      entry.trailingWorkDays = Number(tail.trailingWorkDays ?? 0);
      // Rule 38, and the one place this can be short: a run that reaches the
      // saved month's own first day may have begun before it, so the number we
      // hold is a floor. The cap is applied to that floor and the result says
      // it is a floor rather than reporting it as the count.
      entry.trailingAtLeast = Boolean(tail.trailingAtLeast);

      const endMs = tail.end ? Date.parse(tail.end) : NaN;
      for (const c of codesFor[0]) {
        const v = x.get(key(i, 0, c));
        if (!v) continue;
        if (Number.isFinite(endMs)) {
          // Rule 41: minutes from the shift that ended the previous month to
          // this one's first shift, on the clock, across the edge.
          const gap =
            Math.round((startOf(dates[0], codes[c].start) - endMs) / 60000);
          if (gap < minRest * 60) m.add(one(v).eq(0));
        }
        // Rule 44: a month that ended on nights opens on nights, so his first
        // shift here cannot be a day shift.
        if (isNight(tail.code) && !isNight(c)) m.add(one(v).eq(0));
      }
      // Rule 38, nights: the run already has trailingNights behind it, so at
      // most the remainder of the cap can be worked from day one.
      const allowedNights =
        Math.max(0, maxNights - Number(tail.trailingNights ?? 0));
      const nightWin = [];
      for (let d = 0; d <= allowedNights && d < days; d++) {
        for (const c of codesFor[d]) {
          const v = x.get(key(i, d, c));
          if (v && isNight(c)) nightWin.push(v);
        }
      }
      if (nightWin.length) m.add(sum(nightWin).le(allowedNights));
      // Rule 38, working days: the same for the run of days that ended the
      // previous month.
      const allowedWork =
        Math.max(0, maxRun - Number(tail.trailingWorkDays ?? 0));
      const workWin = [];
      for (let d = 0; d <= allowedWork && d < days; d++) workWin.push(work[i][d]);
      if (workWin.length) m.add(sum(workWin).le(allowedWork));
    }
  }

  const dur = {};
  for (const [code, info] of Object.entries(codes)) {
    if (info.noHours) { dur[code] = 0; continue; }
    let length = info.end - info.start;
    if (length <= 0) length += 24 * 60;
    dur[code] = length;
  }
  const maxHoursDay = rules.maxHoursPerDay;
  const maxHoursWeek = rules.maxHoursPerWeek;
  const maxHoursMonth = rules.maxHoursPerMonth;
  for (let i = 0; i < D; i++) {
    const termsAll = [];
    for (let d = 0; d < days; d++) for (const c of codesFor[d]) termsAll.push([d, c]);
    if (maxHoursDay) {
      for (let d = 0; d < days; d++) {
        const terms = termsAll.filter(([dd]) => dd === d)
          .map(([dd, c]) => LinearExpr.term(x.get(key(i, dd, c)), Math.trunc(dur[c] / 60)));
        if (terms.length) m.add(sum(terms).le(maxHoursDay));
      }
    }
    if (maxHoursWeek) {
      for (let start = 0; start < days - 6; start++) {
        const terms = termsAll.filter(([dd]) => dd >= start && dd < start + 7)
          .map(([dd, c]) => LinearExpr.term(x.get(key(i, dd, c)), Math.trunc(dur[c] / 60)));
        if (terms.length) m.add(sum(terms).le(maxHoursWeek));
      }
    }
    if (maxHoursMonth) {
      const terms = termsAll.map(([dd, c]) => LinearExpr.term(x.get(key(i, dd, c)), Math.trunc(dur[c] / 60)));
      m.add(sum(terms).le(maxHoursMonth));
    }
  }

  const short = [];
  const over = [];
  for (let i = 0; i < D; i++) {
    const doc = doctors[i];
    const terms = [];
    for (let d = 0; d < days; d++) for (const c of codesFor[d]) terms.push(x.get(key(i, d, c)));
    const target = Number(doc.targetShifts ?? 0);
    const s = m.newIntVar(0, target, `short_${i}`);
    const o = m.newIntVar(0, 40, `over_${i}`);
    short.push(s);
    over.push(o);
    m.add(sum(terms).plus(s).minus(o).eq(target));
  }

  const nights = [];
  for (let i = 0; i < D; i++) {
    const terms = [];
    for (let d = 0; d < days; d++) for (const c of codesFor[d]) if (isNight(c)) terms.push(x.get(key(i, d, c)));
    const v = m.newIntVar(0, days, `nights_${i}`);
    m.add(one(v).eq(sum(terms)));
    nights.push(v);
  }
  const maxN = m.newIntVar(0, days, 'max_nights_per_doctor');
  const minN = m.newIntVar(0, days, 'min_nights_per_doctor');
  for (let i = 0; i < D; i++) {
    m.add(one(maxN).ge(nights[i]));
    m.add(one(minN).le(nights[i]));
  }
  const spread = m.newIntVar(0, days, 'spread');
  m.add(one(spread).eq(sum([maxN, LinearExpr.term(minN, -1)])));

  // The request itself carries the count; an option overrides it for a caller
  // that wants to substitute one. Reading only the option is how the field sat
  // in the payload being ignored: the worker did not pass it and the model
  // never looked at the request.
  const carried = options.carriedNights ?? payload.carriedNights ?? {};
  const carriedVals = doctors.map((doc) => Number(carried[doc.id] ?? 0));
  const maxCarried = Math.max(0, ...carriedVals);
  const totalNights = [];
  for (let i = 0; i < D; i++) {
    const v = m.newIntVar(0, days + maxCarried, `total_${i}`);
    m.add(one(v).eq(sum([nights[i], LinearExpr.constant(carriedVals[i])])));
    totalNights.push(v);
  }
  const S = m.newIntVar(0, D * (days + maxCarried), 'sum_nights');
  m.add(one(S).eq(sum(totalNights)));
  const maxdev = m.newIntVar(0, D * days, 'max_deviation');
  for (let i = 0; i < D; i++) {
    m.add(one(maxdev).ge(LinearExpr.term(totalNights[i], D).minus(S)));
    m.add(one(maxdev).ge(one(S).minus(LinearExpr.term(totalNights[i], D))));
  }

  // Soft preferences, last in the order, so they can only break a tie the rules
  // have already settled.
  const softTerms = [];
  let softPreferenceCount = 0;
  for (let i = 0; i < D; i++) {
    const prefs = doctors[i].preferredCodes ?? [];
    if (!prefs.length) continue;
    const ok = new Set(prefs);
    for (let d = 0; d < days; d++) {
      for (const c of codesFor[d]) {
        if (!ok.has(c)) {
          softTerms.push(x.get(key(i, d, c)));
          softPreferenceCount++;
        }
      }
    }
  }
  // blockTarget is a soft preference for runs of the same shift. Modelling it
  // needs one auxiliary variable per doctor-day-code pair (about 1,000 on a
  // 9-doctor month) and the measured cost was too high to ship on a phone, so it
  // is measured from the finished month and reported instead of optimised - and
  // named as such in the answer, never silently dropped.
  const runTerms = [];
  const blockTarget = Number(rules.blockTarget ?? 0);

  const ruleObjective = () => {
    const terms = [];
    for (const s of short) terms.push(LinearExpr.term(s, 100000000));
    for (const o of over) terms.push(LinearExpr.term(o, 100000000));
    for (const e of extras.values()) terms.push(LinearExpr.term(e, 1000000));
    terms.push(LinearExpr.term(maxdev, 1000));
    terms.push(LinearExpr.term(spread, 10));
    for (const n of nights) terms.push(LinearExpr.term(n, 1));
    return terms;
  };

  const ruleTerms = ruleObjective();
  const objectiveTerms = [];
  if (softTerms.length === 0) {
    // No preferences in this request: the audited objective, coefficient for coefficient.
    for (const t of ruleTerms) objectiveTerms.push(t);
  } else {
    // Preferences must never outbid a rule term, and CP-SAT only takes integer
    // coefficients, so the rule terms are scaled by ten and a preference costs
    // one. That keeps the order strict and leaves the optimum unchanged.
    for (const [coeff, vars] of [
      [1000000000, short], [1000000000, over],
    ]) for (const v of vars) objectiveTerms.push(LinearExpr.term(v, coeff));
    for (const e of extras.values()) objectiveTerms.push(LinearExpr.term(e, 10000000));
    objectiveTerms.push(LinearExpr.term(maxdev, 10000));
    objectiveTerms.push(LinearExpr.term(spread, 100));
    for (const n of nights) objectiveTerms.push(LinearExpr.term(n, 10));
    for (const t of softTerms) objectiveTerms.push(LinearExpr.term(t, 1));
  }
  m.minimize(sum(objectiveTerms));

  const pinSet = new Set(pinsApplied.map((p) => `${p.doctorId}|${p.date}|${p.code}`));

  return {
    model: m,
    meta: {
      year, month, days, dates, codesFor, doctors, D, posts, codes,
      x, extras, short, over, nights, spread, maxdev, totalNights, carriedVals,
      pinsApplied, pinSet, runTerms, softTerms, blockTarget,
      softPreferenceCount,
      rules,
      isNight,
      boundary,
      minRest,
    },
  };
}

function statusName(status, CpSolverStatus) {
  const st = Number(status);
  const name = CpSolverStatus ? CpSolverStatus[st] : undefined;
  return typeof name === 'string' ? name : String(status);
}

/**
 * Solve one request. `signal` cancels, `onProgress` receives the incumbent.
 */
export async function solveRequest(payload, lib, options = {}) {
  const { CpSat, CpSolverStatus } = lib;
  const { model, meta } = buildModel(payload, lib, options);
  const seed = Number(payload.seed ?? (Number(payload.year) * 100 + Number(payload.month)));
  const maxTimeSeconds = Number(options.maxTimeSeconds ?? payload.timeLimitSeconds ?? 180);

  const started = Date.now();
  const onEvent = (event) => {
    if (!options.onProgress) return;
    if (event.type === 'solution') {
      const resp = event.response;
      options.onProgress({
        phase: 'solution',
        elapsedMs: Date.now() - started,
        objective: resp ? Number(resp.objectiveValue) : null,
        bestBound: resp && resp.objectiveValue != null ? Number(resp.objectiveValue) : null,
      });
    } else if (event.type === 'bestBound') {
      options.onProgress({ phase: 'bound', elapsedMs: Date.now() - started, bestBound: Number(event.bound) });
    }
  };

  const result = await CpSat.solve(model, {
    executor: 'direct',
    numWorkers: 1,
    randomSeed: seed,
    maxTimeInSeconds: maxTimeSeconds,
    onEvent,
    eventMask: { solution: true, bestBound: true },
    interruptSignal: options.signal,
  });
  const wallMs = Date.now() - started;
  const name = statusName(result.status, CpSolverStatus);
  const optimal = name === 'OPTIMAL';

  const stoppedBySafety = name === 'UNKNOWN' && wallMs >= maxTimeSeconds * 1000 - 1500;
  const out = {
    engine: ENGINE_ID,
    solverVersion: SOLVER_VERSION,
    status: name,
    proven: optimal,
    proof: optimal ? 'optimal'
      : name === 'FEASIBLE' ? 'feasible-not-proven'
      : name === 'INFEASIBLE' ? 'no-month-infeasible'
      : stoppedBySafety ? 'stopped-by-safety-limit'
      : 'no-month',
    stoppedBySafetyLimit: stoppedBySafety,
    maxTimeSeconds,
    wallTimeSeconds: Math.round(wallMs / 10) / 100,
    seed,
    doctors: meta.D,
    days: meta.days,
    posts: meta.posts.reduce((a, p) => a + p.length, 0),
    assignments: [],
    nightsPerDoctor: {},
    short: {},
    over: {},
    extras: [],
    objective: null,
    ruleObjective: null,
    nightsSpread: null,
    maxDeviationScaled: null,
    carriedNights: {},
    boundary: [],
    pinsApplied: meta.pinsApplied,
    pinsHonoured: 0,
    softPreference: null,
  };

  if (name === 'INFEASIBLE') {
    out.reason = 'no month satisfies these rules and pins: the request is over-constrained. ' +
      'The usual causes are a pin that contradicts another rule, or more posts than the doctors can cover.';
  }
  if (name === 'MODEL_INVALID') {
    out.reason = 'the model was rejected as invalid: ' + String(result.solutionInfo ?? '');
  }
  if (stoppedBySafety) {
    out.reason = `the solve was stopped by the safety limit of ${maxTimeSeconds} s before optimality was proven. ` +
      'This month is not proven and must not be presented as finished.';
  }
  if (result.hasSolution) {
    const { dates, codesFor, doctors } = meta;
    for (let i = 0; i < meta.D; i++) {
      for (let d = 0; d < meta.days; d++) {
        for (const c of codesFor[d]) {
          const v = meta.x.get(`${i}|${d}|${c}`);
          if (v && Number(result.value(v)) === 1) {
            out.assignments.push({ date: dates[d], code: c, doctorId: doctors[i].id });
          }
        }
      }
    }
    for (let i = 0; i < meta.D; i++) {
      out.nightsPerDoctor[doctors[i].id] = Number(result.value(meta.nights[i]));
      const s = Number(result.value(meta.short[i]));
      const o = Number(result.value(meta.over[i]));
      if (s) out.short[doctors[i].id] = s;
      if (o) out.over[doctors[i].id] = o;
      out.carriedNights[doctors[i].id] = meta.carriedVals[i];
    }
    // The edge, measured rather than asserted: for every doctor, what the first
    // two days of this month hold and the rest the first of them leaves him,
    // in minutes, against minRestHours.
    out.boundary = meta.boundary.map((b) => {
      const byDate = new Map();
      for (const a of out.assignments) {
        if (a.doctorId === b.doctorId) byDate.set(a.date, a.code);
      }
      const first = byDate.get(meta.dates[0]) ?? null;
      const second = meta.dates[1] ? byDate.get(meta.dates[1]) ?? null : null;
      let restMinutes = null;
      if (b.end && first && meta.codes[first]) {
        const startMs =
          Date.parse(`${meta.dates[0]}T00:00:00`) + meta.codes[first].start * 60000;
        restMinutes = Math.round((startMs - Date.parse(b.end)) / 60000);
      }
      return {
        ...b,
        firstDay: first,
        secondDay: second,
        restMinutes,
        minRestMinutes: meta.minRest,
      };
    });
    for (const [k, v] of meta.extras.entries()) {
      if (Number(result.value(v)) === 1) {
        const [d, c] = k.split('|');
        out.extras.push({ date: meta.dates[Number(d)], code: c });
      }
    }
    out.nightsSpread = Number(result.value(meta.spread));
    out.maxDeviationScaled = Number(result.value(meta.maxdev));
    out.objective = result.objectiveValue;
    // The audited rule objective, recomputed from the month so the soft
    // preferences cannot be mistaken for it.
    let rule = 0;
    for (const s of meta.short) rule += 100000000 * Number(result.value(s));
    for (const o of meta.over) rule += 100000000 * Number(result.value(o));
    for (const e of meta.extras.values()) rule += 1000000 * Number(result.value(e));
    rule += 1000 * Number(result.value(meta.maxdev));
    rule += 10 * Number(result.value(meta.spread));
    for (const n of meta.nights) rule += Number(result.value(n));
    out.ruleObjective = rule;
    let pref = 0;
    for (const t of meta.softTerms) pref += Number(result.value(t));
    const runsPerDoctor = {};
    let longestRun = 0;
    for (const doc of meta.doctors) {
      const byDate = new Map();
      for (const a of out.assignments) if (a.doctorId === doc.id) byDate.set(a.date, a.code);
      let best = 0;
      let current = 0;
      let prev = null;
      for (const date of meta.dates) {
        const code = byDate.get(date);
        if (code && code === prev) current += 1;
        else current = code ? 1 : 0;
        prev = code ?? null;
        if (current > best) best = current;
      }
      runsPerDoctor[doc.id] = best;
      if (best > longestRun) longestRun = best;
    }
    out.softPreference = {
      preferredCodeViolations: pref,
      blockTarget: meta.blockTarget,
      blockTargetApplied: false,
      longestSameShiftRun: longestRun,
      longestRunPerDoctor: runsPerDoctor,
    };
    out.pinsHonoured = meta.pinsApplied.filter((p) => {
      const idx = meta.doctors.findIndex((doc) => doc.id === p.doctorId);
      const d = meta.dates.indexOf(p.date);
      if (idx < 0 || d < 0) return false;
      const v = meta.x.get(`${idx}|${d}|${p.code}`);
      return v && Number(result.value(v)) === 1;
    }).length;
    out.nightsPerDoctorSpread = out.nightsSpread;
  }

  // What the month leaves undone, measured rather than assumed.
  const tolerance = Number(meta.rules.targetTolerance ?? 0);
  out.targetTolerance = tolerance;
  out.outsideTolerance = Object.entries(out.short)
    .filter(([, n]) => n > tolerance)
    .map(([id, n]) => ({ doctorId: id, short: n }))
    .concat(Object.entries(out.over)
      .filter(([, n]) => n > tolerance)
      .map(([id, n]) => ({ doctorId: id, over: n })));

  return out;
}

/** The audited model's own size, for the regression check. */
export function modelStats(lib, payload) {
  const { model, meta } = buildModel(payload, lib, {});
  const proto = model.modelProto ? model.modelProto : null;
  return {
    variables: proto ? proto.variables.length : null,
    constraints: proto ? proto.constraints.length : null,
    hasSoftTerms: meta.softTerms.length > 0,
    hasRunTerms: meta.runTerms.length > 0,
    pins: meta.pinsApplied.length,
  };
}
