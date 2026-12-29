import 'package:flutter/material.dart';

import '../../l10n/playlist_import_strings.dart';

/// Prompts for an explicit, non-blank local playlist name.
Future<String?> showPlaylistNameDialog(
  BuildContext context, {
  required String title,
  String? description,
  String initialName = '',
}) => showDialog<String>(
  context: context,
  builder: (context) => _PlaylistNameDialog(
    title: title,
    description: description,
    initialName: initialName,
  ),
);

class _PlaylistNameDialog extends StatefulWidget {
  const _PlaylistNameDialog({
    required this.title,
    required this.initialName,
    this.description,
  });

  final String title;
  final String initialName;
  final String? description;

  @override
  State<_PlaylistNameDialog> createState() => _PlaylistNameDialogState();
}

class _PlaylistNameDialogState extends State<_PlaylistNameDialog> {
  final _form = GlobalKey<FormState>();
  late String _name = widget.initialName;

  void _submit() {
    if (_form.currentState?.validate() != true) return;
    Navigator.of(context).pop(_name.trim());
  }

  @override
  Widget build(BuildContext context) {
    final localizations = MaterialLocalizations.of(context);
    return AlertDialog(
      scrollable: true,
      title: Text(widget.title),
      content: Form(
        key: _form,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (widget.description != null) ...[
              Text(widget.description!),
              const SizedBox(height: 12),
            ],
            TextFormField(
              key: const ValueKey('playlist-name-input'),
              initialValue: widget.initialName,
              autofocus: true,
              textInputAction: TextInputAction.done,
              decoration: const InputDecoration(
                labelText: PlaylistImportStrings.playlistName,
              ),
              onChanged: (value) => _name = value,
              validator: (value) => (value?.trim().isEmpty ?? true)
                  ? PlaylistImportStrings.nameRequired
                  : null,
              onFieldSubmitted: (_) => _submit(),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(localizations.cancelButtonLabel),
        ),
        FilledButton(
          key: const ValueKey('playlist-name-confirm'),
          onPressed: _submit,
          child: const Text(PlaylistImportStrings.confirmName),
        ),
      ],
    );
  }
}
