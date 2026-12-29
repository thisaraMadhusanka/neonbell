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

import 'package:audio_service/audio_service.dart';
import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/constants/app_constants.dart';
import 'package:musify/constants/version.dart';
import 'package:musify/extensions/l10n.dart';
import 'package:musify/main.dart';
import 'package:musify/screens/local_sync_page.dart';
import 'package:musify/screens/search_page.dart';
import 'package:musify/services/common_services.dart';
import 'package:musify/services/data_manager.dart';
import 'package:musify/services/listening_stats_service.dart';
import 'package:musify/services/local_sync_service.dart';
import 'package:musify/services/neonbell/beat_sensor.dart';
import 'package:musify/services/neonbell/country_service.dart';
import 'package:musify/services/neonbell/dynamic_color.dart';
import 'package:musify/services/neonbell/sound_lab.dart';
import 'package:musify/services/playlist_download_service.dart';
import 'package:musify/services/playlists_manager.dart';
import 'package:musify/services/router_service.dart';
import 'package:musify/services/settings_manager.dart';
import 'package:musify/services/update_manager.dart';
import 'package:musify/theme/app_colors.dart';
import 'package:musify/theme/app_themes.dart';
import 'package:musify/theme/neonbell_tokens.dart';
import 'package:musify/utilities/flutter_bottom_sheet.dart';
import 'package:musify/utilities/flutter_toast.dart';
import 'package:musify/utilities/language_utils.dart';
import 'package:musify/utilities/platform_utils.dart';
import 'package:musify/utilities/url_launcher.dart';
import 'package:musify/widgets/bottom_sheet_bar.dart';
import 'package:musify/widgets/confirmation_dialog.dart';
import 'package:musify/widgets/custom_bar.dart';
import 'package:musify/widgets/mini_player_bottom_space.dart';
import 'package:musify/widgets/neonbell_app_bar.dart';
import 'package:musify/widgets/neonbell_background.dart';
import 'package:musify/widgets/section_header.dart';
import 'package:musify/widgets/shapes/four_sided_cookie_shape.dart';

