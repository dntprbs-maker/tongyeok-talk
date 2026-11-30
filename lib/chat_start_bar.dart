import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'app_language.dart';
import 'chat_menu_dialog.dart';

enum ChatStartMethod { qr, sms }

class ChatStartBar extends StatelessWidget {
  const ChatStartBar({
    super.key,
    required this.onPressed,
    required this.onHeightChanged,
  });

  final VoidCallback onPressed;
  final ValueChanged<double> onHeightChanged;

  // The scrollable's trailing row can be brought completely above the button,
  // including at large text sizes where the label may occupy two lines.
  static double _maximumWidth(BuildContext context) {
    final available = MediaQuery.sizeOf(context).width - 32;
    return MediaQuery.textScalerOf(context).scale(16) > 20
        ? available
        : math.min(224, available);
  }

  static TextStyle? _labelStyle(BuildContext context) => Theme.of(
    context,
  ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700);

  static double clearance(double buttonHeight) => buttonHeight + 28;

  @override
  Widget build(BuildContext context) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (context.mounted && context.size != null) {
        onHeightChanged(context.size!.height);
      }
    });
    return ConstrainedBox(
      constraints: BoxConstraints(maxWidth: _maximumWidth(context)),
      child: FilledButton.icon(
        onPressed: onPressed,
        style: FilledButton.styleFrom(
          foregroundColor: Colors.white,
          backgroundColor: const Color(0xFF214EB3),
          elevation: 4,
          shadowColor: const Color(0x66223772),
          minimumSize: const Size(48, 52),
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
          shape: const StadiumBorder(),
          textStyle: _labelStyle(context),
        ),
        icon: const Icon(Icons.chat_bubble_outline, size: 22),
        label: Text(
          tr(context, 'startNewConversation'),
          textAlign: TextAlign.center,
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
