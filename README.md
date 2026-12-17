<div align="center">

# 🔔 NEONBELL

**Phonk only. Cowbell loud.**

A neon phonk music player for Android, Windows and Linux.

[![License: GPL v3](https://img.shields.io/badge/License-GPLv3-blue.svg)](LICENSE)
[![Release](https://img.shields.io/github/v/release/thisaraMadhusanka/neonbell?color=FF3FD0)](https://github.com/thisaraMadhusanka/neonbell/releases)

</div>

---

## What is NEONBELL?

NEONBELL is a phonk-specialised music player. The home screen is built
around phonk categories — Trending, Brazilian, Drift, Gym, Chill, Slowed,
Hardtekk, Future and Memphis — with live song feeds, no song database to
maintain. A **Phonk Only** toggle in Settings switches between phonk-only
mode and all-songs mode (suggested playlists, recommendations and normal
search). Favourites live right on the home screen.

The interface is a liquid-glass neon design whose colour follows the
artwork of the song that is playing.

## Features

- 🎧 Phonk category home with live feeds (Deezer catalog, official APIs)
- 🔀 **Phonk Only** toggle — phonk-only or all songs, switch instantly
- ❤️ Favourites section on the home screen
- 🫧 Liquid-glass UI, floating glass navigation, glass mini player
- 🎨 Dynamic colour — the whole app takes the playing song's artwork colour
- 🌊 Animated neon gradient background, per-song colour shift
- 🔍 Phonk-scoped search (normal search when Phonk Only is off)
- 📱 Android · 🪟 Windows · 🐧 Linux from one Flutter codebase
- 💾 Local favourites, playlists and history (Hive)

## Download

Grab the latest build from
[**Releases**](https://github.com/thisaraMadhusanka/neonbell/releases):
`NEONBELL-android.apk`, `NEONBELL-windows-x64.zip` or
`NEONBELL-linux-x64.tar.gz`. Every push to `master` builds and publishes
a new release automatically.

## Build from source

```bash
flutter pub get
flutter run                 # phone / desktop
flutter build apk --debug --flavor github
flutter build windows --release
flutter build linux --release
```

Optional: a YouTube Data API key can be supplied at build time with
`--dart-define=YOUTUBE_API_KEY=...` (never commit a key).

## Credits & licence

NEONBELL is a fork of [**Musify**](https://github.com/gokadzev/Musify)
by Valeri Gokadze, specialised for phonk with a new identity, home,
search scoping and glass UI. Huge thanks to the Musify project.

Licensed under the **GNU General Public License v3.0** — see
[LICENSE](LICENSE). NEONBELL is not affiliated with Musify.
