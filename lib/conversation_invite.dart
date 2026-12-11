import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import 'app_language.dart';
import 'chat_screen.dart';
import 'guest_chat_screen.dart';
import 'recent_conversations_screen.dart';

class ConversationInvite extends StatefulWidget {
  const ConversationInvite({super.key, required this.link, required this.member});
  final Uri link;
  final bool member;

  static bool isMemberOnly(Uri? link) =>
      link?.queryParameters['room']?.startsWith('6d656d626572') ?? false;

  static Uri? fromAppLocation(Uri location) {
    final route = Uri.tryParse(location.fragment);
    if (route == null || route.path != '/joinInvite' || route.hasAuthority ||
        route.queryParameters.length != 2) return null;
    final room = route.queryParameters['room'];
    final secret = route.queryParameters['invite'];
    if (!RegExp(r'^[a-f0-9]{40}$').hasMatch(room ?? '') ||
        !RegExp(r'^[a-f0-9]{64}$').hasMatch(secret ?? '')) return null;
    return location.replace(path: '/guest', query: 'room=$room', fragment: 'invite=$secret');
  }

  @override
  State<ConversationInvite> createState() => _ConversationInviteState();
}

class _ConversationInviteState extends State<ConversationInvite> {
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _open());
  }

  Future<void> _open() async {
    if (!mounted) return;
    setState(() => _failed = false);
    try {
      final link = widget.link;
      if (!widget.member && ConversationInvite.isMemberOnly(link)) {
        Navigator.of(context).pushReplacementNamed('/auth');
        return;
      }
      if (!widget.member) {
        if (!await launchUrl(link, webOnlyWindowName: '_self')) {
          throw StateError('unavailable');
        }
        return;
      }
      final result = await guestApi('join-member', {
        'id': link.queryParameters['room'],
        'secret': link.fragment.substring('invite='.length),
      });
      if (!mounted) return;
      final title = result['peer'] as String?;
      Navigator.of(context).pushReplacement(MaterialPageRoute<void>(
        builder: (_) => ChatScreen(
          conversationId: result['conversationId'] as String,
          otherUserName: title == null || title.isEmpty
              ? tr(context, 'unknownUser') : title,
        ),
      ));
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(tr(context, 'startChat'))),
    body: Center(child: _failed
      ? Column(mainAxisSize: MainAxisSize.min, children: [
          Text(tr(context, 'guestConnectionError')),
          TextButton(onPressed: _open, child: Text(tr(context, 'historyRetry'))),
          if (widget.member)
            TextButton(
              onPressed: () => Navigator.of(context).pushReplacement(
                MaterialPageRoute<void>(builder: (_) => RecentConversationsScreen()),
              ),
              child: Text(tr(context, 'cancel')),
            ),
        ])
      : const CircularProgressIndicator()),
  );
}