class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final primaryColor = Theme.of(context).colorScheme.primary;
    final activatedColor = Theme.of(context).colorScheme.primary
        .withValues(alpha: 0.16);
    final inactivatedColor = Colors.white.withValues(alpha: 0.08);

    final content = Column(
      children: <Widget>[
        _buildPreferencesSection(
          context,
          primaryColor,
          activatedColor,
          inactivatedColor,
        ),
        if (!offlineMode.value) _buildOnlineFeaturesSection(context),
        const LocalSyncSettingsSection(),
        _buildOthersSection(context),
        const SizedBox(height: 20),
        const MiniPlayerBottomSpace(),
      ],
    );

    return NeonBellBackground(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: neonBellAppBar(context, title: context.l10n!.settings),
        body: SingleChildScrollView(
          padding: EdgeInsets.symmetric(
            horizontal: NeonBellSpacing.contentSidePadding(
              MediaQuery.sizeOf(context).width,
            ),
          ),
          child: content,
        ),
      ),
    );
  }

  Widget _buildPreferencesSection(
    BuildContext context,
    Color primaryColor,
    Color activatedColor,
    Color inactivatedColor,
  ) {
    final isOffline = offlineMode.value;

    return Column(
      children: [
        SectionHeader(
          title: context.l10n!.preferences,
          icon: FluentIcons.options_24_filled,
        ),
        ValueListenableBuilder<bool>(
          valueListenable: phonkOnly,
          builder: (_, value, __) {
            return DynamicAccentBuilder(
              builder: (context, accent) => CustomBar(
                'Phonk Only',
                FluentIcons.music_note_2_24_filled,
                description: value
                    ? 'ON: home + search show phonk only'
                    : 'OFF: all songs — suggested, recommended, any search',
                borderRadius: commonCustomBarRadiusFirst,
                backgroundColor: Colors.white.withValues(alpha: 0.08),
                iconColor: Colors.white,
                textColor: NeonBellColors.onSurface,
                trailing: Switch(
                  inactiveTrackColor: Colors.white.withValues(alpha: 0.08),
                  inactiveThumbColor: Colors.white.withValues(alpha: 0.70),
                  trackOutlineColor: WidgetStatePropertyAll(
                    Colors.white.withValues(alpha: 0.18),
                  ),
                  value: value,
                  activeThumbColor: Colors.white,
                  activeTrackColor: accent,
                  onChanged: (value) {
                    phonkOnly.value = value;
                    addOrUpdateData<bool>('settings', 'phonkOnly', value);
                    showToast(context, context.l10n!.settingChangedMsg);
                  },
                ),
              ),
            );
          },
        ),
        // NEONBELL country trending: Auto = IP-detected country,
        // manual pick wins. Only affects Phonk OFF home
        // suggested/recommended.
        ValueListenableBuilder<String?>(
          valueListenable: CountryService.instance.effectiveCode,
          builder: (_, __, ___) {
            final service = CountryService.instance;
            final manual = service.manualCode.value;
            final name = service.effectiveName;
            return DynamicAccentBuilder(
              builder: (context, accent) => CustomBar(
                'Country',
                FluentIcons.globe_24_regular,
                description: manual != null
                    ? '${CountryService.countryName(manual)} — trending '
                          'for this country (Phonk OFF home)'
                    : name != null
                    ? 'Auto: $name (from IP) — trending for this '
                          'country (Phonk OFF home)'
                    : 'Auto: detecting from IP…',
                backgroundColor: Colors.white.withValues(alpha: 0.08),
                iconColor: Colors.white,
                textColor: NeonBellColors.onSurface,
                onTap: () => _showCountryPicker(context),
              ),
            );
          },
        ),
        DynamicAccentBuilder(
          builder: (context, accent) => CustomBar(
            'Check for updates',
            FluentIcons.arrow_sync_circle_24_regular,
            description:
                'NEONBELL $appVersionLabel — updates from '
                'our GitHub releases',
            backgroundColor: Colors.white.withValues(alpha: 0.08),
            iconColor: Colors.white,
            textColor: NeonBellColors.onSurface,
            onTap: () => checkAppUpdates(manual: true, context: context),
          ),
        ),
        CustomBar(
          context.l10n!.accentColor,
          FluentIcons.color_24_regular,
          trailing: isDesktopPlatform
              ? Container(
                  width: 26,
                  height: 26,
                  decoration: BoxDecoration(
                    color: primaryColorSetting,
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: Colors.white.withValues(alpha: 0.18),
                    ),
                  ),
                )
              : null,
          onTap: () => _showAccentColorPicker(context),
        ),
        // NEONBELL is dark-only by design; no theme-mode picker.
        CustomBar(
          context.l10n!.language,
          FluentIcons.translate_24_regular,
          onTap: () => _showLanguagePicker(context),
        ),
        CustomBar(
          context.l10n!.audioQuality,
          FluentIcons.music_note_1_24_regular,
          onTap: () => _showAudioQualityPicker(context),
        ),
        // Equalizer: Android hardware EQ + desktop mpv EQ.
        if (isAndroidPlatform || isDesktopPlatform)
          CustomBar(
            context.l10n!.equalizer,
            FluentIcons.data_histogram_24_regular,
            onTap: () => context.push('/settings/equalizer'),
          ),
        // NEONBELL Sound Lab (1-wave inspired): crossfade,
        // slowed/sped, 8D-style sway, headphone profiles.
        // Frosted-glass rows, accent follows artwork colour.
        ValueListenableBuilder<int>(
          valueListenable: crossfadeSeconds,
          builder: (_, value, __) => CustomBar(
            'Crossfade',
            FluentIcons.arrow_swap_24_regular,
            description: value == 0
                ? 'OFF: songs cut straight to the next'
                : '$value seconds fade between songs',
            backgroundColor: Colors.white.withValues(alpha: 0.08),
            iconColor: Colors.white,
            textColor: NeonBellColors.onSurface,
            onTap: () => _showSoundLabPicker<int>(
              context,
              title: 'Crossfade',
              options: crossfadeOptions,
              label: (v) => v == 0 ? 'Off' : '$v seconds',
              current: value,
              onPick: (v) {
                crossfadeSeconds.value = v;
                unawaited(addOrUpdateData<int>('settings', 'crossfadeSeconds', v));
                if (v == 0) audioHandler.restoreUserVolume();
              },
            ),
          ),
        ),
        ValueListenableBuilder<double>(
          valueListenable: playbackSpeedPreset,
          builder: (_, value, __) => CustomBar(
            'Slowed / Sped up',
            FluentIcons.timer_24_regular,
            description: speedLabel(value),
            backgroundColor: Colors.white.withValues(alpha: 0.08),
            iconColor: Colors.white,
            textColor: NeonBellColors.onSurface,
            onTap: () => _showSoundLabPicker<double>(
              context,
              title: 'Slowed / Sped up',
              options: speedPresets,
              label: speedLabel,
              current: value,
              onPick: (v) => unawaited(audioHandler.setSpeed(v)),
            ),
          ),
        ),
        ValueListenableBuilder<bool>(
          valueListenable: sway8dEnabled,
          builder: (_, value, __) => CustomBar(
            '8D sway',
            FluentIcons.speaker_2_24_regular,
            description: value
                ? 'ON: sound slowly moves around you'
                : 'OFF',
            backgroundColor: Colors.white.withValues(alpha: 0.08),
            iconColor: Colors.white,
            textColor: NeonBellColors.onSurface,
            trailing: Switch(
              inactiveTrackColor: Colors.white.withValues(alpha: 0.08),
              inactiveThumbColor: Colors.white.withValues(alpha: 0.70),
              trackOutlineColor: WidgetStatePropertyAll(
                Colors.white.withValues(alpha: 0.18),
              ),
              value: value,
              onChanged: (v) {
                sway8dEnabled.value = v;
                unawaited(addOrUpdateData<bool>('settings', 'sway8dEnabled', v));
                if (!v) audioHandler.restoreUserVolume();
              },
            ),
          ),
        ),
        ValueListenableBuilder<String>(
          valueListenable: headphoneProfile,
          builder: (_, value, __) => CustomBar(
            'Headphone profile',
            FluentIcons.headphones_24_regular,
            description: value,
            backgroundColor: Colors.white.withValues(alpha: 0.08),
            iconColor: Colors.white,
            textColor: NeonBellColors.onSurface,
            onTap: () => _showSoundLabPicker<String>(
              context,
              title: 'Headphone profile',
              options: headphoneProfiles.keys.toList(),
              label: (v) => v,
              current: value,
              onPick: (v) async {
                headphoneProfile.value = v;
                unawaited(addOrUpdateData<String>('settings', 'headphoneProfile', v));
                final gains = headphoneProfiles[v] ?? const <double>[];
                await audioHandler.setEqualizerEnabled(v != 'Flat');
                for (var i = 0; i < gains.length; i++) {
                  try {
                    await audioHandler.setEqualizerBandGain(i, gains[i]);
                  } catch (_) {
                    break; // fewer hardware bands than profile
                  }
                }
              },
            ),
          ),
        ),
        CustomBar(
          'USB DAC',
          FluentIcons.plug_connected_24_regular,
          description:
              'Plug in a USB DAC and Android routes audio to it '
              'automatically. Bit-perfect output needs a native '
              'player path, not available yet.',
          backgroundColor: Colors.white.withValues(alpha: 0.08),
          iconColor: Colors.white,
          textColor: NeonBellColors.onSurface,
          onTap: () {},
        ),
        if (themeMode == ThemeMode.dark)
          CustomBar(
            context.l10n!.pureBlackTheme,
            FluentIcons.color_background_24_regular,
            description: context.l10n!.pureBlackThemeDescription,
            trailing: Switch(
              inactiveTrackColor: Colors.white.withValues(alpha: 0.08),
              inactiveThumbColor: Colors.white.withValues(alpha: 0.70),
              trackOutlineColor: WidgetStatePropertyAll(
                Colors.white.withValues(alpha: 0.18),
              ),
              value: usePureBlackColor.value,
              onChanged: (value) => _togglePureBlack(context, value),
            ),
          ),
        // NEONBELL v6: the old 'Dynamic accent color (Android 12+)'
        // row was inert (the NEONBELL theme overrides the system
        // seed), so it now controls artwork colour instead.
        ValueListenableBuilder<bool>(
          valueListenable: artworkColorEnabled,
          builder: (_, value, __) {
            return DynamicAccentBuilder(
              builder: (context, accent) => CustomBar(
                'Artwork colour',
                FluentIcons.color_24_filled,
                description: value
                    ? 'ON: app colour follows the playing song artwork'
                    : 'OFF: your chosen accent colour below',
                backgroundColor: Colors.white.withValues(alpha: 0.08),
                iconColor: Colors.white,
                textColor: NeonBellColors.onSurface,
                trailing: Switch(
                  inactiveTrackColor: Colors.white.withValues(alpha: 0.08),
                  inactiveThumbColor: Colors.white.withValues(alpha: 0.70),
                  trackOutlineColor: WidgetStatePropertyAll(
                    Colors.white.withValues(alpha: 0.18),
                  ),
                  value: value,
                  activeThumbColor: Colors.white,
                  activeTrackColor: accent,
                  onChanged: (value) => _toggleArtworkColor(context, value),
                ),
              ),
            );
          },
        ),

        // NEONBELL v7: real beat-following light (Android
        // Visualizer). ON asks mic permission on first play;
        // denied/other platforms use the simulated beat.
        ValueListenableBuilder<bool>(
          valueListenable: BeatSensor.enabled,
          builder: (_, value, __) {
            return DynamicAccentBuilder(
              builder: (context, accent) => CustomBar(
                'Beat light sensor',
                FluentIcons.pulse_24_regular,
                description: value
                    ? 'ON: background light follows the real beat'
                    : 'OFF: static background, no beat light',
                backgroundColor: Colors.white.withValues(alpha: 0.08),
                iconColor: Colors.white,
                textColor: NeonBellColors.onSurface,
                trailing: Switch(
                  inactiveTrackColor: Colors.white.withValues(alpha: 0.08),
                  inactiveThumbColor: Colors.white.withValues(alpha: 0.70),
                  trackOutlineColor: WidgetStatePropertyAll(
                    Colors.white.withValues(alpha: 0.18),
                  ),
                  value: value,
                  activeThumbColor: Colors.white,
                  activeTrackColor: accent,
                  onChanged: BeatSensor.setEnabled,
                ),
              ),
            );
          },
        ),
        ValueListenableBuilder<bool>(
          valueListenable: showAudioQualityBadge,
          builder: (_, value, __) {
            return CustomBar(
              context.l10n!.audioQualityBadge,
              FluentIcons.badge_24_regular,
              description: context.l10n!.audioQualityBadgeDescription,
              trailing: Switch(
                inactiveTrackColor: Colors.white.withValues(alpha: 0.08),
                inactiveThumbColor: Colors.white.withValues(alpha: 0.70),
                trackOutlineColor: WidgetStatePropertyAll(
                  Colors.white.withValues(alpha: 0.18),
                ),
                value: value,
                onChanged: (value) => _toggleAudioQualityBadge(context, value),
              ),
            );
          },
        ),
        ValueListenableBuilder<bool>(
          valueListenable: syncedLyricsEnabled,
          builder: (_, value, __) {
            return CustomBar(
              context.l10n!.syncedLyrics,
              FluentIcons.text_quote_24_regular,
              description: context.l10n!.syncedLyricsDescription,
              trailing: Switch(
                inactiveTrackColor: Colors.white.withValues(alpha: 0.08),
                inactiveThumbColor: Colors.white.withValues(alpha: 0.70),
                trackOutlineColor: WidgetStatePropertyAll(
                  Colors.white.withValues(alpha: 0.18),
                ),
                value: value,
                onChanged: (value) => _toggleSyncedLyrics(context, value),
              ),
            );
          },
        ),
        ValueListenableBuilder<bool>(
          valueListenable: useProxy,
          builder: (_, value, __) {
            return CustomBar(
              context.l10n!.useProxy,
              FluentIcons.shield_24_regular,
              description: context.l10n!.useProxyDescription,
              trailing: Switch(
                inactiveTrackColor: Colors.white.withValues(alpha: 0.08),
                inactiveThumbColor: Colors.white.withValues(alpha: 0.70),
                trackOutlineColor: WidgetStatePropertyAll(
                  Colors.white.withValues(alpha: 0.18),
                ),
                value: value,
                onChanged: (value) {
                  useProxy.value = value;
                  addOrUpdateData<bool>('settings', 'useProxy', value);
                  showToast(context, context.l10n!.settingChangedMsg);
                },
              ),
            );
          },
        ),
        ValueListenableBuilder<bool>(
          valueListenable: wrappedEnabled,
          builder: (_, value, __) {
            return CustomBar(
              context.l10n!.listeningStats,
              FluentIcons.clock_24_regular,
              description: context.l10n!.listeningStatsDescription,
              trailing: Switch(
                inactiveTrackColor: Colors.white.withValues(alpha: 0.08),
                inactiveThumbColor: Colors.white.withValues(alpha: 0.70),
                trackOutlineColor: WidgetStatePropertyAll(
                  Colors.white.withValues(alpha: 0.18),
                ),
                value: value,
                onChanged: (value) => _toggleWrapped(context, value),
              ),
            );
          },
        ),
        CustomBar(
          'Weekly report',
          FluentIcons.data_histogram_24_regular,
          description: 'Listening time this week, top artists and song',
          onTap: () => context.push('/settings/weeklyReport'),
        ),
        ValueListenableBuilder<bool>(
          valueListenable: showLocalFiles,
          builder: (_, value, __) {
            return CustomBar(
              context.l10n!.localFilesToggle,
              FluentIcons.folder_24_regular,
              description: context.l10n!.localFilesToggleDescription,
              trailing: Switch(
                inactiveTrackColor: Colors.white.withValues(alpha: 0.08),
                inactiveThumbColor: Colors.white.withValues(alpha: 0.70),
                trackOutlineColor: WidgetStatePropertyAll(
                  Colors.white.withValues(alpha: 0.18),
                ),
                value: value,
                onChanged: (value) {
                  showLocalFiles.value = value;
                  addOrUpdateData<bool>('settings', 'showLocalFiles', value);
                },
              ),
            );
          },
        ),
        ValueListenableBuilder<bool>(
          valueListenable: offlineMode,
          builder: (_, value, __) {
            return CustomBar(
              context.l10n!.offlineMode,
              FluentIcons.cloud_off_24_regular,
              description: context.l10n!.offlineModeDescription,
              borderRadius: isOffline && isFdroidBuild
                  ? commonCustomBarRadiusLast
                  : BorderRadius.zero,
              trailing: Switch(
                inactiveTrackColor: Colors.white.withValues(alpha: 0.08),
                inactiveThumbColor: Colors.white.withValues(alpha: 0.70),
                trackOutlineColor: WidgetStatePropertyAll(
                  Colors.white.withValues(alpha: 0.18),
                ),
                value: value,
                onChanged: (value) => _toggleOfflineMode(context, value),
              ),
            );
          },
        ),
        if (!isFdroidBuild && isMobilePlatform)
          ValueListenableBuilder<bool?>(
            valueListenable: shouldWeCheckUpdates,
            builder: (_, value, __) {
              return CustomBar(
                context.l10n!.automaticUpdateChecks,
                FluentIcons.arrow_sync_24_regular,
                description: context.l10n!.automaticUpdateChecksDescription,
                borderRadius: offlineMode.value
                    ? commonCustomBarRadiusLast
                    : BorderRadius.zero,
                trailing: Switch(
                  inactiveTrackColor: Colors.white.withValues(alpha: 0.08),
                  inactiveThumbColor: Colors.white.withValues(alpha: 0.70),
                  trackOutlineColor: WidgetStatePropertyAll(
                    Colors.white.withValues(alpha: 0.18),
                  ),
                  value: value ?? false,
                  onChanged: (value) =>
                      _toggleAutomaticUpdateChecks(context, value),
                ),
              );
            },
          ),
      ],
    );
  }

  Widget _buildOnlineFeaturesSection(BuildContext context) {
    return Column(
      children: [
        ValueListenableBuilder<bool>(
          valueListenable: sponsorBlockSupport,
          builder: (_, value, __) {
            return CustomBar(
              'SponsorBlock',
              FluentIcons.cut_24_regular,
              description: context.l10n!.sponsorBlockDescription,
              trailing: Switch(
                inactiveTrackColor: Colors.white.withValues(alpha: 0.08),
                inactiveThumbColor: Colors.white.withValues(alpha: 0.70),
                trackOutlineColor: WidgetStatePropertyAll(
                  Colors.white.withValues(alpha: 0.18),
                ),
                value: value,
                onChanged: (value) => _toggleSponsorBlock(context, value),
              ),
            );
          },
        ),
        ValueListenableBuilder<bool>(
          valueListenable: playNextSongAutomatically,
          builder: (_, value, __) {
            return CustomBar(
              context.l10n!.automaticSongPicker,
              FluentIcons.music_note_2_play_20_regular,
              description: context.l10n!.automaticSongPickerDescription,
              trailing: Switch(
                inactiveTrackColor: Colors.white.withValues(alpha: 0.08),
                inactiveThumbColor: Colors.white.withValues(alpha: 0.70),
                trackOutlineColor: WidgetStatePropertyAll(
                  Colors.white.withValues(alpha: 0.18),
                ),
                value: value,
                onChanged: (value) {
                  _toggleAutoPlayNext(context, value);
                  showToast(context, context.l10n!.settingChangedMsg);
                },
              ),
            );
          },
        ),
        ValueListenableBuilder<bool>(
          valueListenable: externalRecommendations,
          builder: (_, value, __) {
            return CustomBar(
              context.l10n!.externalRecommendations,
              FluentIcons.channel_share_24_regular,
              description: context.l10n!.externalRecommendationsDescription,
              borderRadius: commonCustomBarRadiusLast,
              trailing: Switch(
                inactiveTrackColor: Colors.white.withValues(alpha: 0.08),
                inactiveThumbColor: Colors.white.withValues(alpha: 0.70),
                trackOutlineColor: WidgetStatePropertyAll(
                  Colors.white.withValues(alpha: 0.18),
                ),
                value: value,
                onChanged: (value) =>
                    _toggleExternalRecommendations(context, value),
              ),
            );
          },
        ),

        _buildToolsSection(context),
        _buildSponsorSection(context),
      ],
    );
  }

  Widget _buildToolsSection(BuildContext context) {
    return Column(
      children: [
        SectionHeader(
          title: context.l10n!.tools,
          icon: FluentIcons.toolbox_24_filled,
        ),
        CustomBar(
          context.l10n!.clearCache,
          FluentIcons.broom_24_regular,
          borderRadius: commonCustomBarRadiusFirst,
          onTap: () async {
            final cleared = await clearCache();
            showToast(
              context,
              cleared ? '${context.l10n!.cacheMsg}!' : context.l10n!.error,
            );
          },
        ),
        CustomBar(
          context.l10n!.clearSearchHistory,
          FluentIcons.history_24_regular,
          onTap: () => _showConfirmationDialog(
            context: context,
            confirmationMessage: context.l10n!.clearSearchHistoryQuestion,
            onSubmit: () {
              searchHistoryNotifier.value = [];
              addOrUpdateData('user', 'searchHistory', <dynamic>[]);
              showToast(context, '${context.l10n!.searchHistoryMsg}!');
            },
          ),
        ),
        CustomBar(
          context.l10n!.clearRecentlyPlayed,
          FluentIcons.receipt_play_24_regular,
          onTap: () => _showConfirmationDialog(
            context: context,
            confirmationMessage: context.l10n!.clearRecentlyPlayedQuestion,
            onSubmit: () {
              userRecentlyPlayed.value = [];
              addOrUpdateData('user', 'recentlyPlayedSongs', <dynamic>[]);
              showToast(context, '${context.l10n!.recentlyPlayedMsg}!');
            },
          ),
        ),
        CustomBar(
          context.l10n!.clearListeningStats,
          FluentIcons.clock_24_regular,
          onTap: () => _showConfirmationDialog(
            context: context,
            confirmationMessage: context.l10n!.clearListeningStatsQuestion,
            submitMessage: context.l10n!.delete,
            isDangerous: true,
            onSubmit: () async {
              audioHandler.resetListeningStatsSession(flushStats: false);
              await listeningStatsService.clearStats();
              audioHandler.startListeningStatsSessionIfNeeded();
              if (context.mounted) {
                showToast(context, '${context.l10n!.listeningStatsCleared}!');
              }
            },
          ),
        ),
        CustomBar(
          context.l10n!.deleteDownloads,
          FluentIcons.delete_24_regular,
          onTap: () => _showConfirmationDialog(
            context: context,
            confirmationMessage: context.l10n!.deleteDownloadsQuestion,
            submitMessage: context.l10n!.delete,
            isDangerous: true,
            onSubmit: () async {
              try {
                await offlinePlaylistService.deleteAllDownloads();
                if (context.mounted) {
                  showToast(context, context.l10n!.downloadsDeleted);
                }
              } catch (e) {
                if (context.mounted) {
                  showToast(context, context.l10n!.error);
                }
              }
            },
          ),
        ),
        CustomBar(
          context.l10n!.importSpotifyPlaylist,
          FluentIcons.arrow_upload_24_regular,
          onTap: () => context.push('/settings/import-spotify-playlist'),
        ),
        CustomBar(
          context.l10n!.backupUserData,
          FluentIcons.cloud_sync_24_regular,
          onTap: () => _backupUserData(context),
        ),
        CustomBar(
          context.l10n!.restoreUserData,
          FluentIcons.cloud_add_24_regular,
          // Last row of the group when the mobile-only download
          // row below is absent (desktop group ended square).
          borderRadius: !isFdroidBuild && isMobilePlatform
              ? BorderRadius.zero
              : commonCustomBarRadiusLast,
          onTap: () async {
            var storageChanged = false;
            try {
              await LocalSyncService.instance.pauseForStorageRestore();
              if (!context.mounted) return;
              final result = await restoreData(
                context,
                onStorageChanged: (changed) => storageChanged = changed,
              );
              if (result.success) {
                reloadSettingsFromStorage();
                reloadSongLibraryStateFromStorage();
                reloadPlaylistLibraryStateFromStorage();
                reloadSearchHistoryFromStorage();
                listeningStatsService.reload();
                await audioHandler.setShuffleMode(
                  shuffleNotifier.value
                      ? AudioServiceShuffleMode.all
                      : AudioServiceShuffleMode.none,
                );
                await audioHandler.setRepeatMode(repeatNotifier.value);
                themeMode = getThemeMode(themeModeSetting);
                brightness = getBrightnessFromThemeMode(themeMode);
                if (context.mounted) {
                  await Musify.updateAppState(
                    context,
                    newThemeMode: themeMode,
                    newLocale: languageSetting,
                    newAccentColor: primaryColorSetting,
                    useSystemColor: useSystemColor.value,
                  );
                  NavigationManager.refreshRouter();
                }
              }
              if (context.mounted) {
                showToast(
                  context,
                  result.message,
                  icon: result.success
                      ? null
                      : FluentIcons.error_circle_24_regular,
                );
              }
            } catch (e, str) {
              logger.log('Error restoring data', error: e, stackTrace: str);
              if (context.mounted) {
                showToast(
                  context,
                  context.l10n!.error,
                  icon: FluentIcons.error_circle_24_regular,
                );
              }
            } finally {
              await LocalSyncService.instance.resumeAfterStorageRestore(
                storageChanged: storageChanged,
              );
            }
          },
        ),
        if (!isFdroidBuild && isMobilePlatform)
          CustomBar(
            context.l10n!.downloadAppUpdate,
            FluentIcons.arrow_download_24_regular,
            borderRadius: commonCustomBarRadiusLast,
            onTap: checkAppUpdates,
          ),
      ],
    );
  }

  Widget _buildSponsorSection(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return Column(
      children: [
        SectionHeader(
          title: context.l10n!.becomeSponsor,
          icon: FluentIcons.heart_24_filled,
        ),
        Card(
          surfaceTintColor: Colors.transparent,
          margin: EdgeInsets.zero,
          elevation: 0,
          color: colorScheme.primary.withValues(alpha: 0.16),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: BorderSide(color: Colors.white.withValues(alpha: 0.18)),
          ),
          child: InkWell(
            onTap: () => launchURL(
              Uri.parse('https://github.com/thisaraMadhusanka/neonbell'),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              child: Row(
                children: [
                  FourSidedCookieShape(
                    size: 52,
                    color: Colors.white.withValues(alpha: 0.14),
                    child: const Icon(
                      FluentIcons.heart_24_filled,
                      color: Colors.white,
                      size: 26,
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Text(
                      context.l10n!.sponsorProject,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildOthersSection(BuildContext context) {
    return Column(
      children: [
        SectionHeader(
          title: context.l10n!.others,
          icon: FluentIcons.more_circle_24_filled,
        ),
        CustomBar(
          context.l10n!.licenses,
          FluentIcons.document_24_regular,
          borderRadius: commonCustomBarRadiusFirst,
          onTap: () => NavigationManager.router.go('/settings/license'),
        ),
        CustomBar(
          context.l10n!.translate,
          FluentIcons.translate_24_regular,
          description: context.l10n!.translateDescription,
          onTap: () => launchURL(
            Uri.parse('https://github.com/thisaraMadhusanka/neonbell/issues'),
          ),
        ),
        ValueListenableBuilder<int>(
          valueListenable: logger.logCount,
          builder: (context, logCount, _) => CustomBar(
            '${context.l10n!.copyLogs} ($logCount)',
            FluentIcons.error_circle_24_regular,
            onTap: () async =>
                showToast(context, await logger.copyLogs(context)),
          ),
        ),
        CustomBar(
          context.l10n!.about,
          FluentIcons.book_information_24_regular,
          borderRadius: commonCustomBarRadiusLast,
          onTap: () => NavigationManager.router.go('/settings/about'),
        ),
      ],
    );
  }

  // Persistent bottom sheets are not routes, so close them by controller.
  void _closePicker(BuildContext context) {
    if (isDesktopPlatform) {
      Navigator.of(context, rootNavigator: true).pop();
    } else {
      closeCurrentBottomSheet();
    }
  }

  void _showAccentColorPicker(BuildContext context) {
    if (isDesktopPlatform) {
      _showPickerDialog(
        context,
        title: context.l10n!.accentColor,
        content: GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 6,
            mainAxisSpacing: 12,
            crossAxisSpacing: 12,
          ),
          itemCount: availableColors.length,
          itemBuilder: (context, index) {
            final color = availableColors[index];
            final isSelected = color == primaryColorSetting;

            return InkWell(
              customBorder: const CircleBorder(),
              onTap: () => _selectAccentColor(context, color),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: color,
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: isSelected
                        ? Colors.white
                        : Colors.white.withValues(alpha: 0.18),
                    width: isSelected ? 3 : 1,
                  ),
                ),
                child: isSelected
                    ? Icon(
                        FluentIcons.checkmark_20_filled,
                        color: color.computeLuminance() > 0.5
                            ? Colors.black
                            : Colors.white,
                        size: 20,
                      )
                    : null,
              ),
            );
          },
        ),
      );
      return;
    }

    showCustomBottomSheet(
      context,
      // No inner GlassContainer: the sheet shell is the glass panel
      // and owns the 20 inset (stacked panels made this 28).
      GridView.builder(
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 5,
          mainAxisSpacing: 12,
          crossAxisSpacing: 12,
        ),
        shrinkWrap: true,
        physics: const BouncingScrollPhysics(),
        itemCount: availableColors.length,
        itemBuilder: (context, index) {
          final color = availableColors[index];
          final isSelected = color == primaryColorSetting;

          return GestureDetector(
            onTap: () => _selectAccentColor(context, color),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              decoration: BoxDecoration(
                color: color,
                shape: BoxShape.circle,
                border: Border.all(
                  color: isSelected
                      ? Colors.white
                      : Colors.white.withValues(alpha: 0.18),
                  width: isSelected ? 3 : 1,
                ),
              ),
              child: isSelected
                  ? Icon(
                      FluentIcons.checkmark_20_filled,
                      color: color.computeLuminance() > 0.5
                          ? Colors.black
                          : Colors.white,
                      size: 24,
                    )
                  : null,
            ),
          );
        },
      ),
    );
  }

  void _selectAccentColor(BuildContext context, Color color) {
    addOrUpdateData<int>('settings', 'accentColor', color.toARGB32());
    Musify.updateAppState(
      context,
      newAccentColor: color,
      useSystemColor: false,
    );
    showToast(context, context.l10n!.accentChangeMsg);
    _closePicker(context);
  }

  void _showCountryPicker(BuildContext context) {
    final service = CountryService.instance;
    final codes = neonBellCountries.keys.toList();

    Widget buildCountryBar(int index) {
      // Index 0 = Auto (IP detection); the rest are manual picks.
      if (index == 0) {
        final detected = service.detectedCode.value;
        final label = detected == null
            ? 'Auto (from IP)'
            : 'Auto (from IP) — ${CountryService.countryName(detected)}';
        return BottomSheetBar(label, () {
          service.setManualCountry(null);
          showToast(context, context.l10n!.settingChangedMsg);
          _closePicker(context);
        }, service.manualCode.value == null);
      }
      final code = codes[index - 1];
      return BottomSheetBar(neonBellCountries[code]!, () {
        service.setManualCountry(code);
        showToast(context, context.l10n!.settingChangedMsg);
        _closePicker(context);
      }, service.manualCode.value == code);
    }

    final itemCount = codes.length + 1;
    if (isDesktopPlatform) {
      _showPickerDialog(
        context,
        title: 'Country',
        height: 460,
        content: ListView.builder(
          padding: EdgeInsets.zero,
          itemCount: itemCount,
          itemBuilder: (context, index) => buildCountryBar(index),
        ),
      );
      return;
    }

    showCustomBottomSheet(
      context,
      ListView.builder(
        shrinkWrap: true,
        physics: const BouncingScrollPhysics(),
        // Rows carry 4px vertical padding; sheet owns the inset.
        padding: EdgeInsets.zero,
        itemCount: itemCount,
        itemBuilder: (context, index) => buildCountryBar(index),
      ),
    );
  }

  void _showLanguagePicker(BuildContext context) {
    final availableLanguages = appLanguages.toList();
    final activeLanguageCode = Localizations.localeOf(context).languageCode;
    final activeScriptCode = Localizations.localeOf(context).scriptCode;
    final activeLanguageFullCode = activeScriptCode != null
        ? '$activeLanguageCode-$activeScriptCode'
        : activeLanguageCode;

    Widget buildLanguageBar(int index) {
      final language = availableLanguages[index];
      final newLocale = getLocaleFromLanguageCode(language);
      final newLocaleFullCode = newLocale.scriptCode != null
          ? '${newLocale.languageCode}-${newLocale.scriptCode}'
          : newLocale.languageCode;

      return BottomSheetBar(getLanguageDisplayName(context, language), () {
        addOrUpdateData<String>('settings', 'languageCode', newLocaleFullCode);
        Musify.updateAppState(context, newLocale: newLocale);
        showToast(context, context.l10n!.languageMsg);
        _closePicker(context);
      }, activeLanguageFullCode == newLocaleFullCode);
    }

    if (isDesktopPlatform) {
      _showPickerDialog(
        context,
        title: context.l10n!.language,
        height: 460,
        content: ListView.builder(
          padding: EdgeInsets.zero,
          itemCount: availableLanguages.length,
          itemBuilder: (context, index) => buildLanguageBar(index),
        ),
      );
      return;
    }

    showCustomBottomSheet(
      context,
      ListView.builder(
        shrinkWrap: true,
        physics: const BouncingScrollPhysics(),
        // Rows carry 4px vertical padding; sheet owns the inset.
        padding: EdgeInsets.zero,
        itemCount: availableLanguages.length,
        itemBuilder: (context, index) => buildLanguageBar(index),
      ),
    );
  }


  void _showSoundLabPicker<T>(
    BuildContext context, {
    required String title,
    required List<T> options,
    required String Function(T) label,
    required T current,
    required void Function(T) onPick,
  }) {
    showModalBottomSheet<void>(
      context: context,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.all(16),
              child: Text(title,
                  style: const TextStyle(
                      fontSize: 18, fontWeight: FontWeight.bold)),
            ),
            for (final option in options)
              ListTile(
                title: Text(label(option)),
                trailing: option == current
                    ? const Icon(FluentIcons.checkmark_24_regular)
                    : null,
                onTap: () {
                  onPick(option);
                  Navigator.pop(sheetContext);
                },
              ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }

  void _showAudioQualityPicker(BuildContext context) {
    final availableQualities = ['low', 'medium', 'high'];
    final qualityNames = [
      context.l10n!.audioQualityLow,
      context.l10n!.audioQualityMedium,
      context.l10n!.audioQualityHigh,
    ];
    const qualityIcons = [
      FluentIcons.speaker_1_24_regular,
      FluentIcons.speaker_2_24_regular,
      FluentIcons.speaker_2_24_filled,
    ];

    Widget buildQualityBar(int index) {
      final quality = availableQualities[index];

      return BottomSheetBar(
        qualityNames[index],
        () {
          addOrUpdateData<String>('settings', 'audioQuality', quality);
          audioQualitySetting.value = quality;
          showToast(context, context.l10n!.audioQualityMsg);
          _closePicker(context);
        },
        audioQualitySetting.value == quality,
        icon: qualityIcons[index],
      );
    }

    if (isDesktopPlatform) {
      _showPickerDialog(
        context,
        title: context.l10n!.audioQuality,
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var index = 0; index < availableQualities.length; index++)
              buildQualityBar(index),
          ],
        ),
      );
      return;
    }

    showCustomBottomSheet(
      context,
      ListView.builder(
        shrinkWrap: true,
        physics: const BouncingScrollPhysics(),
        // Rows carry 4px vertical padding; sheet owns the inset.
        padding: EdgeInsets.zero,
        itemCount: availableQualities.length,
        itemBuilder: (context, index) => buildQualityBar(index),
      ),
    );
  }

  void _showPickerDialog(
    BuildContext context, {
    required String title,
    required Widget content,
    double? height,
  }) {
    showDialog<void>(
      context: context,
      builder: (dialogContext) {
        // Themed glass dialog (fill/rim/radius from dialogTheme);
        // the white-10% override here had no blur and washed out.
        // Content inset 20 + row's own 4 = 24, aligned with title.
        return AlertDialog(
          title: Text(title),
          titlePadding: const EdgeInsets.fromLTRB(24, 24, 24, 0),
          contentPadding: const EdgeInsets.fromLTRB(20, 16, 20, 12),
          actionsPadding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
          buttonPadding: const EdgeInsets.symmetric(horizontal: 6),
          content: SizedBox(width: 420, height: height, child: content),
          actionsAlignment: MainAxisAlignment.center,
          actions: [
            OutlinedButton(
              style: NeonBellGlass.outlinedStyle(
                Theme.of(dialogContext).colorScheme,
              ),
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: Text(
                MaterialLocalizations.of(dialogContext).cancelButtonLabel,
              ),
            ),
          ],
        );
      },
    );
  }

  void _toggleArtworkColor(BuildContext context, bool value) {
    // DynamicAccent listens to artworkColorEnabled (see
    // settings_manager.dart); no theme rebuild needed here.
    setArtworkColorEnabled(value);
    showToast(context, context.l10n!.settingChangedMsg);
  }

  void _togglePureBlack(BuildContext context, bool value) {
    addOrUpdateData<bool>('settings', 'usePureBlackColor', value);
    usePureBlackColor.value = value;
    Musify.updateAppState(context);
    showToast(context, context.l10n!.settingChangedMsg);
  }

  void _toggleAudioQualityBadge(BuildContext context, bool value) {
    addOrUpdateData<bool>('settings', 'showAudioQualityBadge', value);
    showAudioQualityBadge.value = value;
    showToast(context, context.l10n!.settingChangedMsg);
  }

  void _toggleSyncedLyrics(BuildContext context, bool value) {
    addOrUpdateData<bool>('settings', 'syncedLyricsEnabled', value);
    syncedLyricsEnabled.value = value;
    showToast(context, context.l10n!.settingChangedMsg);
  }

  Future<void> _toggleWrapped(BuildContext context, bool value) async {
    if (!value) {
      audioHandler.resetListeningStatsSession(
        countCurrentTick: true,
        flushStats: false,
      );
      await listeningStatsService.flush();
    }

    await addOrUpdateData<bool>('settings', 'wrappedEnabled', value);
    wrappedEnabled.value = value;
    listeningStatsService.reload();
    if (value) {
      audioHandler.startListeningStatsSessionIfNeeded();
    }
    if (context.mounted) {
      showToast(context, context.l10n!.settingChangedMsg);
    }
  }

  void _toggleOfflineMode(BuildContext context, bool value) {
    addOrUpdateData<bool>('settings', 'offlineMode', value);
    offlineMode.value = value;

    // Trigger router refresh and notify about the change
    NavigationManager.refreshRouter();

    showToast(context, context.l10n!.settingChangedMsg);
  }

  void _toggleSponsorBlock(BuildContext context, bool value) {
    addOrUpdateData<bool>('settings', 'sponsorBlockSupport', value);
    sponsorBlockSupport.value = value;
    showToast(context, context.l10n!.settingChangedMsg);
  }

  void _toggleAutoPlayNext(BuildContext context, bool value) {
    addOrUpdateData<bool>('settings', 'playNextSongAutomatically', value);
    playNextSongAutomatically.value = value;
    showToast(context, context.l10n!.settingChangedMsg);
  }

  void _toggleAutomaticUpdateChecks(BuildContext context, bool value) {
    addOrUpdateData<bool>('settings', 'shouldWeCheckUpdates', value);
    shouldWeCheckUpdates.value = value;
    showToast(context, context.l10n!.settingChangedMsg);
  }

  void _toggleExternalRecommendations(BuildContext context, bool value) {
    addOrUpdateData<bool>('settings', 'externalRecommendations', value);
    externalRecommendations.value = value;
    showToast(context, context.l10n!.settingChangedMsg);
  }

  void _showConfirmationDialog({
    required BuildContext context,
    required String confirmationMessage,
    required VoidCallback onSubmit,
    String? submitMessage,
    bool isDangerous = false,
  }) {
    showDialog(
      context: context,
      builder: (BuildContext context) {
        return ConfirmationDialog(
          submitMessage: submitMessage ?? context.l10n!.clear,
          confirmationMessage: confirmationMessage,
          isDangerous: isDangerous,
          onCancel: () => Navigator.of(context).pop(),
          onSubmit: () {
            Navigator.of(context).pop();
            onSubmit();
          },
        );
      },
    );
  }

  Future<void> _backupUserData(BuildContext context) async {
    try {
      final result = await backupData(context);
      if (context.mounted) {
        showToast(
          context,
          result.message,
          icon: result.success ? null : FluentIcons.error_circle_24_regular,
        );
      }
    } catch (e, stackTrace) {
      logger.log('Error backing up data', error: e, stackTrace: stackTrace);
      if (context.mounted) {
        showToast(
          context,
          context.l10n!.error,
          icon: FluentIcons.error_circle_24_regular,
        );
      }
    }
  }
}
