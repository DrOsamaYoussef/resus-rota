import 'dart:convert';

/// What a doctor sends back to the head of department, carried in a code the
/// head pastes into the review screen.
///
/// It is a message, not a change: nothing here edits a month. The head reads
/// it, and the month only moves when he accepts it. No account, no server.
class DoctorMessage {
  static const String prefix = 'RRQ1';

  /// swap | leave | objection | circumstance
  final String kind;
  final String doctorId;
  final String doctorName;
  final int year;
  final int month;

  /// The month revision he was looking at, so a request made from an old link
  /// is answered against the month it was made from.
  final int revision;

  /// The day for an objection, the first day of a leave range, or the day a
  /// swap gives up.
  final String? date;
  final String? to;

  /// A swap is two days: the one he gives up ([date]) and the one he wants.
  final String? wanted;

  /// What he suggests instead, in his own words.
  final String note;

  const DoctorMessage({
    required this.kind,
    required this.doctorId,
    required this.doctorName,
    required this.year,
    required this.month,
    this.revision = 1,
    this.date,
    this.to,
    this.wanted,
    this.note = '',
  });

  String encode() {
    final payload = jsonEncode({
      'k': kind,
      'id': doctorId,
      'n': doctorName,
      'y': year,
      'm': month,
      'rev': revision,
      if (date != null) 'd': date,
      if (to != null) 'to': to,
      if (wanted != null) 'w': wanted,
      if (note.isNotEmpty) 'x': note,
    });
    final body = base64Url.encode(utf8.encode(payload)).replaceAll('=', '');
    return '$prefix.$body.${_checksum(body)}';
  }

  static DoctorMessage decode(String code) {
    final parts = code.trim().split('.');
    if (parts.length != 3 || parts.first != prefix) {
      throw const DoctorMessageError('This is not a Resus-Rota request code.');
    }
    if (_checksum(parts[1]) != parts[2]) {
      throw const DoctorMessageError(
          'This code is incomplete or was changed on the way. Ask him to send '
          'it again.');
    }
    try {
      final padded = parts[1].padRight((parts[1].length + 3) ~/ 4 * 4, '=');
      final json = jsonDecode(utf8.decode(base64Url.decode(padded)))
          as Map<String, dynamic>;
      return DoctorMessage(
        kind: (json['k'] as String?) ?? 'objection',
        doctorId: (json['id'] as String?) ?? '',
        doctorName: (json['n'] as String?) ?? '',
        year: (json['y'] as num).toInt(),
        month: (json['m'] as num).toInt(),
        revision: (json['rev'] as num?)?.toInt() ?? 1,
        date: json['d'] as String?,
        to: json['to'] as String?,
        wanted: json['w'] as String?,
        note: (json['x'] as String?) ?? '',
      );
    } on DoctorMessageError {
      rethrow;
    } catch (_) {
      throw const DoctorMessageError('This request code could not be read.');
    }
  }

  static String _checksum(String body) {
    var hash = 0x811c9dc5;
    for (final byte in utf8.encode(body)) {
      hash ^= byte;
      hash = (hash * 0x01000193) & 0xffffffff;
    }
    return hash.toRadixString(16).padLeft(8, '0');
  }
}

class DoctorMessageError implements Exception {
  final String message;
  const DoctorMessageError(this.message);
  @override
  String toString() => message;
}
