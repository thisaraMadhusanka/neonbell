import 'package:flutter_test/flutter_test.dart';
import 'package:musify/constants/clients.dart';
import 'package:youtube_explode_dart/youtube_explode_dart.dart';

void main() {
  group('isYoutubeForbiddenError', () {
    test('detects a 403 FatalFailure from the player POST', () {
      expect(
        isYoutubeForbiddenError(FatalFailureException('refused', 403)),
        isTrue,
      );
    });

    test('detects the stream-URL HEAD 403 message', () {
      expect(
        isYoutubeForbiddenError(
          YoutubeExplodeException('Video x returned 403 (stream: 251)'),
        ),
        isTrue,
      );
    });

    test('ignores other failures', () {
      expect(
        isYoutubeForbiddenError(FatalFailureException('gone', 404)),
        isFalse,
      );
      expect(
        isYoutubeForbiddenError(VideoUnavailableException('nope')),
        isFalse,
      );
    });
  });

  // Last: this starts the shared cooldown for the process.
  test('403 cooldown blocks manifest requests without network', () async {
    expect(youtubeRateLimitCooldownActive, isFalse);
    noteYoutubeForbidden();
    expect(youtubeRateLimitCooldownActive, isTrue);
    expect(
      youtubeRateLimitCooldownRemaining,
      greaterThan(const Duration(minutes: 2)),
    );
    await expectLater(
      getManifestWithFallback(
        YoutubeExplode(),
        'dQw4w9WgXcQ',
        timeout: const Duration(seconds: 1),
      ),
      throwsA(isA<RequestLimitExceededException>()),
    );
  });
}
