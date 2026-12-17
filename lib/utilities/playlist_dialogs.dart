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

import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/extensions/l10n.dart';
import 'package:musify/services/playlists_manager.dart';
import 'package:musify/theme/neonbell_tokens.dart';
import 'package:musify/utilities/artwork_provider.dart';
import 'package:musify/utilities/flutter_toast.dart';
import 'package:musify/utilities/playlist_image_picker.dart';
import 'package:musify/widgets/dialog_item.dart';

void showCreatePlaylistDialog(
  BuildContext context, {
  dynamic songToAdd,
  List<dynamic>? songsToAdd,
}) {
  var id = '';
  var customPlaylistName = '';
  var isYouTubeMode = songToAdd == null && songsToAdd == null;
  String? imageUrl;
  String? imageBase64;

  showDialog(
    context: context,
    builder: (BuildContext context) {
      return StatefulBuilder(
        builder: (context, dialogSetState) {
          final colorScheme = Theme.of(context).colorScheme;

          Future<void> _pickImage() async {
            final result = await pickImage();
            if (result != null) {
              dialogSetState(() {
                imageBase64 = result;
                imageUrl = null;
              });
            }
          }

          Widget _imagePreview() {
            return buildImagePreview(
              imageBase64: imageBase64,
              imageUrl: imageUrl,
            );
          }

          return GlassDialog(
            icon: const GlassDialogIcon(
              icon: FluentIcons.add_24_filled,
              iconSize: 32,
            ),
            title: Text(
              context.l10n!.addPlaylist,
              style: TextStyle(
                color: colorScheme.onSurface,
                fontWeight: FontWeight.w600,
                fontSize: 20,
              ),
              textAlign: TextAlign.center,
            ),
            titleTextStyle: TextStyle(
              color: colorScheme.onSurface,
              fontWeight: FontWeight.w600,
              fontSize: 20,
            ),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  if (songToAdd == null && songsToAdd == null)
                    Container(
                      decoration: BoxDecoration(
                        color: NeonBellGlass.insetFill(colorScheme),
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(
                          color: NeonBellGlass.rimColor(
                            colorScheme,
                            alpha: 0.16,
                          ),
                        ),
                      ),
                      padding: const EdgeInsets.all(4),
                      child: Row(
                        children: [
                          Expanded(
                            child: GestureDetector(
                              onTap: () {
                                dialogSetState(() {
                                  isYouTubeMode = true;
                                  id = '';
                                  customPlaylistName = '';
                                  imageUrl = null;
                                  imageBase64 = null;
                                });
                              },
                              child: AnimatedContainer(
                                duration: const Duration(milliseconds: 200),
                                padding: const EdgeInsets.symmetric(
                                  vertical: 12,
                                ),
                                decoration: BoxDecoration(
                                  color: isYouTubeMode
                                      ? NeonBellGlass.accentFill(colorScheme)
                                      : Colors.transparent,
                                  borderRadius: BorderRadius.circular(14),
                                  border: isYouTubeMode
                                      ? Border.all(
                                          color: NeonBellGlass.rimColor(
                                            colorScheme,
                                            alpha: 0.28,
                                          ),
                                        )
                                      : null,
                                ),
                                child: Row(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    Icon(
                                      FluentIcons.globe_20_filled,
                                      size: 20,
                                      color: isYouTubeMode
                                          ? colorScheme.onSurface
                                          : colorScheme.onSurfaceVariant,
                                    ),
                                    const SizedBox(width: 8),
                                    Text(
                                      'YouTube',
                                      style: TextStyle(
                                        color: isYouTubeMode
                                            ? colorScheme.onSurface
                                            : colorScheme.onSurfaceVariant,
                                        fontWeight: isYouTubeMode
                                            ? FontWeight.w600
                                            : FontWeight.w500,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                          Expanded(
                            child: GestureDetector(
                              onTap: () {
                                dialogSetState(() {
                                  isYouTubeMode = false;
                                  id = '';
                                  customPlaylistName = '';
                                  imageUrl = null;
                                  imageBase64 = null;
                                });
                              },
                              child: AnimatedContainer(
                                duration: const Duration(milliseconds: 200),
                                padding: const EdgeInsets.symmetric(
                                  vertical: 12,
                                ),
                                decoration: BoxDecoration(
                                  color: !isYouTubeMode
                                      ? NeonBellGlass.accentFill(colorScheme)
                                      : Colors.transparent,
                                  borderRadius: BorderRadius.circular(14),
                                  border: !isYouTubeMode
                                      ? Border.all(
                                          color: NeonBellGlass.rimColor(
                                            colorScheme,
                                            alpha: 0.28,
                                          ),
                                        )
                                      : null,
                                ),
                                child: Row(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    Icon(
                                      FluentIcons.person_20_filled,
                                      size: 20,
                                      color: !isYouTubeMode
                                          ? colorScheme.onSurface
                                          : colorScheme.onSurfaceVariant,
                                    ),
                                    const SizedBox(width: 8),
                                    Text(
                                      context.l10n!.custom,
                                      style: TextStyle(
                                        color: !isYouTubeMode
                                            ? colorScheme.onSurface
                                            : colorScheme.onSurfaceVariant,
                                        fontWeight: !isYouTubeMode
                                            ? FontWeight.w600
                                            : FontWeight.w500,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  const SizedBox(height: 20),
                  if (isYouTubeMode)
                    TextField(
                      decoration: NeonBellGlass.inputDecoration(
                        colorScheme,
                        labelText: context.l10n!.youtubePlaylistLinkOrId,
                        prefixIcon: Icon(
                          FluentIcons.link_20_regular,
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ),
                      onChanged: (value) {
                        id = value;
                      },
                    )
                  else ...[
                    TextField(
                      decoration: NeonBellGlass.inputDecoration(
                        colorScheme,
                        labelText: context.l10n!.customPlaylistName,
                        prefixIcon: Icon(
                          FluentIcons.text_field_20_regular,
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ),
                      autofocus: true,
                      onChanged: (value) {
                        customPlaylistName = value;
                      },
                    ),
                    if (imageBase64 == null) ...[
                      const SizedBox(height: 12),
                      TextField(
                        decoration: NeonBellGlass.inputDecoration(
                          colorScheme,
                          labelText: context.l10n!.customPlaylistImgUrl,
                          prefixIcon: Icon(
                            FluentIcons.image_20_regular,
                            color: colorScheme.onSurfaceVariant,
                          ),
                        ),
                        onChanged: (value) {
                          imageUrl = value;
                          imageBase64 = null;
                          dialogSetState(() {});
                        },
                      ),
                    ],
                    const SizedBox(height: 12),
                    if (imageUrl == null) ...[
                      buildImagePickerRow(
                        context,
                        _pickImage,
                        imageBase64 != null,
                      ),
                      _imagePreview(),
                    ],
                  ],
                ],
              ),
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
                onPressed: () async {
                  if (isYouTubeMode && id.isNotEmpty) {
                    final result = await addUserPlaylist(id, context);
                    if (context.mounted) showToast(context, result);
                    if (!context.mounted) return;
                    Navigator.pop(context);
                  } else if (!isYouTubeMode && customPlaylistName.isNotEmpty) {
                    final (result, newPlaylistId) = createCustomPlaylist(
                      customPlaylistName.trim(),
                      imageBase64 ?? imageUrl,
                      context,
                    );
                    if (songToAdd != null) {
                      if (context.mounted) {
                        final addResult = addSongInCustomPlaylist(
                          context,
                          newPlaylistId,
                          songToAdd,
                        );
                        showToast(context, addResult);
                      }
                    } else if (songsToAdd != null && songsToAdd.isNotEmpty) {
                      if (context.mounted) {
                        final addResult = addSongsInCustomPlaylist(
                          context,
                          newPlaylistId,
                          songsToAdd,
                        );
                        showToast(context, addResult);
                      }
                    } else {
                      if (context.mounted) showToast(context, result);
                    }
                    if (!context.mounted) return;
                    Navigator.pop(context);
                  } else {
                    showToast(
                      context,
                      '${context.l10n!.provideIdOrNameError}.',
                    );
                  }
                },
                icon: const Icon(FluentIcons.add_20_filled),
                label: Text(context.l10n!.add),
              ),
            ],
          );
        },
      );
    },
  );
}

void showAddToPlaylistDialog(
  BuildContext context, {
  dynamic song,
  List<dynamic>? songs,
}) {
  showDialog(
    context: context,
    builder: (BuildContext context) {
      final colorScheme = Theme.of(context).colorScheme;
      return GlassDialog(
        icon: GlassDialogIcon(
          icon: FluentIcons.album_add_24_filled,
          color: colorScheme.secondary,
        ),
        title: Text(
          context.l10n!.addToPlaylist,
          style: TextStyle(
            color: colorScheme.onSurface,
            fontWeight: FontWeight.w600,
          ),
          textAlign: TextAlign.center,
        ),
        content: Container(
          width: double.maxFinite,
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * 0.6,
          ),
          child: Builder(
            builder: (context) {
              final folders = userPlaylistFolders.value
                  .where(
                    (folder) =>
                        folder['playlists'] != null &&
                        (folder['playlists'] as List).isNotEmpty,
                  )
                  .toList();
              final topLevelPlaylists = getPlaylistsNotInFolders();

              final hasAny =
                  (folders.isNotEmpty) || (topLevelPlaylists.isNotEmpty);

              if (!hasAny) {
                return Column(
                  mainAxisSize: MainAxisSize.min,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 32),
                      child: Text(
                        context.l10n!.noCustomPlaylists,
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                        textAlign: TextAlign.center,
                      ),
                    ),
                  ],
                );
              }

              return ListView.builder(
                itemCount: folders.length + topLevelPlaylists.length,
                shrinkWrap: true,
                itemBuilder: (context, index) {
                  if (index < folders.length) {
                    final folder = folders[index];

                    return Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      child: ExpansionTile(
                        collapsedBackgroundColor: NeonBellGlass.insetFill(
                          colorScheme,
                        ),
                        backgroundColor: NeonBellGlass.insetFill(
                          colorScheme,
                          alpha: 0.05,
                        ),
                        shape: NeonBellGlass.shape(
                          colorScheme,
                          NeonBellGlass.radiusRow,
                          rimAlpha: 0.16,
                        ),
                        collapsedShape: NeonBellGlass.shape(
                          colorScheme,
                          NeonBellGlass.radiusRow,
                          rimAlpha: 0.16,
                        ),
                        tilePadding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 6,
                        ),
                        leading: Container(
                          width: 44,
                          height: 44,
                          decoration: BoxDecoration(
                            color: colorScheme.secondary.withValues(
                              alpha: 0.26,
                            ),
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                              color: NeonBellGlass.rimColor(
                                colorScheme,
                                alpha: 0.18,
                              ),
                            ),
                          ),
                          child: Icon(
                            FluentIcons.folder_24_regular,
                            color: colorScheme.secondary,
                            size: 22,
                          ),
                        ),
                        title: Text(
                          folder['name'] ?? '',
                          style: TextStyle(
                            color: colorScheme.onSurface,
                            fontWeight: FontWeight.w600,
                            fontSize: 15,
                          ),
                        ),
                        children: [
                          for (final p in (folder['playlists'] as List? ?? []))
                            Padding(
                              padding: const EdgeInsets.only(
                                left: 16,
                                right: 16,
                              ),
                              child: DialogItem(
                                icon: FluentIcons.text_bullet_list_24_filled,
                                iconColor: colorScheme.tertiary,
                                iconBgColor: colorScheme.tertiaryContainer,
                                leading: _playlistArtworkLeading(
                                  p,
                                  colorScheme,
                                ),
                                label: p['title'] ?? '',
                                onTap: () {
                                  if (song != null) {
                                    showToast(
                                      context,
                                      addSongInCustomPlaylist(
                                        context,
                                        p['ytid'],
                                        song,
                                      ),
                                    );
                                  } else if (songs != null &&
                                      songs.isNotEmpty) {
                                    showToast(
                                      context,
                                      addSongsInCustomPlaylist(
                                        context,
                                        p['ytid'],
                                        songs,
                                      ),
                                    );
                                  }
                                  Navigator.pop(context);
                                },
                              ),
                            ),
                        ],
                      ),
                    );
                  }

                  final playlistIndex = index - folders.length;
                  final playlist = topLevelPlaylists[playlistIndex];

                  return Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    child: DialogItem(
                      icon: FluentIcons.text_bullet_list_24_filled,
                      iconColor: colorScheme.tertiary,
                      iconBgColor: colorScheme.tertiaryContainer,
                      leading: _playlistArtworkLeading(playlist, colorScheme),
                      label: playlist['title'] ?? '',
                      onTap: () {
                        if (song != null) {
                          showToast(
                            context,
                            addSongInCustomPlaylist(
                              context,
                              playlist['ytid'],
                              song,
                            ),
                          );
                        } else if (songs != null && songs.isNotEmpty) {
                          showToast(
                            context,
                            addSongsInCustomPlaylist(
                              context,
                              playlist['ytid'],
                              songs,
                            ),
                          );
                        }
                        Navigator.pop(context);
                      },
                    ),
                  );
                },
              );
            },
          ),
        ),
        actions: [
          OutlinedButton(
            style: NeonBellGlass.outlinedStyle(colorScheme),
            onPressed: () => Navigator.pop(context),
            child: Text(context.l10n!.cancel),
          ),
          FilledButton.icon(
            style: NeonBellGlass.filledStyle(colorScheme),
            onPressed: () {
              Navigator.pop(context);
              showCreatePlaylistDialog(
                context,
                songToAdd: song,
                songsToAdd: songs,
              );
            },
            icon: const Icon(FluentIcons.add_24_regular, size: 18),
            label: Text(context.l10n!.addPlaylist),
          ),
        ],
      );
    },
  );
}

Widget? _playlistArtworkLeading(dynamic playlist, ColorScheme colorScheme) {
  if (playlist is! Map) return null;
  final image = playlist['image']?.toString().trim();
  if (image == null || image.isEmpty) return null;

  Widget fallback() => Container(
    width: 44,
    height: 44,
    decoration: BoxDecoration(
      color: colorScheme.tertiary.withValues(alpha: 0.26),
      borderRadius: BorderRadius.circular(14),
      border: Border.all(
        color: NeonBellGlass.rimColor(colorScheme, alpha: 0.18),
      ),
    ),
    child: Icon(
      FluentIcons.text_bullet_list_24_filled,
      color: colorScheme.tertiary,
      size: 22,
    ),
  );

  try {
    return ClipRRect(
      borderRadius: BorderRadius.circular(14),
      child: Image(
        image: ArtworkProvider.get(image, decodeWidth: 132),
        width: 44,
        height: 44,
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) => fallback(),
      ),
    );
  } catch (_) {
    return null;
  }
}
