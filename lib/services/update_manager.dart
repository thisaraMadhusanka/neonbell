/*
 *     Copyright (C) 2026 Valeri Gokadze
 *
 *     Musify is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version.
 *
 *     Musify is distributed in the hope that it will be useful,
 *     but WITHOUT ANY WARRANTY; without even the implied warranty of
 *     MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 *     GNU General Public License for more details.
 *
 *     You should have received a copy of the GNU General Public License
 *     along with this program.  If not, see <https://www.gnu.org/licenses/>.
 *
 *
 *     For more information about Musify, including how to contribute,
 *     please visit: https://github.com/gokadzev/Musify
 */

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:musify/constants/version.dart';
import 'package:musify/extensions/l10n.dart';
import 'package:musify/main.dart';
import 'package:musify/services/data_manager.dart';
import 'package:musify/services/router_service.dart';
import 'package:musify/services/settings_manager.dart';
import 'package:musify/theme/neonbell_tokens.dart';
import 'package:musify/utilities/flutter_toast.dart';
import 'package:musify/utilities/platform_utils.dart';
import 'package:musify/utilities/url_launcher.dart';
import 'package:musify/widgets/mini_player.dart';
import 'package:path_provider/path_provider.dart';

/// NEONBELL's own repo — updates come from our releases only,
/// never from upstream Musify.
const String neonbellRepo = 'thisaraMadhusanka/neonbell';
const String releasesUrl =
    'https://api.github.com/repos/$neonbellRepo/releases/latest';
const String releasesPageUrl =
    'https://github.com/$neonbellRepo/releases/latest';

const _updaterChannel = MethodChannel('neonbell/updater');
const _checkThrottle = Duration(hours: 6);
const _snoozeDuration = Duration(hours: 24);

/// NEONBELL in-app update check against our own GitHub releases.
///
/// Auto (launch): throttled to once/6h, snoozed per version for 24h
/// after dismiss, silent on failure. Manual (Settings): bypasses
/// throttle/snooze and reports up-to-date / errors.
/// A newer version shows a glass snackbar toast; tapping Update
/// downloads the APK in-app with progress and opens the Android
/// installer (desktop: opens the release asset).
Future<void> checkAppUpdates({
  bool manual = false,
  BuildContext? context,
}) async {
  try {
    final now = DateTime.now().millisecondsSinceEpoch;
    if (!manual) {
      final last = await getData('settings', 'updateLastCheckMs');
      if (last is int && now - last < _checkThrottle.inMilliseconds) return;
    }
    final res = await http
        .get(
          Uri.parse(releasesUrl),
          headers: const {'Accept': 'application/vnd.github+json'},
        )
        .timeout(const Duration(seconds: 15));
    await addOrUpdateData<int>('settings', 'updateLastCheckMs', now);
    if (res.statusCode != 200) {
      if (manual && context != null && context.mounted) {
        _toast(context, 'Update check failed (${res.statusCode})');
      }
      return;
    }
    final release = json.decode(res.body) as Map<String, dynamic>;
    final tag = (release['tag_name'] ?? '').toString();
    final latest = NeonbellVersion.tryParseTag(tag);
    if (latest == null || latest <= currentNeonbellVersion) {
      if (manual && context != null && context.mounted) {
        _toast(context, 'NEONBELL $appVersionLabel — up to date');
      }
      return;
    }
    if (!manual) {
      final snoozedVersion = await getData('settings', 'updateSnoozedVersion');
      final snoozeUntil = await getData('settings', 'updateSnoozeUntilMs');
      if (snoozedVersion == latest.identity &&
          snoozeUntil is int &&
          now < snoozeUntil) {
        return;
      }
    }
    final ctx = context ?? NavigationManager().context;
    if (!ctx.mounted) return;
    final notes = (release['body'] ?? '').toString().trim();
    final summary = notes.isEmpty
        ? ''
        : '\n${notes.split('\n').firstWhere((l) => l.trim().isNotEmpty, orElse: () => '')}';
    final messenger = ScaffoldMessenger.of(ctx);
    final controller = (messenger..hideCurrentSnackBar()).showSnackBar(
      SnackBar(
        behavior: SnackBarBehavior.floating,
        width: math.min(560, MediaQuery.sizeOf(ctx).width - 32),
        margin: EdgeInsets.only(
          bottom:
              12.0 +
              (audioHandler.mediaItem.value != null
                  ? MiniPlayer.playerHeight
                  : 0.0),
        ),
        duration: const Duration(seconds: 30),
        showCloseIcon: true,
        content: Text(
          latest.label == appVersionLabel
              ? 'A newer NEONBELL ${latest.label} update is '
                    'available$summary'
              : 'NEONBELL ${latest.label} available '
                    '(you have $appVersionLabel)$summary',
        ),
        action: SnackBarAction(
          label: 'Update',
          onPressed: () => _downloadAndInstall(ctx, release, latest),
        ),
      ),
    );
    unawaited(
      controller.closed.then((reason) async {
        if (reason != SnackBarClosedReason.action) {
          await addOrUpdateData<String>(
            'settings',
            'updateSnoozedVersion',
            latest.identity,
          );
          await addOrUpdateData<int>(
            'settings',
            'updateSnoozeUntilMs',
            DateTime.now().millisecondsSinceEpoch +
                _snoozeDuration.inMilliseconds,
          );
        }
      }),
    );
  } catch (e, stackTrace) {
    logger.log('Error in checkAppUpdates', error: e, stackTrace: stackTrace);
    if (manual && context != null && context.mounted) {
      _toast(context, 'Update check failed — check connection');
    }
  }
}

