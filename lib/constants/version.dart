/// NEONBELL version shown in About/settings.
const appVersion = '1.0.0';

/// NEONBELL release build number (GitHub release tag `build-N`).
/// Bump for each release, or inject at build time with
/// --dart-define=NEONBELL_BUILD=<run_number>.
const neonbellBuild = int.fromEnvironment('NEONBELL_BUILD', defaultValue: 4);
