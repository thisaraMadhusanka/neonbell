/// NEONBELL unified track model. Catalog data is fetched live from APIs —
/// nothing here is stored as a song database; only favourites/history/cache
/// persist locally.
enum TrackSource { deezer, youtube, audius }

class NeonBellTrack {
  const NeonBellTrack({
    required this.id,
    required this.source,
    required this.title,
    required this.artist,
    this.artworkUrl,
    this.duration,
    this.previewUrl,
    this.streamUrl,
    this.youtubeVideoId,
    this.bpm,
    this.isDownloadable = false,
    this.externalUrl,
  });

  final String id;
  final TrackSource source;
  final String title;
  final String artist;
  final String? artworkUrl;
  final Duration? duration;

  /// 30s preview (Deezer/iTunes). Fetch fresh — preview URLs expire.
  final String? previewUrl;

  /// Full stream where the source grants it (Audius streamable tracks).
  final String? streamUrl;

  /// Play full track via the official YouTube embedded player only.
  /// No background/offline playback for YouTube tracks.
  final String? youtubeVideoId;

  final double? bpm;

  /// True only where the artist/source explicitly allows download
  /// (e.g. Audius downloadable tracks). Never for YouTube/Deezer.
  final bool isDownloadable;

  final String? externalUrl;

  String get sourceKey => '${source.name}:$id';
}
