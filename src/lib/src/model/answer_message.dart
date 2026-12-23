import 'dart:convert';

/// The head's answer, carried back to the doctor in a code.
///
/// The doctor's request travels to the head as a code; without this, the answer
/// never travels back and the doctor learns nothing unless the head tells him
/// some other way. Same shape, same checks: a damaged code is refused rather
/// than guessed at.
class AnswerMessage {
  static const String prefix = 'RRA1';

  final String requestId;
  final String doctorId;
  final String doctorName;
  final int year;
  final int month;

  /// The month revision the request was answered against.
  final int revision;
  final bool accepted;

  /// The head's own words, shown to the doctor.
  final String note;

  const AnswerMessage({
    required this.requestId,
    required this.doctorId,
    required this.doctorName,
    required this.year,
    required this.month,
    this.revision = 1,
    required this.accepted,
    this.note = '',
  });

  String encode() {
    final payload = jsonEncode({
      'r': requestId,
      'id': doctorId,
      'n': doctorName,
      'y': year,
      'm': month,
      'rev': revision,
      'a': accepted,
      if (note.isNotEmpty) 'x': note,
    });
    final body = base64Url.encode(utf8.encode(payload)).replaceAll('=', '');
    return '$prefix.$body.${_checksum(body)}';
  }

  static AnswerMessage decode(String code) {
    final parts = code.trim().split('.');
    if (parts.length != 3 || parts.first != prefix) {
      throw const AnswerError('This is not a Resus-Rota answer code.');
    }
    if (_checksum(parts[1]) != parts[2]) {
      throw const AnswerError(
          'This code is incomplete or was changed on the way. Ask the head of '
          'department to send it again.');
    }
    try {
      final padded = parts[1].padRight((parts[1].length + 3) ~/ 4 * 4, '=');
      final json = jsonDecode(utf8.decode(base64Url.decode(padded)))
          as Map<String, dynamic>;
      return AnswerMessage(
        requestId: (json['r'] as String?) ?? '',
        doctorId: (json['id'] as String?) ?? '',
        doctorName: (json['n'] as String?) ?? '',
        year: (json['y'] as num).toInt(),
        month: (json['m'] as num).toInt(),
        revision: (json['rev'] as num?)?.toInt() ?? 1,
        accepted: (json['a'] as bool?) ?? false,
        note: (json['x'] as String?) ?? '',
      );
    } on AnswerError {
      rethrow;
    } catch (_) {
      throw const AnswerError('This answer code could not be read.');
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

class AnswerError implements Exception {
  final String message;
  const AnswerError(this.message);
  @override
  String toString() => message;
}
