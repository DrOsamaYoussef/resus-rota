import '../model/model.dart';
import '../store/roster_store.dart';
import 'auth_api.dart';

/// The row in the table that a signed-in account owns.
///
/// One question, answered in one place, because two answers to "which doctor is
/// this" is two screens disagreeing about who is looking at them.
///
/// The account's own [AccountIdentity.doctorId] wins when the service sent one:
/// it is the row id, it survives a name change and an email change, and it is
/// the only one of the two that cannot be typed wrong by a person. The email on
/// the row is the fallback, for a department whose head wrote the email before
/// the account existed. The name is never used: two doctors can share one, and
/// a screen that picks the first is a screen that can show a colleague's month.
Doctor? rowForAccount(DepartmentConfig config, AccountIdentity identity) {
  final id = identity.doctorId ?? '';
  if (id.isNotEmpty) {
    for (final doctor in config.doctors) {
      if (doctor.id == id) return doctor;
    }
    // The service named a row this department does not hold. Falling through to
    // the email would be guessing that the two agree; they do not, and the
    // honest answer is that there is no row.
    return null;
  }
  final email = _normalise(identity.email);
  if (email.isEmpty) return null;
  final matches = [
    for (final doctor in config.doctors)
      if (_normalise(doctor.accountEmail) == email) doctor,
  ];
  // Two rows claiming one account is a department's mistake, not something to
  // resolve by taking the first: either could be him.
  return matches.length == 1 ? matches.single : null;
}

/// The department an account belongs to.
DepartmentConfig? departmentForAccount(
    List<DepartmentConfig> departments, AccountIdentity identity) {
  final id = identity.departmentId ?? '';
  if (id.isNotEmpty) {
    for (final department in departments) {
      if (department.id == id) return department;
    }
    return null;
  }
  // No department named by the service: only a device that holds exactly one
  // department can say which one he means.
  return departments.length == 1 ? departments.single : null;
}

/// A doctor's month: the department it belongs to, the month itself, and the
/// row that is his.
class DoctorMonth {
  final DepartmentConfig config;
  final MonthSchedule schedule;
  final String doctorId;

  const DoctorMonth(
      {required this.config, required this.schedule, required this.doctorId});
}

/// Where a signed-in doctor's month comes from.
///
/// The screen asks this and nothing else, so a store that keeps its months on
/// the device and a store that keeps them on the service are one seam: the
/// account-backed store is another implementation of [RosterStore], and nothing
/// above this line changes when it arrives.
/// What the doctor's screen asks for a month. Two implementations: the store on
/// the device, and the accounts service. The screen takes this, not a concrete
/// class, so which one answers is a wiring decision in app.dart.
abstract class DoctorMonthSource {
  Future<DoctorMonth?> forAccount(AccountIdentity identity);
  Future<bool> pendingFor(AccountIdentity identity);
}

class DoctorMonthLookup implements DoctorMonthSource {
  final RosterStore store;
  const DoctorMonthLookup(this.store);

  /// The month this account may read: the newest one the department has
  /// **approved**.
  ///
  /// It is deliberately not the newest month there is. A month the head has not
  /// signed off is a draft: a doctor who opens it plans leave, swaps and travel
  /// against a grid that can still change, and nothing on the screen would have
  /// told him. A draft month is not shown as a roster at all; [pendingFor]
  /// reports that it exists, and the screen says it is not approved yet.
  @override
  Future<DoctorMonth?> forAccount(AccountIdentity identity) async {
    final found = _find(identity);
    if (found == null) return null;
    final approved = found.months
        .where((m) => m.state == MonthState.approved)
        .toList();
    if (approved.isEmpty) return null;
    approved.sort(_newestFirst);
    return DoctorMonth(
        config: found.department,
        schedule: approved.first,
        doctorId: found.doctor.id);
  }

  /// True when the account has a row, the department has months, and none of
  /// them is approved - the one case the screen words as "not approved yet".
  @override
  Future<bool> pendingFor(AccountIdentity identity) async {
    final found = _find(identity);
    if (found == null || found.months.isEmpty) return false;
    return !found.months.any((m) => m.state == MonthState.approved);
  }

  _DoctorLookup? _find(AccountIdentity identity) {
    final department = departmentForAccount(store.departments, identity);
    if (department == null) return null;
    final doctor = rowForAccount(department, identity);
    if (doctor == null) return null;
    final months = store.monthsFor(department.id);
    if (months.isEmpty) return null;
    return _DoctorLookup(department, doctor, months);
  }
}

String _normalise(String value) => value.trim().toLowerCase();

class _DoctorLookup {
  final DepartmentConfig department;
  final Doctor doctor;
  final List<MonthSchedule> months;
  const _DoctorLookup(this.department, this.doctor, this.months);
}

/// Newest first: a doctor opening his account is looking at the month the
/// department is working on, not at last March.
int _newestFirst(MonthSchedule a, MonthSchedule b) =>
    b.year != a.year ? b.year.compareTo(a.year) : b.month.compareTo(a.month);
