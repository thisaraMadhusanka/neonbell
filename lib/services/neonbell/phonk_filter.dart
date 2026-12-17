/// Phonk specialization: category chips, query expansion and a light
/// relevance filter so NEONBELL stays a phonk-only app.
class PhonkCategory {
  const PhonkCategory(this.label, this.searchTerms, {this.youtubePlaylistId});

  final String label;

  /// Terms appended to API searches for this category.
  final List<String> searchTerms;

  /// Curated public YouTube playlist for this category (filled in once
  /// verified). playlistItems.list costs 1 quota unit per 50 songs, so
  /// categories page live with no local song database.
  final String? youtubePlaylistId;
}

abstract final class PhonkCategories {
  static const all = <PhonkCategory>[
    PhonkCategory('Trending', ['phonk', 'montagem']),
    PhonkCategory('Brazilian', ['brazilian phonk', 'montagem funk']),
    PhonkCategory('Drift', ['drift phonk', 'cowbell phonk']),
    PhonkCategory('Gym', ['gym phonk', 'aggressive phonk']),
    PhonkCategory('Chill', ['chill phonk', 'chill brazilian phonk']),
    PhonkCategory('Slowed', ['phonk slowed', 'super slowed phonk']),
    PhonkCategory('Hardtekk', ['hardtekk', 'slowtekk']),
    PhonkCategory('Future', ['future phonk', 'wave phonk']),
    PhonkCategory('Memphis', ['memphis phonk', 'dark phonk']),
  ];

  static const _phonkWords = [
    'phonk',
    'montagem',
    'cowbell',
    'drift',
    'funk',
    'hardtekk',
    'slowtekk',
    'memphis',
    'slowed',
    '808',
    'brazilian',
  ];

  static const _blockWords = [
    'podcast',
    'interview',
    'tutorial',
    'how to',
    'reaction',
    'live stream',
    'karaoke',
    'ringtone',
  ];

  /// Expand a user query so search stays inside phonk.
  /// "no puedo parar" -> "no puedo parar phonk" (unless already phonk-y).
  static String expandQuery(String query) {
    final q = query.trim();
    final lower = q.toLowerCase();
    if (_phonkWords.any(lower.contains)) return q;
    return '$q phonk';
  }

  /// Score 0..n; keep results scoring > 0 when filtering a mixed feed.
  /// Category playlist items are already curated, so don't filter those.
  static int phonkScore(String title, String artist) {
    final text = '${title.toLowerCase()} ${artist.toLowerCase()}';
    if (_blockWords.any(text.contains)) return -1;
    return _phonkWords.where(text.contains).length;
  }

  static bool isPhonkLike(String title, String artist) =>
      phonkScore(title, artist) > 0;
}
