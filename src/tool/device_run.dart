import 'dart:convert';
import 'dart:io';
import 'package:resus_rota/src/engine/generator.dart';
import 'package:resus_rota/src/model/model.dart';

void main() {
  final config = DepartmentConfig.fromJson(
      jsonDecode(File('/tmp/nine.json').readAsStringSync())
          as Map<String, dynamic>);
  final sw = Stopwatch()..start();
  final month = RosterEngine(config, seed: 202701).generate(2027, 1);
  sw.stop();
  final out = {
    'engine': 'device-greedy',
    'ms': sw.elapsedMilliseconds,
    'days': {
      for (final e in month.days.entries)
        e.key: [
          for (final s in e.value) {'code': s.code, 'doctorId': s.doctorId}
        ]
    },
    'report': {
      'capacity': month.report.capacity,
      'requirement': month.report.requirement,
      'filled': month.report.filled,
      'required': month.report.required,
    },
  };
  File('/tmp/device.json').writeAsStringSync(jsonEncode(out));
  print('device ms ${sw.elapsedMilliseconds} filled ${month.report.filled}/${month.report.required}');
}
