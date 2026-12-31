import 'package:flutter/foundation.dart' show visibleForTesting;

/// One place for the generation service's address.
///
/// The host is a decision that belongs to the owner, so it is configuration, not
/// code: pass it at build time with
///   --dart-define=ENGINE_URL=https://engine.example/generate
/// and the app talks to that service. With no address set the app uses the
/// offline fallback and says the month is provisional.
class AppConfig {
  static const String engineUrl =
      String.fromEnvironment('ENGINE_URL', defaultValue: '');

  /// A seam for the suite, not a setting: `flutter test` runs without the
  /// dart-defines a release build carries, so a widget test that has to reach
  /// the server path - the three ways a wait ends - could never get there and
  /// measured the offline path while claiming to measure the server's. Null in
  /// production, where the build's own define answers.
  @visibleForTesting
  static bool? hasServerOverride;

  static bool get hasServer => hasServerOverride ?? engineUrl.isNotEmpty;

  /// The accounts service's address, the same way: configuration, not code.
  ///
  ///   --dart-define=ACCOUNTS_URL=https://accounts.example
  ///
  /// With no address the accounts section says so in one line instead of
  /// sending a request to nowhere.
  static const String accountsUrl =
      String.fromEnvironment('ACCOUNTS_URL', defaultValue: '');

  static bool get hasAccounts => accountsUrl.isNotEmpty;
}
