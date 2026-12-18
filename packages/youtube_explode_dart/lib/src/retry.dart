import 'dart:async';

import 'package:logging/logging.dart';

import '../youtube_explode_dart.dart';

final _logger = Logger('YoutubeExplode.Retry');

/// Run the [function] each time an exception is thrown until the retryCount
/// is 0.
Future<T> retry<T>(
  YoutubeHttpClient? client,
  FutureOr<T> Function() function,
) async {
  var retryCount = 5;

  // ignore: literal_only_boolean_expressions
  while (true) {
    try {
      return await function();
      // ignore: avoid_catches_without_on_clauses
    } on Exception catch (e, s) {
      if (client != null && client.closed) {
        throw HttpClientClosedException();
      }
      // A 403/429 (or any fatal 4xx) will not succeed by
      // repeating the identical request 500ms later — it only
      // hammers a refusing IP and deepens the block (the
      // repeated FatalFailure player POSTs in the NEONBELL
      // log). Surface it at once so the caller can rotate
      // client / cool down. Only transient failures retry.
      if (e is FatalFailureException || e is RequestLimitExceededException) {
        rethrow;
      }
      _logger.warning('Retrying after exception: $e', e, s);
      retryCount -= getExceptionCost(e);
      if (retryCount <= 0) {
        rethrow;
      }
      await Future.delayed(const Duration(milliseconds: 500));
    }
  }
}

/// Get "retry" cost of each YoutubeExplode exception.
int getExceptionCost(Exception e) {
  if (e is RequestLimitExceededException) {
    return 2;
  }
  if (e is FatalFailureException) {
    return 3;
  }
  if (e is VideoUnplayableException) {
    return 5;
  }
  return 1;
}
