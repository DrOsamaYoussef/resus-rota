import 'dart:convert';

import 'model.dart';

/// A doctor's own month, carried in a link the head of department sends him.
///
/// There is no account and no server behind it: the link holds this doctor's
/// own shifts for one month, his number, and his leave, and nothing else. It
/// never carries a colleague's name, another doctor's shifts, the rules, or the
/// year's ledger, so a link that falls into the wrong hands shows one person's
/// month and no more.
class DoctorInvite {
  /// What the link is: a version marker, so an old link is refused by name
  /// rather than misread.
  static const String prefix = 'RRI1';

  final String departmentName;
  final String hospital;
  final String doctorId;
  final String doctorName;
  final String doctorRole;
  final int year;
  final int month;

  /// The month revision the doctor was shown. A request made from an old link
  /// is answered against the month it was made from, and the head sees that.
  final int revision;

  /// Whether the month he is being shown has been approved, and by whom and
  /// when. A doctor cannot tell a draft from a signed month otherwise, and his
  /// only recourse would be to ask.
  final bool approved;
  final String approvedBy;
  final String approvedAt;

  /// His own shifts: date (yyyy-MM-dd) to the codes he works that day.
  final Map<String, List<String>> days;

  /// The number the head set for him this month.
  final int target;

  /// The dates he is on leave, so his own view explains a short month the same
  /// way the head's screen does.
  final List<String> leaveDates;

  const DoctorInvite({
    required this.departmentName,
    required this.hospital,
    required this.doctorId,
    required this.doctorName,
    this.doctorRole = '',
    required this.year,
    required this.month,
    this.revision = 1,
    this.approved = false,
    this.approvedBy = '',
    this.approvedAt = '',
    required this.days,
    required this.target,
    this.leaveDates = const [],
  });

  /// This doctor's month, taken out of a whole month's schedule.
  static DoctorInvite fromSchedule(
      DepartmentConfig config, MonthSchedule schedule, String doctorId) {
    final doctor = config.doctorById(doctorId);
    final leaveDates = <String>{
      ...?doctor?.unavailableDates,
      for (final range in doctor?.leave ?? const <LeaveRange>[])
        for (var d = parseDateKey(range.from);
            !d.isAfter(parseDateKey(range.to));
            d = d.add(const Duration(days: 1)))
          dateKey(d),
    }.toList()
      ..sort();
    final onLeave = leaveDates.toSet();
    // A day he is on leave is not a day he works, whatever the stored table
    // still says: the link carries his leave separately, and a shift left in the
    // map under a leave day made his own card count days it also called leave.
    final days = <String, List<String>>{};
    for (final key in schedule.orderedDates) {
      if (onLeave.contains(key)) continue;
      final codes = <String>[];
      for (final slot in schedule.days[key]!) {
        if (slot.doctorId == doctorId) codes.add(slot.code);
      }
      if (codes.isNotEmpty) days[key] = codes;
    }
    return DoctorInvite(
      departmentName: config.name,
      hospital: config.hospital,
      doctorId: doctorId,
      doctorName: doctor?.name ?? doctorId,
      doctorRole: doctor?.role ?? '',
      year: schedule.year,
      month: schedule.month,
      revision: schedule.revision,
      approved: schedule.state == MonthState.approved,
      approvedBy: schedule.approvedBy ?? '',
      approvedAt: schedule.approvedAt ?? '',
      days: days,
      target: doctor?.targetShifts ?? 0,
      leaveDates: leaveDates,
    );
  }

  int get worked => days.values.fold(0, (sum, codes) => sum + codes.length);

  /// The link a head sends. [baseUrl] is the address the app is served from.
  String link(String baseUrl) {
    final base = baseUrl.endsWith('/') ? baseUrl : '$baseUrl/';
    return '${base}#doctor=${encode()}';
  }

