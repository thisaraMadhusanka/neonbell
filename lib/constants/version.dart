/// NEONBELL user-facing version (semantic versioning: MAJOR.MINOR.PATCH).
///
/// This is the only version shown to users — About page, Settings and
/// update prompts all say e.g. `NEONBELL v1.1.0`, never "build N".
/// Bump PATCH for fixes, MINOR for features, MAJOR for big changes.
///
/// The GitHub release for this version is named `NEONBELL v1.1.0` and
/// tagged `v1.1.0+<build>` (see [neonbellBuild]); the workflow reads
/// this constant, so bump it here and the release naming follows.
const appVersion = '1.2.2';

/// User-facing version label, e.g. `v1.1.0`.
const appVersionLabel = 'v$appVersion';

/// Internal build number — never shown to users as "build N".
///
/// Only used to order releases that share the same [appVersion]:
/// the updater compares semantic version first, then this number.
/// CI injects the GitHub Actions run number with
/// --dart-define=NEONBELL_BUILD=<run_number>, which is also the
/// `+<build>` part of the release tag. The default below is the
/// last shipped build, for local builds without the define.
const neonbellBuild = int.fromEnvironment('NEONBELL_BUILD', defaultValue: 8);

/// A NEONBELL release version: semantic version plus the internal
/// build number. Ordered by semantic version first, then build, so
/// `v1.1.0+9` is newer than `v1.1.0+8`, and both are newer than any
/// legacy `build-N` release (those shipped as v1.0.0).
class NeonbellVersion implements Comparable<NeonbellVersion> {
  const NeonbellVersion(this.major, this.minor, this.patch, this.build);

  final int major;
  final int minor;
  final int patch;

  /// Internal build number (Actions run number); never user-facing.
  final int build;

  /// User-facing label, e.g. `v1.1.0` — no build number.
  String get label => 'v$major.$minor.$patch';

  /// Full identity incl. build, e.g. `v1.1.0+9`; used as the
  /// snooze key so a re-release of the same version re-prompts.
  String get identity => '$label+$build';

  @override
  int compareTo(NeonbellVersion other) {
    if (major != other.major) return major.compareTo(other.major);
    if (minor != other.minor) return minor.compareTo(other.minor);
    if (patch != other.patch) return patch.compareTo(other.patch);
    return build.compareTo(other.build);
  }

  bool operator >(NeonbellVersion other) => compareTo(other) > 0;
  bool operator <(NeonbellVersion other) => compareTo(other) < 0;
  bool operator >=(NeonbellVersion other) => compareTo(other) >= 0;
  bool operator <=(NeonbellVersion other) => compareTo(other) <= 0;

  @override
  bool operator ==(Object other) =>
      other is NeonbellVersion && compareTo(other) == 0;

  @override
  int get hashCode => Object.hash(major, minor, patch, build);

  @override
  String toString() => identity;

  /// Parse a GitHub release tag. Accepts the current scheme
  /// (`v1.1.0+9`, also bare `v1.1.0` / `1.1.0`) and the legacy
  /// scheme (`build-8`, shipped as v1.0.0). Null if unrecognised.
  static NeonbellVersion? tryParseTag(String tag) {
    final trimmed = tag.trim();
    final legacy = RegExp(r'^build-(\d+)$').firstMatch(trimmed);
    if (legacy != null) {
      return NeonbellVersion(1, 0, 0, int.parse(legacy.group(1)!));
    }
    final match = RegExp(r'^v?(\d+)\.(\d+)(?:\.(\d+))?(?:\+(\d+))?$')
        .firstMatch(trimmed);
    if (match == null) return null;
    return NeonbellVersion(
      int.parse(match.group(1)!),
      int.parse(match.group(2)!),
      int.parse(match.group(3) ?? '0'),
      int.parse(match.group(4) ?? '0'),
    );
  }
}

/// The running app's version: [appVersion] + embedded [neonbellBuild].
NeonbellVersion get currentNeonbellVersion =>
    NeonbellVersion.tryParseTag('$appVersion+$neonbellBuild') ??
    const NeonbellVersion(0, 0, 0, 0);
