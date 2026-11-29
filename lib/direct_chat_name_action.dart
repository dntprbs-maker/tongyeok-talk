import 'package:flutter/material.dart';

class DirectChatNameAction extends StatelessWidget {
  const DirectChatNameAction({
    super.key,
    required this.name,
    required this.label,
    required this.onEdit,
  });

  final String name;
  final String label;
  final VoidCallback? onEdit;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final nameText = Text(
      name,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
    );
    final button = TextButton(
      onPressed: onEdit,
      style: TextButton.styleFrom(
        foregroundColor: colors.primary,
        backgroundColor: colors.primary.withValues(alpha: .08),
        minimumSize: const Size(48, 48),
        padding: const EdgeInsets.symmetric(horizontal: 6),
        textStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
      ),
      child: Text(label, textAlign: TextAlign.center),
    );
    return LayoutBuilder(
      builder: (context, box) {
        if (box.maxWidth < 150 ||
            MediaQuery.textScalerOf(context).scale(14) > 18) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              nameText,
              Align(alignment: Alignment.centerRight, child: button),
            ],
          );
        }
        return Row(
          children: [
            Expanded(child: nameText),
            const SizedBox(width: 4),
            ConstrainedBox(
              constraints: BoxConstraints(maxWidth: box.maxWidth - 48),
              child: button,
            ),
          ],
        );
      },
    );
  }
}
