import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'app_language.dart';
import 'chat_kind.dart';

String guestListName(
  BuildContext context,
  Map<String, dynamic>? saved,
  String? fallback,
) {
  final alias = saved?['alias'] as String?;
  final name = (alias ?? saved?['name'] as String? ?? fallback ?? '').trim();
  if (name.isEmpty || (alias == null && name == '손님'))
    return tr(context, 'unnamedGuest');
  return name;
}

class GuestRoomDetails extends StatelessWidget {
  final Map<String, dynamic>? saved;
  final int? lastSend;
  const GuestRoomDetails({super.key, this.saved, this.lastSend});
  @override
  Widget build(BuildContext context) {
    final preview = saved?['preview'] as Map?;
    final original = preview?['original'] as String? ?? '';
    final translated = preview?['translation'] as String? ?? '';
    final text =
        preview?['source'] == LanguageScope.of(context).displayCode ||
                translated.isEmpty
            ? original
            : translated;
    final timestamp = (saved?['time'] as num?)?.toInt() ?? 0;
    final latest =
        lastSend != null && lastSend! > timestamp ? lastSend! : timestamp;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (text.isNotEmpty)
          Text(text, maxLines: 1, overflow: TextOverflow.ellipsis),
        Wrap(
          spacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            const ChatKindBadge(guest: true),
            if (latest > 0)
              Text(
                DateFormat(
                  'yyyy.MM.dd HH:mm',
                ).format(DateTime.fromMillisecondsSinceEpoch(latest)),
                style: Theme.of(context).textTheme.bodySmall,
              ),
          ],
        ),
      ],
    );
  }
}