void _toast(BuildContext context, String text) {
  // Same glass toast (icon, width cap, mini-player lift) as the
  // rest of the app instead of a bare snackbar.
  showToast(context, text);
}

Future<void> _downloadAndInstall(
  BuildContext context,
  Map<String, dynamic> release,
  NeonbellVersion version,
) async {
  final url = neonbellDownloadUrl(release);
  if (!isAndroidPlatform) {
    await launchURL(Uri.parse(url));
    return;
  }
  final progress = ValueNotifier<double?>(null);
  var cancelled = false;
  if (!context.mounted) return;
  showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (dialogContext) => GlassDialog(
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const GlassDialogIcon(
            icon: FluentIcons.arrow_download_24_regular,
            size: 56,
            iconSize: 28,
          ),
          const SizedBox(height: 16),
          Text(
            'Downloading NEONBELL ${version.label}…',
            style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 16),
          ValueListenableBuilder<double?>(
            valueListenable: progress,
            builder: (_, value, __) => Column(
              children: [
                LinearProgressIndicator(
                  value: value,
                  minHeight: 6,
                  borderRadius: BorderRadius.circular(999),
                ),
                const SizedBox(height: 8),
                Text(
                  value == null ? 'Connecting…' : '${(value * 100).round()}%',
                ),
              ],
            ),
          ),
        ],
      ),
      actions: [
        OutlinedButton(
          onPressed: () {
            cancelled = true;
            Navigator.pop(dialogContext);
          },
          child: const Text('Cancel'),
        ),
      ],
    ),
  );
  try {
    final dir = await getApplicationSupportDirectory();
    final file = File('${dir.path}/NEONBELL-${version.label}.apk');
    final client = http.Client();
    try {
      final response = await client.send(http.Request('GET', Uri.parse(url)));
      if (response.statusCode != 200) {
        throw HttpException('Download failed (${response.statusCode})');
      }
      final total = response.contentLength ?? 0;
      var received = 0;
      final sink = file.openWrite();
      await for (final chunk in response.stream) {
        if (cancelled) break;
        received += chunk.length;
        sink.add(chunk);
        if (total > 0) progress.value = received / total;
      }
      await sink.close();
    } finally {
      client.close();
    }
    if (cancelled) return;
    if (context.mounted) Navigator.of(context, rootNavigator: true).pop();
    final canInstall =
        await _updaterChannel.invokeMethod<bool>('canInstall') ?? false;
    if (!canInstall) {
      if (context.mounted) {
        _toast(
          context,
          'Allow “Install unknown apps” for NEONBELL, then tap Update again',
        );
      }
      await _updaterChannel.invokeMethod<void>('openInstallSettings');
      return;
    }
    final ok =
        await _updaterChannel.invokeMethod<bool>('installApk', {
          'path': file.path,
        }) ??
        false;
    if (!ok && context.mounted) {
      _toast(context, 'Installer could not open — opening releases page');
      await launchURL(Uri.parse(releasesPageUrl));
    }
  } catch (e, stackTrace) {
    logger.log('Update download failed', error: e, stackTrace: stackTrace);
    if (!cancelled && context.mounted) {
      Navigator.of(context, rootNavigator: true).pop();
      _toast(context, 'Download failed — opening releases page');
      await launchURL(Uri.parse(releasesPageUrl));
    }
  }
}

