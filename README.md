<div align="center">

<img src="docs/icon.png" width="120" alt="NEONBELL icon" />

# NEONBELL

**Phonk only. Cowbell loud.**

A neon phonk music player for Android, Windows and Linux — liquid-glass
UI whose colour follows the song that is playing.

[![License: GPL v3](https://img.shields.io/badge/License-GPLv3-blue.svg)](LICENSE)
[![Release](https://img.shields.io/github/v/release/thisaraMadhusanka/neonbell?color=FF2A5F)](https://github.com/thisaraMadhusanka/neonbell/releases)
[![Stars](https://img.shields.io/github/stars/thisaraMadhusanka/neonbell?color=FF3FD0)](https://github.com/thisaraMadhusanka/neonbell/stargazers)
[![Downloads](https://img.shields.io/github/downloads/thisaraMadhusanka/neonbell/total?color=3B5BFF)](https://github.com/thisaraMadhusanka/neonbell/releases)
![Platforms](https://img.shields.io/badge/platforms-Android%20%7C%20Windows%20%7C%20Linux-07060B)

**Current version: v1.2.0**

[Download](#download) · [Features](#features) · [Screenshots](#screenshots) · [Build from source](#build-from-source) · [Support](#support)

</div>

---

## Screenshots

<table align="center">
  <tr>
    <td align="center"><img src="docs/screenshots/home.jpg" width="300" alt="NEONBELL home" /><br /><sub><b>Home</b> — suggested playlists &amp; recommendations for your country</sub></td>
    <td align="center"><img src="docs/screenshots/now-playing.jpg" width="520" alt="NEONBELL now playing" /><br /><sub><b>Now playing</b> — artwork colour drives the whole glass UI</sub></td>
  </tr>
</table>

## What is NEONBELL?

NEONBELL is a phonk-specialised music player. The home screen is built
around phonk categories — Trending, Brazilian, Drift, Gym, Chill,
Slowed, Hardtekk, Future and Memphis — with live song feeds and no song
database to maintain. Turn **Phonk Only** off in Settings and the same
home becomes an all-songs player whose suggested playlists and
recommendations follow the trending chart of your country (detected
from your IP, or picked manually in Settings).

The whole interface is liquid glass over a neon background image whose
colour is taken from the playing song's artwork, and the background
light pulses with the beat.

## Features

- 🎧 **Phonk category home** with live feeds — full catalog, no song-name database
- 🔀 **Phonk Only toggle** — phonk-only or all songs, switches instantly
- 🌍 **Country trending** (Phonk Only off) — suggested playlists + recommendations from your country's chart, IP-detected or manually selected
- ❤️ **Favourites on home**, local playlists, history and offline songs
- 🫧 **Liquid-glass UI everywhere** — dialogs, sheets, settings, icons, floating glass navigation and mini player
- 🎨 **Dynamic colour** — theme, background and accent follow the cover art; or pin your own accent colour
- 🔔 **Beat light sensor** — background glow follows the real beat (Android visualizer; simulated fallback), no spectrum bars
- 🎚️ **Equalizer** on Android and desktop, synced lyrics, sleep timer, queue
- 🔄 **In-app updates** — new releases arrive as an update toast; tap to download and install
- 🔍 Phonk-scoped search (normal search when Phonk Only is off)
- 📱 Android · 🪟 Windows (custom glass title bar) · 🐧 Linux — one Flutter codebase

## Download

Grab **v1.2.0** from
[**Releases**](https://github.com/thisaraMadhusanka/neonbell/releases):

| Platform | File |
|---|---|
| Android | `NEONBELL-android.apk` (+ `.sha256` checksum) |
| Windows | `NEONBELL-windows-setup.exe` — installer (Desktop + Start Menu shortcuts, uninstall from Installed apps, no admin needed) · or `NEONBELL-windows-x64.zip` portable — unzip, run `NEONBELL.exe` |
| Linux | `NEONBELL-linux-x64.tar.gz` — extract, run `./NEONBELL` (optional `install-linux-desktop.sh` adds a launcher entry) |

> **Android install warning?** NEONBELL is distributed outside the Play
> Store, so Play Protect may warn about an unknown developer — that is
> about distribution, not malware. Verify the APK against the published
> `.sha256`, then use *More details → Install anyway*. Details and the
> signing roadmap: [docs/SECURITY.md](docs/SECURITY.md).

## Build from source

```bash
flutter pub get
flutter run                                   # phone / desktop
flutter build apk --release --flavor github   # Android
flutter build windows --release
flutter build linux --release
```

Optional: a YouTube Data API key can be supplied at build time with
`--dart-define=YOUTUBE_API_KEY=<key>` (never commit a key). Release
signing reads `android/key.properties` / `android/app/key.jks` locally
or `KEYSTORE_*` environment variables in CI, and falls back to the
debug key when neither exists — see [docs/SECURITY.md](docs/SECURITY.md).

## Support

NEONBELL is free and open source. If it made your drive louder:

- ⭐ **Star this repo** and share it with a phonk fan — it genuinely helps
- ☕ **Buy me a coffee:** https://www.buymeacoffee.com/thisaramadhusanka

## Credits & licence

NEONBELL is a fork of [**Musify**](https://github.com/gokadzev/Musify)
by Valeri Gokadze, specialised for phonk with a new identity, home,
search scoping and glass UI. Huge thanks to the Musify project.

Licensed under the **GNU General Public License v3.0** — see
[LICENSE](LICENSE). NEONBELL is not affiliated with Musify.
