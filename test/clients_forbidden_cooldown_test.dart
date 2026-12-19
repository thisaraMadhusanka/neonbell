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

  group('isYoutubeEmptyManifestError', () {
    test('detects empty/unplayable manifest answers', () {
      expect(
        isYoutubeEmptyManifestError(
          VideoUnavailableException(
            'Video "x" does not contain any playable streams.',
          ),
        ),
        isTrue,
      );
      expect(
        isYoutubeEmptyManifestError(
          VideoUnplayableException.unplayable(
            VideoId('KAca7KQ9p-A'),
            reason: 'This video is unavailable',
          ),
        ),
        isTrue,
      );
    });

    test('ignores purchase, live and other failures', () {
      expect(
        isYoutubeEmptyManifestError(
          VideoRequiresPurchaseException(VideoId('KAca7KQ9p-A')),
        ),
        isFalse,
      );
      expect(
        isYoutubeEmptyManifestError(
          VideoUnplayableException.liveStream(VideoId('KAca7KQ9p-A')),
        ),
        isFalse,
      );
      expect(
        isYoutubeEmptyManifestError(FatalFailureException('refused', 403)),
        isFalse,
      );
    });
  });

  test('client order leads tokenless, broken clients removed', () {
    final names = fallbackClients
        .map((c) => c.payload['context']?['client']?['clientName'])
        .toList();
    expect(names.first, 'VISIONOS');
    expect(names, isNot(contains('ANDROID_VR')));
    expect(names, isNot(contains('ANDROID_MUSIC')));
    // Token-required clients stay last.
    expect(names.indexOf('ANDROID'), greaterThan(names.indexOf('TVHTML5')));
  });

  group('cooldownProbeAllowed', () {
    final now = DateTime(2026, 12, 19, 11, 5);
    test('user tap probes once per gap, background never', () {
      expect(
        cooldownProbeAllowed(lowPriority: false, now: now, lastProbeAt: null),
        isTrue,
      );
      expect(
        cooldownProbeAllowed(
          lowPriority: false,
          now: now,
          lastProbeAt: now.subtract(const Duration(seconds: 61)),
        ),
        isTrue,
      );
      expect(
        cooldownProbeAllowed(
          lowPriority: false,
          now: now,
          lastProbeAt: now.subtract(const Duration(seconds: 30)),
        ),
        isFalse,
      );
      expect(
        cooldownProbeAllowed(lowPriority: true, now: now, lastProbeAt: null),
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
    // Direct requests blocked, proxy validation exempt.
    expect(manifestCooldownBlocks(viaProxy: false), isTrue);
    expect(manifestCooldownBlocks(viaProxy: true), isFalse);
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