void showUpdateCheckDialog(BuildContext context) {
  final colorScheme = Theme.of(context).colorScheme;

  showDialog(
    context: context,
    builder: (context) {
      return GlassDialog(
        icon: const GlassDialogIcon(
          icon: FluentIcons.arrow_sync_circle_24_regular,
          iconSize: 30,
        ),
        title: Text(
          context.l10n!.checkForUpdates,
          style: TextStyle(
            color: colorScheme.onSurface,
            fontWeight: FontWeight.w600,
          ),
          textAlign: TextAlign.center,
        ),
        content: Text(
          context.l10n!.enableUpdateChecksDescription,
          style: TextStyle(color: colorScheme.onSurfaceVariant),
          textAlign: TextAlign.center,
        ),
        actions: [
          OutlinedButton(
            onPressed: () {
              shouldWeCheckUpdates.value = false;
              addOrUpdateData<bool>('settings', 'shouldWeCheckUpdates', false);
              Navigator.of(context).pop();
            },
            style: NeonBellGlass.outlinedStyle(colorScheme),
            child: Text(context.l10n!.no),
          ),
          FilledButton(
            style: NeonBellGlass.filledStyle(colorScheme),
            onPressed: () {
              shouldWeCheckUpdates.value = true;
              addOrUpdateData<bool>('settings', 'shouldWeCheckUpdates', true);
              if (!isFdroidBuild && !offlineMode.value) {
                checkAppUpdates();
                isUpdateChecked = true;
              }
              Navigator.of(context).pop();
            },
            child: Text(context.l10n!.yes),
          ),
        ],
      );
    },
  );
}

/// Whether [latestVersion] (a release tag or version string, in
/// either the `v1.1.0+9` or legacy `build-8` scheme) is newer than
/// [currentVersion]. Semantic version compared first, then build.
bool isLatestVersionHigher(String currentVersion, String latestVersion) {
  final current = NeonbellVersion.tryParseTag(currentVersion);
  final latest = NeonbellVersion.tryParseTag(latestVersion);
  if (current == null || latest == null) return false;
  return latest > current;
}

Future<String> getCPUArchitecture() async {
  final info = await Process.run('uname', ['-m']);
  final cpu = info.stdout.toString().replaceAll('\n', '');

  return cpu;
}

/// Pick the right NEONBELL asset for this platform from a
/// GitHub release payload; fall back to the releases page.
String neonbellDownloadUrl(Map<String, dynamic> release) {
  final wanted = isLinuxPlatform
      ? 'NEONBELL-linux-x64.tar.gz'
      : isWindowsPlatform
      ? 'NEONBELL-windows-x64.zip'
      : 'NEONBELL-android.apk';
  final assets = release['assets'];
  if (assets is List) {
    for (final asset in assets) {
      if (asset is Map && asset['name'] == wanted) {
        final url = asset['browser_download_url'];
        if (url is String && url.isNotEmpty) return url;
      }
    }
  }
  return releasesPageUrl;
}

/// Announcements no longer come from upstream Musify; kept as a
/// no-op so existing call sites stay valid.
Future<void> fetchAnnouncementOnly() async {
  announcementURL.value = null;
}
