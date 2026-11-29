import 'package:flutter/material.dart';

import 'app_language.dart';
import 'chat_menu_dialog.dart';

enum ChatStartMethod { qr, sms }

class ChatStartBar extends StatelessWidget {
  const ChatStartBar({
    super.key,
    required this.onPressed,
    required this.switcher,
  });

  final VoidCallback onPressed;
  final Widget switcher;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      child: Center(
        heightFactor: 1,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 700),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ...[Align(alignment: Alignment.centerRight, child: switcher)],
                SizedBox(
                  width: double.infinity,
                  height: 48,
                  child: FilledButton.icon(
                    onPressed: onPressed,
                    style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xFF1B2B63),
                      foregroundColor: Colors.white,
                      elevation: 0,
                      minimumSize: const Size.fromHeight(48),
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                      textStyle: Theme.of(context).textTheme.titleMedium,
                    ),
                    icon: const Icon(Icons.chat_bubble_outline),
                    label: Text(tr(context, 'startChat')),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

Future<ChatStartMethod?> chooseChatStart(BuildContext context) {
  return showDialog<ChatStartMethod>(
    context: context,
    barrierColor: const Color(0xAB101827),
    builder: (dialogContext) {
      return ChatMenuDialog(
        title: tr(dialogContext, 'startChat'),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.qr_code_2),
              title: Text(tr(dialogContext, 'startWithQr')),
              minVerticalPadding: 16,
              contentPadding: const EdgeInsets.symmetric(horizontal: 20),
              onTap: () => Navigator.of(dialogContext).pop(ChatStartMethod.qr),
            ),
            ListTile(
              leading: const Icon(Icons.sms_outlined),
              title: Text(tr(dialogContext, 'startWithSms')),
              minVerticalPadding: 16,
              contentPadding: const EdgeInsets.symmetric(horizontal: 20),
              onTap: () => Navigator.of(dialogContext).pop(ChatStartMethod.sms),
            ),
          ],
        ),
      );
    },
  );
}
