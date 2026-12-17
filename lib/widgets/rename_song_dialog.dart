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

import 'package:material_ui/material_ui.dart';
import 'package:musify/extensions/l10n.dart';
import 'package:musify/main.dart';
import 'package:musify/theme/neonbell_tokens.dart';
import 'package:musify/widgets/mini_player.dart';

class RenameSongDialog extends StatefulWidget {
  const RenameSongDialog({
    super.key,
    required this.currentTitle,
    required this.currentArtist,
    required this.onRename,
  });

  final String currentTitle;
  final String currentArtist;
  final Function(String newTitle, String newArtist) onRename;

  @override
  State<RenameSongDialog> createState() => _RenameSongDialogState();
}

class _RenameSongDialogState extends State<RenameSongDialog> {
  late final TextEditingController _titleController;
  late final TextEditingController _artistController;

  @override
  void initState() {
    super.initState();
    _titleController = TextEditingController(text: widget.currentTitle);
    _artistController = TextEditingController(text: widget.currentArtist);
  }

  @override
  void dispose() {
    _titleController.dispose();
    _artistController.dispose();
    super.dispose();
  }

  void _handleRename() {
    final newTitle = _titleController.text.trim();
    final newArtist = _artistController.text.trim();

    if (newTitle.isEmpty || newArtist.isEmpty) {
      final isMiniPlayerVisible = audioHandler.mediaItem.value != null;
      final bottomMargin =
          12.0 + (isMiniPlayerVisible ? MiniPlayer.playerHeight : 0.0);

      final colorScheme = Theme.of(context).colorScheme;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          margin: EdgeInsets.fromLTRB(16, 12, 16, bottomMargin),
          backgroundColor: NeonBellGlass.floatingFill(colorScheme, alpha: 0.76),
          shape: NeonBellGlass.shape(colorScheme, NeonBellGlass.radiusMenu),
          content: Text(
            context.l10n!.fieldsNotEmpty,
            style: TextStyle(color: colorScheme.onSurface),
          ),
          duration: const Duration(seconds: 2),
        ),
      );
      return;
    }

    widget.onRename(newTitle, newArtist);
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return GlassDialog(
      title: Text(
        context.l10n!.renameSong,
        style: TextStyle(
          color: colorScheme.onSurface,
          fontWeight: FontWeight.w600,
        ),
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: _titleController,
              decoration: NeonBellGlass.inputDecoration(
                colorScheme,
                labelText: context.l10n!.name,
              ),
              style: TextStyle(color: colorScheme.onSurface),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _artistController,
              decoration: NeonBellGlass.inputDecoration(
                colorScheme,
                labelText: context.l10n!.artist,
              ),
              style: TextStyle(color: colorScheme.onSurface),
            ),
          ],
        ),
      ),
      actionsAlignment: MainAxisAlignment.center,
      actions: <Widget>[
        OutlinedButton(
          onPressed: () => Navigator.of(context).pop(),
          style: NeonBellGlass.outlinedStyle(colorScheme),
          child: Text(context.l10n!.cancel),
        ),
        FilledButton(
          onPressed: _handleRename,
          style: NeonBellGlass.filledStyle(colorScheme),
          child: Text(context.l10n!.confirm),
        ),
      ],
    );
  }
}
