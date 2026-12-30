/// The phone's own engine, from the app's side: the request it is given and the
/// month it hands back.
///
/// The solve itself runs in a WebView (`device_host_io.dart`) against the
/// bundle in `assets/solver/`. Nothing in this file touches a plugin or a
/// platform channel, so the request and the mapping can be tested without a
/// phone.
library;

import 'dart:convert';

import '../model/model.dart';
import 'ledger.dart';

import 'month_engine.dart';

/// The engine the phone's bundle was built from.
///
/// The model in `assets/solver/rota_model.js` says in its own header that it is
/// a port of `cpsat_engine.py at 821c8d8`. That is the identity this build can
/// prove, and it is the one the route compares with the server's. Until the
/// device model is generated from the engine instead of hand-ported, this
/// constant is the whole proof - so it is written once, here, next to the engine
/// it describes, and a build that changes the model must change it.
const String kDeviceEngineSha = '821c8d8';

/// The request the page's own model understands.
///
/// Two things the app stores in its own shape have to be said in the model's:
///
///  * leave is a range per doctor, and the model reads a flat list of dates, so
///    the range is written out day by day inside this month. A doctor on leave
///    is not given a shift on the phone for the same reason he is not given one
///    on the server;
///  * the days already worked are not the head's pins, and the model has no
///    "frozen" idea - but a pin is a hard constraint, so a worked day becomes a
///    pin. A month rebuilt mid-flight therefore keeps the days that passed,
///    which is rule 27, on the phone exactly as on the server.
///
/// The logo is dropped: it is a data URI that can run to megabytes, it means
/// nothing to a solver, and it would otherwise be copied into the page as part
/// of the request.
Map<String, dynamic> deviceSolveRequest(
  DepartmentConfig config,
  int year,
  int month, {
  MonthSchedule? existing,
  MonthSchedule? previousMonth,
  DateTime? frozenUntil,
  YearLedger? ledger,
}) {
  final base = config.toJson()..remove('logoDataUri');
  // A deep copy: the lists inside toJson() are the department's own, and the
  // dates and pins below are added to a copy, never to the settings themselves.
  final payload = jsonDecode(jsonEncode(base)) as Map<String, dynamic>;
  final doctors = (payload['doctors'] as List).cast<Map<String, dynamic>>();
  final byId = <String, Map<String, dynamic>>{
    for (final row in doctors) row['id'] as String: row,
  };

  for (final doctor in config.doctors) {
    final row = byId[doctor.id];
    if (row == null) continue;
    final dates = <String>{
      for (final d in (row['unavailableDates'] as List? ?? const []))
        d.toString(),
    };
    for (final range in doctor.leave) {
      for (final day in range.dates) {
        if (_inMonth(day, year, month)) dates.add(day);
      }
    }
    final sorted = dates.toList()..sort();
    row['unavailableDates'] = sorted;
  }

  if (existing != null && frozenUntil != null) {
    final stop = DateTime(frozenUntil.year, frozenUntil.month, frozenUntil.day);
    for (final entry in existing.days.entries) {
      final parsed = DateTime.tryParse(entry.key);
      if (parsed == null || !parsed.isBefore(stop)) continue;
      for (final slot in entry.value) {
        final id = slot.doctorId;
        if (id == null) continue;
        // A doctor who has left is still drawn in the month but is not part of
        // this department's request; his day cannot be pinned.
        final row = byId[id];
        if (row == null) continue;
        final pins = <Map<String, dynamic>>[
          for (final p in (row['pins'] as List? ?? const []))
            (p as Map).cast<String, dynamic>(),
        ];
        final already = pins.any(
            (p) => p['date'] == entry.key && p['code'] == slot.code);
        if (already) continue;
        pins.add({'date': entry.key, 'code': slot.code});
        row['pins'] = pins;
      }
    }
  }

  return {
    'config': payload,
    'year': year,
    'month': month,
    'seed': year * 100 + month,
    if (ledger != null)
      // Rule 16: the nights a doctor carried out of the months before this one,
      // so the phone's month links to them the way the server's does.
      'carriedNights': {
        for (final doctor in config.doctors)
          doctor.id: ledger.of(doctor.id).nights,
      },
    // Rule 16 and rule 41: the last shift each doctor worked before this month.
    // The count above says how many nights he carries; it cannot say he worked
    // the last night of the previous month, and that is what a rest check
    // across the edge needs. The phone and the server are handed the same
    // object, built by the same function, so they cannot disagree about it.
    'lastShift': lastShiftPayload(config, previousMonth),
  };
}

bool _inMonth(String dateKey, int year, int month) {
  final parsed = DateTime.tryParse(dateKey);
  return parsed != null && parsed.year == year && parsed.month == month;
}

/// The month the phone produced, in the app's own shape.
///
/// The answer is read by the same function that reads the server's, so a month
/// built on the phone and a month built on the server cannot drift apart in how
/// the app understands them. Two things are added:
///
///  * the path is written into [MonthSchedule.solverVersion] as
///    `device:<engine version>`, so the screen can say where a month came from
///    without a new field on the record - and the version that made it is not
///    lost;
///  * a month whose optimality was not proven is marked provisional. A feasible
///    month is a real month and it keeps its grid, but the app does not present
///    it as the best one the rules allow, which is what `provisional` already
///    means everywhere else.
MonthSchedule deviceSchedule(
  DepartmentConfig config,
  int year,
  int month,
  Map<String, dynamic> result,
) {
  final made = scheduleFromServer(config, year, month, result);
  final raw = (result['solverVersion'] as String?)?.trim() ?? '';
  return made.copyWith(
    solverVersion: 'device:${raw.isEmpty ? 'cp-sat-wasm' : raw}',
    // Rule 51 reads the same two ways: `proven`, or a solve the solver reports
    // as OPTIMAL. A FEASIBLE month stays provisional, because it is real but
    // nobody proved it is the best.
    provisional: result['proven'] != true && result['status'] != 'OPTIMAL',
  );
}
