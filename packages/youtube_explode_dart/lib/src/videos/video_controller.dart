import 'dart:convert';

import 'package:meta/meta.dart';

import '../../youtube_explode_dart.dart';
import '../reverse_engineering/pages/watch_page.dart';
import '../reverse_engineering/player/player_response.dart';

@internal
class VideoController {
  @protected
  final YoutubeHttpClient httpClient;

  VideoController(this.httpClient);

  Future<PlayerResponse> getPlayerResponse(
      VideoId videoId, YoutubeApiClient client,
      {WatchPage? watchPage}) async {
    final payload = client.payload;
    assert(payload['context'] != null, 'client must contain a context');
    assert(payload['context']!['client'] != null,
        'client must contain a context.client');

    final userAgent = payload['context']!['client']!['userAgent'] as String?;
    final ytCfg = watchPage?.ytCfg;

    // Deep-copy context/client: payloads are const and shared
    // across requests, so writing visitorData into the spread
    // map would mutate the shared client definition.
    final payloadContext = payload['context'] as Map;
    final payloadClient = payloadContext['client'] as Map;
    final body = {
      ...payload,
      'context': {
        ...payloadContext,
        'client': {...payloadClient},
      },
      'videoId': videoId.value,
      if (ytCfg?.containsKey('STS') ?? false)
        'playbackContext': {
          'contentPlaybackContext': {
            'html5Preference': 'HTML5_PREF_WANTS',
            'signatureTimestamp': ytCfg!['STS'].toString()
          }
        }
    };
    // visitorData for EVERY client, not just IOS: it is the
    // signed-out visitor token Metrolist/InnerTune persist to
    // satisfy YouTube's bot check without login. It used to
    // arrive via a per-song watch-page fetch; that page is
    // the bot-wall surface and its failure ("Video 'x' is
    // unavailable" on a consent/bot page) blocked every song
    // before the player POST. One cached sw.js_data fetch
    // per app run replaces it. Fail-soft: no token is better
    // than no manifest attempt.
    String? visitorData;
    try {
      visitorData = await _extractVisitorData(httpClient, client)
          .timeout(const Duration(seconds: 4));
    } catch (_) {
      visitorData = null;
    }
    if (visitorData != null && visitorData.isNotEmpty) {
      body['context']!['client']!['visitorData'] = visitorData;
    }

    final content = await httpClient.postString(
      client.apiUrl,
      body: body,
      headers: {
        if (userAgent != null) 'User-Agent': userAgent,
        'X-Youtube-Client-Name': payload['context']!['client']!['clientName'],
        'X-Youtube-Client-Version':
            payload['context']!['client']!['clientVersion'],
        if (ytCfg != null)
          'X-Goog-Visitor-Id': ytCfg['INNERTUBE_CONTEXT']['client']
              ['visitorData']
        else if (visitorData != null && visitorData.isNotEmpty)
          'X-Goog-Visitor-Id': visitorData,
        'Origin': 'https://www.youtube.com',
        'Sec-Fetch-Mode': 'navigate',
        'Content-Type': 'application/json',
        if (watchPage != null) 'Cookie': watchPage.cookieString,
        ...client.headers,
      },
    );
    return PlayerResponse.parse(content);
  }

  // Static: YoutubeExplode instances are recreated (proxy
  // validation), and the token is a visitor identity, not
  // per-instance state. In-flight future dedupes the first
  // concurrent taps into one sw.js_data request.
  static String? _visitorData;
  static Future<String>? _visitorDataInFlight;

  Future<String> _extractVisitorData(
      YoutubeHttpClient http, YoutubeApiClient client) {
    if (_visitorData != null) {
      return Future.value(_visitorData!);
    }
    return _visitorDataInFlight ??= _fetchVisitorData(http, client)
        .whenComplete(() => _visitorDataInFlight = null);
  }

  Future<String> _fetchVisitorData(
      YoutubeHttpClient http, YoutubeApiClient client) async {
    var response =
        await http.getString('https://www.youtube.com/sw.js_data', headers: {
      'User-Agent': client.payload['context']['client']['userAgent'] ??
          'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) '
              'AppleWebKit/605.1.15 (KHTML, like Gecko) '
              'Version/15.5 Safari/605.1.15',
      'Content-Type': 'application/json',
    });

    if (response.startsWith(")]}'")) {
      response = response.substring(4);
    }

    final data = json.decode(response) as List<dynamic>;
    final value = data[0][2][0][0][13];

    return _visitorData = value;
  }
}
