# NEONBELL API services

Live catalog, no song database. SQLite/Hive only for favourites, user
playlists, history and search cache (TTL).

| Service | Key | Use | Playback |
|---|---|---|---|
| Deezer | none | search/autocomplete, category feeds, artwork, BPM detail | 30s preview only |
| YouTube Data v3 | free key via `--dart-define=YOUTUBE_API_KEY=` | category playlists (playlistItems, 1 unit/50), explicit search (100/day cap, phonk-scoped) | official embedded player only, no background/offline/download |
| Audius | free key for higher limits, app_name=NEONBELL | underground phonk search | full stream; download only artist-allowed tracks |

Files: neonbell_track.dart (model), phonk_filter.dart (categories +
query expansion + relevance filter), deezer_service.dart,
youtube_data_service.dart, audius_service.dart.

Status (2026-12-17 evening): UI wired in v2 (Deezer category home,
phonk-scoped search), analyze clean, pushed c0e503db; his Actions
rebuild/install/verdict pending. Deezer lists LK (Sri Lanka) as an
available region (developers.deezer.com/guidelines/countries, checked
2026-12-17), so the home feed should load from his phone; the Muse VM
itself is Akamai-blocked from api.deezer.com, so feed contents can only
be verified on-device.

TODO:
1. Verify + fill curated YouTube playlist IDs per category in phonk_filter.dart
   (web search returns 1-hour mixes, not PL… playlist IDs — needs YouTube
   playlist search + his API key to verify with playlistItems).
2. Create Madhusanka's own YouTube Data API key (Google Cloud, free) — never commit it.
