import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/extensions/l10n.dart';
import 'package:musify/theme/neonbell_tokens.dart';
import 'package:musify/utilities/playlist_image_picker.dart';

class EditPlaylistDialog extends StatefulWidget {
  const EditPlaylistDialog({super.key, required this.playlistData});

  final Map playlistData;

  @override
  State<EditPlaylistDialog> createState() => _EditPlaylistDialogState();
}

class _EditPlaylistDialogState extends State<EditPlaylistDialog> {
  late TextEditingController _titleController;
  late TextEditingController _imageUrlController;
  String? _imageBase64;

  @override
  void initState() {
    super.initState();
    _titleController = TextEditingController(
      text: widget.playlistData['title'],
    );
    final image = widget.playlistData['image'] as String?;
    if (image != null && image.startsWith('data:')) {
      _imageBase64 = image;
      _imageUrlController = TextEditingController(text: '');
    } else {
      _imageBase64 = null;
      _imageUrlController = TextEditingController(text: image);
    }
  }

  @override
  void dispose() {
    _titleController.dispose();
    _imageUrlController.dispose();
    super.dispose();
  }

  Future<void> _pickImage() async {
    final result = await pickImage();
    if (result != null) {
      setState(() {
        _imageBase64 = result;
        _imageUrlController.text = '';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    Widget _imagePreview() {
      return buildImagePreview(
        imageBase64: _imageBase64,
        imageUrl: _imageUrlController.text.isEmpty
            ? null
            : _imageUrlController.text,
      );
    }

    return GlassDialog(
      title: Text(
        context.l10n!.editPlaylist,
        style: TextStyle(
          color: colorScheme.onSurface,
          fontWeight: FontWeight.w600,
        ),
      ),
      // GlassDialog scrolls its content; a nested same-axis
      // SingleChildScrollView here only fought it for gestures.
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          TextField(
            controller: _titleController,
            decoration: NeonBellGlass.inputDecoration(
              colorScheme,
              labelText: context.l10n!.customPlaylistName,
              prefixIcon: Icon(
                FluentIcons.text_field_20_regular,
                color: colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          if (_imageBase64 == null) ...[
            const SizedBox(height: 12),
            TextField(
              controller: _imageUrlController,
              decoration: NeonBellGlass.inputDecoration(
                colorScheme,
                labelText: context.l10n!.customPlaylistImgUrl,
                prefixIcon: Icon(
                  FluentIcons.image_20_regular,
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
              onChanged: (_) => setState(() => _imageBase64 = null),
            ),
          ],
          const SizedBox(height: 12),
          if (_imageUrlController.text.isEmpty || _imageBase64 != null) ...[
            buildImagePickerRow(context, _pickImage, _imageBase64 != null),
            _imagePreview(),
          ],
        ],
      ),
      actions: <Widget>[
        OutlinedButton(
          onPressed: () => Navigator.pop(context),
          style: NeonBellGlass.outlinedStyle(colorScheme),
          child: Text(context.l10n!.cancel),
        ),
        FilledButton.icon(
          style: NeonBellGlass.filledStyle(colorScheme),
          onPressed: () {
            final newPlaylist = {
              'ytid': widget.playlistData['ytid'],
              'title': _titleController.text,
              'source': widget.playlistData['source'] ?? 'user-created',
              if (_imageBase64 != null)
                'image': _imageBase64
              else if (_imageUrlController.text.isNotEmpty)
                'image': _imageUrlController.text,
              'list': widget.playlistData['list'],
              if (widget.playlistData['createdAt'] != null)
                'createdAt': widget.playlistData['createdAt'],
            };

            Navigator.pop(context, newPlaylist);
          },
          icon: const Icon(FluentIcons.save_20_regular),
          label: Text(context.l10n!.update),
        ),
      ],
    );
  }
}
