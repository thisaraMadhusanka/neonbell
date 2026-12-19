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

  test('client order is Musify original visionOs then android', () {
    final names = fallbackClients
        .map((c) => c.payload['context']?['client']?['clientName'])
        .toList();
    expect(names, ['VISIONOS', 'ANDROID']);
  });

  group('isYoutubeBotCheckError', () {
    test('detects sign-in bot check, not empty manifest', () {
      final e = VideoUnplayableException.unplayable(
        VideoId('Jfyy3XcdxkM'),
        reason: "Sign in to confirm you're not a bot",
      );
      expect(isYoutubeBotCheckError(e), isTrue);
      expect(isYoutubeEmptyManifestError(e), isFalse);
    });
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

  test('cooldown does not block Musify original channel', () {
    noteYoutubeForbidden();
    expect(youtubeRateLimitCooldownActive, isTrue);
    expect(manifestCooldownBlocks(viaProxy: false), isFalse);
  });
}