  /// The token itself, which is also what a doctor can paste if he is handed
  /// the code rather than the link.
  String encode() {
    final payload = jsonEncode({
      'd': departmentName,
      'h': hospital,
      'id': doctorId,
      'n': doctorName,
      'r': doctorRole,
      'y': year,
      'm': month,
      'rev': revision,
      'ap': approved ? 1 : 0,
      if (approvedBy.isNotEmpty) 'ab': approvedBy,
      if (approvedAt.isNotEmpty) 'at': approvedAt,
      't': target,
      'l': leaveDates,
      's': days,
    });
    final body = base64Url.encode(utf8.encode(payload)).replaceAll('=', '');
    return '$prefix.$body.${_checksum(body)}';
  }

  /// Reads a token. Anything that is not a whole, undamaged token of this
  /// version is refused with a reason a person can act on - never guessed at.
  static DoctorInvite decode(String token) {
    final text = token.trim();
    final parts = text.split('.');
    if (parts.length != 3 || parts.first != prefix) {
      throw const InviteError('This is not a Resus-Rota doctor link.');
    }
    if (_checksum(parts[1]) != parts[2]) {
      throw const InviteError(
          'This link is incomplete or was changed on the way. Ask the head of '
          'department to send it again.');
    }
    try {
      final padded = parts[1].padRight((parts[1].length + 3) ~/ 4 * 4, '=');
      final json = jsonDecode(utf8.decode(base64Url.decode(padded)))
          as Map<String, dynamic>;
      return DoctorInvite(
        departmentName: (json['d'] as String?) ?? '',
        hospital: (json['h'] as String?) ?? '',
        doctorId: (json['id'] as String?) ?? '',
        doctorName: (json['n'] as String?) ?? '',
        doctorRole: (json['r'] as String?) ?? '',
        year: (json['y'] as num).toInt(),
        month: (json['m'] as num).toInt(),
        revision: (json['rev'] as num?)?.toInt() ?? 1,
        approved: (json['ap'] as num?)?.toInt() == 1,
        approvedBy: (json['ab'] as String?) ?? '',
        approvedAt: (json['at'] as String?) ?? '',
        target: (json['t'] as num?)?.toInt() ?? 0,
        leaveDates:
            ((json['l'] as List?) ?? const []).map((e) => '$e').toList(),
        days: ((json['s'] as Map?) ?? const {}).map((k, v) => MapEntry(
            '$k', (v as List).map((e) => '$e').toList())),
      );
    } on InviteError {
      rethrow;
    } catch (_) {
      throw const InviteError('This doctor link could not be read.');
    }
  }

  /// FNV-1a over the body. It catches a link broken by a chat app or a mail
  /// client; it is not a signature and is not claimed to be one.
  ///
  /// The multiply is done in [_mul32] rather than as `hash * 0x01000193`,
  /// because that expression does not mean the same thing in the two builds.
  /// On the phone the Dart VM keeps 64-bit integers and `& 0xffffffff` gives
  /// the exact low 32 bits; in the browser dart2js multiplies two JavaScript
  /// numbers, and once the product passes 2^53 the low bits are gone. The same
  /// link then carried one checksum when the head made it on his phone and a
  /// different one when the doctor opened it in a browser, and each build
  /// refused the other's links. Additions and shifts of values under 2^32 are
  /// exact in both, so the arithmetic here gives one answer everywhere.
  ///
  /// The consequence is that every link made before this change carries a
  /// checksum that is now wrong, and is refused as damaged. That is deliberate:
  /// those links were already dead in the other build, and a refusal that asks
  /// for the link again is better than a link that opens the wrong month.
  static String _checksum(String body) {
    var hash = 0x811c9dc5;
    for (final byte in utf8.encode(body)) {
      hash ^= byte;
      hash = _mul32(hash, 0x01000193);
    }
    return hash.toRadixString(16).padLeft(8, '0');
  }

  /// `a * b` over 32 bits, in steps that are exact on the VM and in the browser.
  static int _mul32(int a, int b) {
    var result = 0;
    var x = a & 0xffffffff;
    var y = b & 0xffffffff;
    while (y != 0) {
      if (y & 1 != 0) result = (result + x) & 0xffffffff;
      x = (x << 1) & 0xffffffff;
      y >>= 1;
    }
    return result & 0xffffffff;
  }
}

class InviteError implements Exception {
  final String message;
  const InviteError(this.message);
  @override
  String toString() => message;
}
