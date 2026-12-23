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
}
