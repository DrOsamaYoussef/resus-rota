import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'build_stamp.dart';
import 'crash_store_stub.dart' if (dart.library.io) 'crash_store_io.dart';

export 'crash_store_stub.dart' if (dart.library.io) 'crash_store_io.dart'
    show crashLogPath, readCrash;

/// What killed the app, in words a person can copy.
///
/// A release build shows nothing when a fault happens: no red screen, no
/// dialog, no file. The app simply stops, and the only evidence left is that it
/// stopped. This turns that into a sentence with a build stamp and a stack, on
/// the screen and in a file, so the next fault is a message instead of a night
/// of reading code.
String crashText(Object error, StackTrace? stack, {String context = ''}) {
  final b = StringBuffer()
    ..writeln('what: ${error.runtimeType}: $error');
  if (context.isNotEmpty) b.writeln('where: $context');
  b
    ..writeln('build: ${BuildStamp.appVersion}, rules ${BuildStamp.rulesVersion}, '
        'built ${BuildStamp.builtAt}')
    ..writeln('when: ${DateTime.now().toIso8601String()}');
  if (stack != null) {
    b
      ..writeln('stack:')
      ..writeln(stack.toString());
  }
  return b.toString();
}

/// Write one fault, to the log and to the console. Never throws.
Future<void> recordCrash(Object error, StackTrace? stack,
    {String context = ''}) async {
  final text = crashText(error, stack, context: context);
  debugPrint(text);
  try {
    await writeCrash(text);
  } catch (_) {
    // a crash handler that throws is worse than none
  }
}

/// Install the three handlers a release build needs.
void installCrashHandlers() {
  FlutterError.onError = (FlutterErrorDetails details) {
    FlutterError.presentError(details);
    unawaited(recordCrash(details.exception, details.stack,
        context: details.context?.toString() ?? details.library ?? 'flutter'));
  };
  ui.PlatformDispatcher.instance.onError = (Object error, StackTrace stack) {
    unawaited(recordCrash(error, stack, context: 'platform'));
    return true;
  };
  ErrorWidget.builder = (FlutterErrorDetails details) => CrashBox(details: details);
}

/// What replaces the grey box when a widget fails to build.
class CrashBox extends StatelessWidget {
  final FlutterErrorDetails details;

  const CrashBox({super.key, required this.details});

  @override
  Widget build(BuildContext context) {
    final text = crashText(
      details.exception,
      details.stack,
      context: details.context?.toString() ?? details.library ?? '',
    );
    return Directionality(
      textDirection: TextDirection.ltr,
      child: ColoredBox(
        color: const Color(0xFFFFFFFF),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'Resus-Rota stopped on a fault',
                style: TextStyle(
                    color: Color(0xFF111111),
                    fontSize: 18,
                    fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 6),
              const Text(
                'The same text is written to crash.log in the app folder. '
                'Copy it and send it on.',
                style: TextStyle(color: Color(0xFF444444), fontSize: 12),
              ),
              const SizedBox(height: 10),
              SelectableText(
                text,
                style: const TextStyle(
                    color: Color(0xFF111111),
                    fontSize: 11,
                    fontFamily: 'monospace'),
              ),
              const SizedBox(height: 12),
              CopyCrashButton(text: text),
            ],
          ),
        ),
      ),
    );
  }
}

/// Copy without a Material ancestor, because this button is drawn where a
/// widget has already failed.
class CopyCrashButton extends StatelessWidget {
  final String text;

  const CopyCrashButton({super.key, required this.text});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: () => Clipboard.setData(ClipboardData(text: text)),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          color: const Color(0xFF1E4D3B),
          borderRadius: BorderRadius.circular(6),
        ),
        child: const Text('Copy this text',
            style: TextStyle(color: Color(0xFFFFFFFF), fontSize: 13)),
      ),
    );
  }
}
