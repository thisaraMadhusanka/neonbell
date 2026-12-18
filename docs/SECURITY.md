# NEONBELL install security — why Android warns, and the fix

## Why the "harmful app" / unknown-developer warning appears

NEONBELL is sideloaded (installed from a GitHub Release APK, not the
Play Store). Play Protect weighs the signing certificate's reputation:
an app it has rarely seen, signed by an unknown key, gets a warning
even when the code is clean. Three things made NEONBELL look worse
than it is:

1. **Debug build + debug signing key.** Releases up to v1.0.0 shipped
   `flutter build apk --debug`, signed with the public Android debug
   certificate (`CN=Android Debug`) and labelled `… DEBUG`. A debug
   certificate is a known Play Protect trigger.
2. **Sensitive-looking permissions.** `RECORD_AUDIO` (beat sensor —
   visualizer FFT only, nothing recorded, runtime-requested on first
   play) and `REQUEST_INSTALL_PACKAGES` (in-app updater) are exactly
   the capabilities scanners scrutinise. Both are justified and
   documented in the manifest, but they raise the bar.
3. **No install base / reputation yet.** Reputation scales with
   distribution; a new sideloaded app starts at zero.

The warning does **not** mean malware was found. Users can verify the
download: every release publishes `NEONBELL-android.apk.sha256` —
compare it with the APK's SHA-256 before installing, then use
*More details → Install anyway*.

## What changed in code (v1.1.0)

- CI builds a **release** APK (`--release`, no DEBUG label).
- Release signing reads the real keystore from
  `android/key.properties` + `android/app/key.jks` locally, or from
  `KEYSTORE_PATH` / `KEY_ALIAS` / `KEY_PASSWORD` /
  `KEYSTORE_PASSWORD` environment variables in CI. With no keystore
  configured it falls back to the debug key so builds never break —
  but public releases should be signed with the real key.
- Permission audit: `RECORD_AUDIO` + `MODIFY_AUDIO_SETTINGS` (beat
  sensor, runtime prompt, denial = simulated beat),
  `REQUEST_INSTALL_PACKAGES` (updater only),
  `ACCESS_WIFI_STATE` + `CHANGE_WIFI_MULTICAST_STATE` (local-sync
  discovery), foreground-service/wake-lock (playback). Microphone
  hardware is declared not-required. No SMS, accessibility,
  notification-listener or contacts access.
- SHA-256 checksum published with every Android release.

## One-time keystore setup (repo owner)

Create the key **yourself** and never share the keystore file or its
passwords in chat or commit them to the repo.

```bash
keytool -genkeypair -v -keystore neonbell-release.jks \
  -alias neonbell -keyalg RSA -keysize 2048 -validity 10000
```

Then in GitHub: **Settings → Secrets and variables → Actions** add:

| Secret | Value |
|---|---|
| `KEYSTORE_BASE64` | `base64 -w0 neonbell-release.jks` output |
| `KEY_ALIAS` | `neonbell` |
| `KEY_PASSWORD` | key password you chose |
| `KEYSTORE_PASSWORD` | keystore password you chose |

Back the `.jks` up somewhere safe (not in the repo): every future
update must be signed with the same key, or Android refuses to
install it over the old version. Note the first release-signed APK
also cannot install over the old debug-signed one (different
signature, and the debug build used a `.debug` application-id
suffix) — users uninstall once, then updates flow normally.

## Longer-term routes to no warning at all

- **Google Play** (even a closed/internal track with Play App
  Signing): the only route that fully removes the sideload warning.
  Costs a one-time developer account fee and a policy review —
  `REQUEST_INSTALL_PACKAGES` and background-audio policies would need
  attention.
- **F-Droid**: free, fits the GPL licence; F-Droid builds and signs
  from source, and its client installs without the Play Protect
  sideload flow. Needs the app to build reproducibly from a tagged
  release with no proprietary dependencies.
- **Play Protect appeal**: only useful if a specific harmful-app
  classification is wrong; it does not remove the generic
  unknown-developer / scan-recommended messages.

Until then: release-signed APK + published checksum + this page is
the honest maximum for GitHub distribution.
