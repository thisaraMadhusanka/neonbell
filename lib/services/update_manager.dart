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

import 'dart:convert';
import 'dart:io';

import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:musify/constants/version.dart';
import 'package:musify/extensions/l10n.dart';
import 'package:musify/main.dart';
import 'package:musify/services/data_manager.dart';
import 'package:musify/services/router_service.dart';
import 'package:musify/services/settings_manager.dart';
import 'package:musify/theme/neonbell_tokens.dart';
import 'package:musify/utilities/platform_utils.dart';
import 'package:musify/utilities/url_launcher.dart';
import 'package:musify/widgets/auto_format_text.dart';

/// NEONBELL's own repo — updates come from our releases only,
/// never from upstream Musify.
const String neonbellRepo = 'thisaraMadhusanka/neonbell';
const String releasesUrl =
    'https://api.github.com/repos/$neonbellRepo/releases/latest';
const String releasesPageUrl =
    'https://github.com/$neonbellRepo/releases/latest';

Future<void> checkAppUpdates() async {
  try {
    final releasesRequest = await http.get(
      Uri.parse(releasesUrl),
      headers: const {'Accept': 'application/vnd.github+json'},
    );

    if (releasesRequest.statusCode != 200) {
      logger.log(
        'Fetch NEONBELL releases returned status code '
        '${releasesRequest.statusCode}',
      );
      return;
    }

    final releasesResponse =
        json.decode(releasesRequest.body) as Map<String, dynamic>;
    final tag = (releasesResponse['tag_name'] ?? '').toString();
    final latestBuild = int.tryParse(tag.replaceFirst('build-', ''));
    if (latestBuild == null || latestBuild <= neonbellBuild) {
      return;
    }
    final latestVersion = 'build $latestBuild';
    final downloadUrl = neonbellDownloadUrl(releasesResponse);

    await showDialog(
      context: NavigationManager().context,
      builder: (BuildContext context) {
        final colorScheme = Theme.of(context).colorScheme;

        return GlassDialog(
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const GlassDialogIcon(
                icon: FluentIcons.arrow_download_24_regular,
                size: 64,
                iconSize: 32,
              ),
              const SizedBox(height: 16),
              Text(
                context.l10n!.appUpdateIsAvailable,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w600,
                  color: colorScheme.onSurface,
                ),
              ),
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: NeonBellGlass.accentFill(colorScheme, alpha: 0.35),
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(
                    color: NeonBellGlass.rimColor(colorScheme, alpha: 0.28),
                  ),
                ),
                child: Text(
                  'NEONBELL $latestVersion',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: colorScheme.onSurface,
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Container(
                constraints: BoxConstraints(
                  maxHeight: MediaQuery.sizeOf(context).height / 2.5,
                ),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: NeonBellGlass.insetFill(colorScheme),
                  borderRadius: BorderRadius.circular(NeonBellGlass.radiusRow),
                  border: Border.all(
                    color: NeonBellGlass.rimColor(colorScheme, alpha: 0.16),
                  ),
                ),
                child: SingleChildScrollView(
                  child: AutoFormatText(text: releasesResponse['body']),
                ),
              ),
            ],
          ),
          actionsAlignment: MainAxisAlignment.center,
          actions: <Widget>[
            OutlinedButton(
              onPressed: () => Navigator.pop(context),
              style: NeonBellGlass.outlinedStyle(colorScheme),
              child: Text(context.l10n!.cancel),
            ),
            FilledButton.icon(
              style: NeonBellGlass.filledStyle(colorScheme),
              onPressed: () {
                launchURL(Uri.parse(downloadUrl));
                Navigator.pop(context);
              },
              icon: const Icon(FluentIcons.arrow_download_20_regular),
              label: Text(context.l10n!.download),
            ),
          ],
        );
      },
    );
  } catch (e, stackTrace) {
    logger.log('Error in checkAppUpdates', error: e, stackTrace: stackTrace);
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
        actionsAlignment: MainAxisAlignment.center,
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
              if (!isFdroidBuild && kReleaseMode && !offlineMode.value) {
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

bool isLatestVersionHigher(String appVersion, String latestVersion) {
  final parsedAppVersion = appVersion.split('.');
  final parsedAppLatestVersion = latestVersion.split('.');
  final length = parsedAppVersion.length > parsedAppLatestVersion.length
      ? parsedAppVersion.length
      : parsedAppLatestVersion.length;
  for (var i = 0; i < length; i++) {
    final value1 = i < parsedAppVersion.length
        ? int.parse(parsedAppVersion[i])
        : 0;
    final value2 = i < parsedAppLatestVersion.length
        ? int.parse(parsedAppLatestVersion[i])
        : 0;
    if (value2 > value1) {
      return true;
    } else if (value2 < value1) {
      return false;
    }
  }

  return false;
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
