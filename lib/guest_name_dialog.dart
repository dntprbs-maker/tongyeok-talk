import 'package:flutter/material.dart';

import 'app_language.dart';
import 'chat_menu_dialog.dart';

class GuestNameDialog extends StatefulWidget {
  const GuestNameDialog({super.key});

  @override
  State<GuestNameDialog> createState() => _GuestNameDialogState();
}

class _GuestNameDialogState extends State<GuestNameDialog> {
  final TextEditingController _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  bool get _canSave => _controller.text.trim().isNotEmpty;

  void _submit() {
    final String name = _controller.text.trim();
    if (name.isEmpty) return;
    Navigator.pop(context, name);
  }

  @override
  Widget build(BuildContext context) {
    return ChatMenuDialog(
      title: tr(context, "nameGuestPrompt"),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            controller: _controller,
            autofocus: true,
            maxLength: 30,
            textCapitalization: TextCapitalization.words,
            decoration: InputDecoration(
              labelText: tr(context, "guestLocalName"),
            ),
            onChanged: (_) => setState(() {}),
            onSubmitted: (_) => _submit(),
          ),
          const SizedBox(height: 12),
          Wrap(
            alignment: WrapAlignment.end,
            spacing: 12,
            runSpacing: 8,
            children: [
              TextButton(
                onPressed: () => Navigator.pop(context, ''),
                child: Text(tr(context, "skipGuestName")),
              ),
              FilledButton(
                onPressed: _canSave ? _submit : null,
                child: Text(tr(context, "saveGuestName")),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
