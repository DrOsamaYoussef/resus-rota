import '../model/leave_flow.dart';
import '../model/model.dart';

/// What the app needs from storage, and nothing about how it is stored.
///
/// Today the only implementation is the local one, on the device, with no
/// account. An account-backed store implements the same surface and the engine
/// and the screens do not change: they ask for a department or a month and get
/// one back.
abstract class RosterStore {
  /// Every department this device or account holds, newest change last.
  List<DepartmentConfig> get departments;

  /// The department the screens are showing.
  DepartmentConfig? get activeDepartment;

  /// The department a month belongs to. Months are keyed by department and
  /// month, never by month alone, so two departments never collide.
  MonthSchedule? monthForDepartment(String departmentId, int year, int month);

  /// Every month this store holds for one department, newest first.
  ///
  /// A doctor signed in with an account is not asked which month he means: his
  /// screen opens on the latest one. A store that keeps its months somewhere
  /// else answers the same question the same way.
  List<MonthSchedule> monthsFor(String departmentId);

  MonthSchedule? previewForDepartment(String departmentId, int year, int month);

  Future<void> saveDepartment(DepartmentConfig department);

  Future<void> saveMonth(String departmentId, MonthSchedule schedule);

  /// Approval is an act by the department's own head identity, never by a
  /// doctor row. A warning is never a wall: the head can approve anyway, but an
  /// override without a written reason does not happen, and a department with
  /// no head identity is asked for one instead of borrowing a name.
  Future<ApprovalOutcome> approveMonth(
      String departmentId, MonthSchedule schedule,
      {String overrideReason = ''});

  Future<void> revertToDraft(String departmentId, MonthSchedule schedule);

  Future<void> markExported(String departmentId, MonthSchedule schedule);

  void setPreview(MonthSchedule schedule);

  void clearPreview();
}

/// One thing on screen that an approval must not pass silently: a rule breach,
/// a reported ceiling, or a short day. It carries the values, not a finished
/// sentence, so the screen can say it in the head's own language.
class ApprovalWarning {
  final int? rule;
  final String? doctor;
  final String? date;
  final String detail;
  final String? key;
  final Map<String, String> args;
  const ApprovalWarning(this.detail,
      {this.rule, this.doctor, this.date, this.key, this.args = const {}});
}

/// What an accepted leave did to the table. Leave is the doctor's own record,
/// but a day already worked cannot be turned into leave: those days stay as
/// they are, and the head is told how many of them there were instead of the
/// app quietly reporting its own arrangement as a rule breach.
class LeaveAnswer {
  /// Days the leave now covers.
  final int moved;

  /// Days of the range that had already passed and stay as worked.
  final int past;

  /// The range the doctor asked for, so the answer can name it.
  final String from;
  final String to;

  /// Rule 73 items 3 and 6: what the leave did to the months it covers. Null
  /// when the answer applied no leave at all (a refusal, a return).
  final LeaveEntry? entry;

  const LeaveAnswer({
    required this.moved,
    required this.past,
    required this.from,
    required this.to,
    this.entry,
  });

  bool get allPast => moved == 0;
}

/// What an approval attempt did.
class ApprovalOutcome {
  /// True when the month is now approved and locked.
  final bool approved;

  /// True when the department has no head identity yet: the app asks for it and
  /// approves under it, rather than naming a doctor.
  final bool needsHeadIdentity;

  /// What is on screen that needs a written reason first.
  final List<ApprovalWarning> warnings;

  const ApprovalOutcome.approved()
      : approved = true,
        needsHeadIdentity = false,
        warnings = const [];

  const ApprovalOutcome.needsHead()
      : approved = false,
        needsHeadIdentity = true,
        warnings = const [];

  const ApprovalOutcome.refused(this.warnings)
      : approved = false,
        needsHeadIdentity = false;
}
