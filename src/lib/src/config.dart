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

  static bool get hasServer => engineUrl.isNotEmpty;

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
