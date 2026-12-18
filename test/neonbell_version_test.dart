// NEONBELL version scheme: user-facing semantic version (v1.1.0)
// plus internal build number. Release tags are `v<semver>+<build>`;
// legacy `build-N` tags (shipped as v1.0.0) must still parse so the
// updater orders old and new releases correctly.

import 'package:flutter_test/flutter_test.dart';
import 'package:musify/constants/version.dart';

void main() {
  group('NeonbellVersion.tryParseTag', () {
    test('parses current semver+build tags', () {
      final v = NeonbellVersion.tryParseTag('v1.1.0+9');
      expect(v, const NeonbellVersion(1, 1, 0, 9));
      expect(v!.label, 'v1.1.0');
      expect(v.identity, 'v1.1.0+9');
    });

    test('parses bare semver tags with build 0', () {
      expect(
        NeonbellVersion.tryParseTag('v1.1.0'),
        const NeonbellVersion(1, 1, 0, 0),
      );
      expect(
        NeonbellVersion.tryParseTag('1.2.3'),
        const NeonbellVersion(1, 2, 3, 0),
      );
    });

    test('parses legacy build-N tags as v1.0.0+N', () {
      expect(
        NeonbellVersion.tryParseTag('build-8'),
        const NeonbellVersion(1, 0, 0, 8),
      );
    });

    test('rejects unrecognised tags', () {
      expect(NeonbellVersion.tryParseTag(''), isNull);
      expect(NeonbellVersion.tryParseTag('master'), isNull);
      expect(NeonbellVersion.tryParseTag('v1.1.0-beta'), isNull);
      expect(NeonbellVersion.tryParseTag('build-'), isNull);
    });
  });

  group('ordering: semver first, then build', () {
    NeonbellVersion tag(String t) => NeonbellVersion.tryParseTag(t)!;

    test('new semver beats legacy build tags', () {
      expect(tag('v1.1.0+9') > tag('build-8'), isTrue);
      expect(tag('build-8') < tag('v1.1.0+9'), isTrue);
    });

    test('semver wins over a higher legacy build number', () {
      expect(tag('v1.1.0+9') > tag('build-99'), isTrue);
    });

    test('build breaks ties within the same semver', () {
      expect(tag('v1.1.0+10') > tag('v1.1.0+9'), isTrue);
      expect(tag('v1.1.0+9') > tag('v1.1.0'), isTrue);
      expect(tag('v1.1.0+9') == tag('v1.1.0+9'), isTrue);
    });

    test('higher semver beats higher build of lower semver', () {
      expect(tag('v1.2.0+1') > tag('v1.1.9+99'), isTrue);
      expect(tag('v2.0.0+1') > tag('v1.9.9+99'), isTrue);
    });
  });

  test('current version is the shipped semver plus embedded build', () {
    expect(appVersionLabel, 'v$appVersion');
    expect(currentNeonbellVersion.label, appVersionLabel);
    expect(currentNeonbellVersion.build, neonbellBuild);
    // The latest legacy release must not be offered as an update.
    expect(
      NeonbellVersion.tryParseTag('build-8')! <= currentNeonbellVersion,
      isTrue,
    );
  });
}
