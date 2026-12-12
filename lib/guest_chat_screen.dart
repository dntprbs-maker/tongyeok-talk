import 'referral_sms_stub.dart'
    if (dart.library.js_interop) 'referral_sms_web.dart'
    as sms;
import 'guest_name_dialog.dart';
import 'guest_summary.dart';
import 'chat_menu_dialog.dart';

import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:http/http.dart' as http;
import 'package:qr_flutter/qr_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import 'app_language.dart';
import 'chat_kind.dart';
import 'local_archive.dart';
import 'past_chats_screen.dart';
import 'message_bubble.dart';
import 'chat_screen.dart';
import 'read_receipts.dart';

const _guestBackendOverride = String.fromEnvironment('TONGYEOK_GUEST_BACKEND');
const _legacyGuestBackend =
    'https://asia-northeast3-tongyeok-talk-lab-20261024.cloudfunctions.net/rewardApi';
String get guestBackend =>
    _guestBackendOverride.isNotEmpty
        ? _guestBackendOverride
        : kIsWeb
        ? Uri.base.origin
        : _legacyGuestBackend;
Future<Map<String, dynamic>> guestApi(
  String action,
  Map<String, dynamic> body,
) async {
  final token = await FirebaseAuth.instance.currentUser!.getIdToken();
  final response = await http
      .post(
        Uri.parse('$guestBackend/guest-api/$action'),
        headers: {
          'Authorization': 'Bearer $token',
          'Content-Type': 'application/json',
        },
        body: jsonEncode(body),
      )
      .timeout(const Duration(seconds: 25));
  final result = decodeGuestResponse(response.bodyBytes);
  if (response.statusCode != 200) {
    throw StateError(result['error'] as String? ?? 'unavailable');
  }
  return result;
}

Map<String, dynamic> decodeGuestResponse(List<int> bytes) =>
    jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>;

DateTime? joinedGuestRoomExpiry(Map<String, dynamic>? room) {
  final name = room?['guestName'];
  final expiry = room?['expiresAt'];
  if (room?['status'] != 'active' ||
      name is! String ||
      name.trim().isEmpty ||
      expiry is! Timestamp) {
    return null;
  }
  return expiry.toDate();
}

String guestError(Object error) =>
    error is StateError && error.message == 'no_credit'
        ? 'creditNoBalance'
        : error is StateError && error.message == 'mongolian_member_required'
        ? 'guestPayerRequired'
        : error is StateError && error.message == 'session_closed'
        ? 'guestEnded'
        : error is StateError && error.message == 'pilot_only'
        ? 'guestPilotOnly'
        : 'guestConnectionError';

Future<void> showGuestInvite(
  BuildContext context, {
  bool smsOnly = false,
  bool memberOnly = false,
  String? recipient,
}) async {
  if (!smsOnly) {
    final confirmed = await showDialog<bool>(
      context: context,
      builder:
          (dialogContext) => AlertDialog(
            content: Image.asset(
              memberOnly
                  ? 'assets/images/qr-confirm-guide-ko.png'
                  : 'assets/images/qr-confirm-guide-mn.png',
              width: 280,
              fit: BoxFit.contain,
              semanticLabel: memberOnly
                  ? '확인을 누르면 나오는 화면을 대화 상대에게 보여주세요.'
                  : '«Батлах» товчийг дараад гарч ирэх дэлгэцийг ярилцах хүндээ үзүүлээрэй.',
            ),
            actions: [
              FilledButton(
                onPressed: () => Navigator.of(dialogContext).pop(true),
                child: Text(memberOnly ? '확인' : 'Батлах'),
              ),
            ],
          ),
    );
    if (confirmed != true || !context.mounted) return;
  }
  await showDialog<void>(
    context: context,
    barrierColor: const Color(0xAB101827),
    builder:
        (_) => GuestInviteScreen(
          smsOnly: smsOnly,
          recipient: recipient,
          memberOnly: memberOnly,
        ),
  );
}

class GuestInviteScreen extends StatefulWidget {
  final bool smsOnly;
  final bool memberOnly;
  final String? recipient;
  const GuestInviteScreen({
    super.key,
    this.smsOnly = false,
    this.recipient,
    this.memberOnly = false,
  });
  @override
  State<GuestInviteScreen> createState() => _GuestInviteScreenState();
}

class _GuestInviteScreenState extends State<GuestInviteScreen> with RouteAware {
  late final _ownerUid = FirebaseAuth.instance.currentUser!.uid;
  late final _invite = _createInvite();
  ModalRoute<void>? _route;
  StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>? _roomUpdates;
  String? _roomId;
  DateTime? _joinedRoomExpiry;
  String? _memberConversationId;
  String? _memberName;
  bool _openingChat = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of<void>(context);
    if (_route == route) return;
    chatRouteObserver.unsubscribe(this);
    _route = route;
    if (route != null) chatRouteObserver.subscribe(this, route);
  }

  @override
  void didPopNext() => scheduleMicrotask(_openJoinedChat);

  @override
  void dispose() {
    chatRouteObserver.unsubscribe(this);
    _roomUpdates?.cancel();
    super.dispose();
  }

  Future<Map<String, dynamic>> _createInvite() async {
    final ownerUid = _ownerUid;
    final invite = await guestApi(
      widget.memberOnly ? 'create-member' : 'create',
      {},
    );
    if (!mounted || FirebaseAuth.instance.currentUser?.uid != ownerUid) {
      return invite;
    }
    final id = invite['id'] as String;
    _roomId = id;
    _roomUpdates = FirebaseFirestore.instance
        .collection('guestRooms')
        .doc(id)
        .snapshots(includeMetadataChanges: true)
        .listen(
          (snapshot) {
            final room = snapshot.data();
            if (!snapshot.metadata.isFromCache &&
                room?['owner'] == ownerUid &&
                room?['status'] == 'member_joined') {
              _memberConversationId = room?['memberConversationId'] as String?;
              _memberName = room?['guestName'] as String?;
            }
            _joinedRoomExpiry =
                !snapshot.metadata.isFromCache &&
                        !snapshot.metadata.hasPendingWrites &&
                        room?['owner'] == ownerUid &&
                        room?['joinedAt'] is Timestamp
                    ? joinedGuestRoomExpiry(room)
                    : null;
            _openJoinedChat();
          },
          onError: (Object _) {
            _joinedRoomExpiry = null;
          },
        );
    return invite;
  }

  void _openJoinedChat() {
    final memberConversation = _memberConversationId;
    if (memberConversation != null) {
      _openChat(memberConversation, member: true);
      return;
    }
    final id = _roomId;
    if (id != null && _joinedRoomExpiry?.isAfter(DateTime.now()) == true) {
      _openChat(id);
    }
  }

  void _openChat(String id, {bool member = false}) {
    if (!mounted ||
        _openingChat ||
        _route?.isCurrent != true ||
        FirebaseAuth.instance.currentUser?.uid != _ownerUid) {
      return;
    }
    _openingChat = true;
    _roomUpdates?.cancel();
    _roomUpdates = null;
    Navigator.pushReplacement(
      context,
      MaterialPageRoute<void>(
        builder:
            (_) =>
                member
                    ? ChatScreen(
                      conversationId: id,
                      otherUserName: _memberName ?? '',
                    )
                    : GuestMemberChat(id: id),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<Map<String, dynamic>>(
    future: _invite,
    builder: (context, snapshot) {
      final invite = snapshot.data;
      if (invite == null || snapshot.hasError) {
        return ChatMenuDialog(
          title: tr(context, widget.smsOnly ? 'startWithSms' : 'startWithQr'),
          child:
              snapshot.hasError
                  ? Text(tr(context, guestError(snapshot.error!)))
                  : LinearProgressIndicator(
                    semanticsLabel: tr(context, 'guestInviteLoading'),
                  ),
        );
      }
      final origin = guestBackend;
      final link =
          '$origin/guest?room=${invite['id']}#invite=${invite['secret']}';
      return _inviteDialog(context, link, () async {
        final recipient = widget.recipient;
        if (recipient != null && sms.guestSmsToAvailable) {
          return sms.composeGuestSmsTo(recipient, link);
        }
        if (sms.guestSmsAvailable) return sms.composeGuestSms(link);
        return launchUrl(
          Uri(
            scheme: 'sms',
            path: widget.recipient?.replaceAll('-', ''),
            query:
                'body=${Uri.encodeComponent("안녕하세요. 통역톡에서 저와 문자로 대화해 주세요.\n아래 링크를 누르면 한국어로 대화할 수 있어요.\n\n$link")}',
          ),
          mode: LaunchMode.externalApplication,
        );
      });
    },
  );

  Widget _inviteDialog(
    BuildContext context,
    String link,
    Future<bool> Function() compose,
  ) {
    final bool smsOnly = widget.smsOnly;
    final theme = Theme.of(context);

    if (widget.memberOnly) {
      return ChatMenuDialog(
        title: tr(context, 'startWithQr'),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            QrImageView(data: link, size: 200, backgroundColor: Colors.white),
            Text(tr(context, 'memberQrScan'), textAlign: TextAlign.center),
          ],
        ),
      );
    }
    if (!smsOnly) {
      return Dialog.fullscreen(
        backgroundColor: const Color(0xFFFCF6F2),
        child: SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 20),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 430),
                child: Column(
                  children: [
                    Align(
                      alignment: Alignment.centerRight,
                      child: CloseButton(
                        onPressed: () => Navigator.of(context).pop(),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        border: Border.all(color: const Color(0xFF101F48)),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Column(
                        children: [
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: const Color(0xFF101F48),
                              borderRadius: BorderRadius.circular(14),
                            ),
                            child: const FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text.rich(
                                TextSpan(
                                  children: [
                                    TextSpan(text: '저와 '),
                                    TextSpan(
                                      text: '문자로 대화',
                                      style: TextStyle(
                                        color: Color(0xFFB8F4D4),
                                      ),
                                    ),
                                    TextSpan(text: '해 주세요.'),
                                  ],
                                ),
                                style: TextStyle(
                                  fontSize: 24,
                                  color: Colors.white,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                          ),
                          Image.asset(
                            'assets/images/qr-conversation.webp',
                            height: 138,
                            excludeFromSemantics: true,
                          ),
                          const SizedBox(height: 10),
                          Image.asset(
                            'assets/images/qr-invite-korean-guide.png',
                            width: double.infinity,
                            fit: BoxFit.contain,
                            semanticLabel: '저는 몽골어를 쓰고 서로 각자의 언어로 읽을 수 있어요. QR코드를 스캔하면 대화가 시작돼요.',
                          ),
                          const SizedBox(height: 10),
                          QrImageView(
                            data: link,
                            size: 180,
                            backgroundColor: Colors.white,
                            padding: const EdgeInsets.all(14),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    }

    return ChatMenuDialog(
      title: tr(context, smsOnly ? 'startWithSms' : 'startWithQr'),
      child: LayoutBuilder(
        builder: (context, constraints) {
          return SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (smsOnly &&
                    sms.guestSmsAvailable &&
                    !sms.guestSmsToAvailable &&
                    widget.recipient != null) ...[
                  Text(tr(context, 'pasteGuestRecipient')),
                  TextButton.icon(
                    onPressed:
                        () => Clipboard.setData(
                          ClipboardData(text: widget.recipient!),
                        ),
                    icon: const Icon(Icons.copy),
                    label: Text(
                      '${tr(context, 'copyGuestRecipient')}  ${widget.recipient}',
                    ),
                  ),
                ],
                ...[
                  FilledButton.icon(
                    onPressed: () async {
                      bool ok = false;
                      try {
                        ok = await compose();
                      } catch (_) {
                        ok = false;
                      }
                      if (!context.mounted) return;
                      if (!ok) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(tr(context, 'guestCopyFallback')),
                          ),
                        );
                      }
                    },
                    icon: const Icon(Icons.sms_outlined),
                    label: Text(tr(context, 'sendChatLink')),
                  ),
                  const SizedBox(height: 12),
                ],
                Align(
                  alignment: Alignment.center,
                  child: TextButton.icon(
                    onPressed: () async {
                      await Clipboard.setData(ClipboardData(text: link));
                      if (!context.mounted) return;
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text(tr(context, 'guestCopied'))),
                      );
                    },
                    icon: const Icon(Icons.link, size: 18),
                    label: Text(tr(context, 'copyChatLink')),
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  tr(context, 'guestAutoOpenHint'),
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 8),
                _GuestNotice(text: tr(context, 'guestMemberNotice')),
                Text(
                  tr(context, 'guestInviteExpiry'),
                  style: theme.textTheme.bodySmall,
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class GuestMemberChat extends StatefulWidget {
  final String id;
  const GuestMemberChat({super.key, required this.id});
  @override
  State<GuestMemberChat> createState() => _GuestMemberChatState();
}

class _GuestMemberChatState extends State<GuestMemberChat> {
  final _uid = FirebaseAuth.instance.currentUser!.uid;
  final _text = TextEditingController();
  final _scroll = ScrollController();
  Timer? _timer;
  Map<String, dynamic>? _room;
  String? _error, _lastSaved, _sendId, _sendText;
  bool _sending = false, _closing = false, _polling = false;
  bool _showReviewerLanguages = false;

  @override
  void initState() {
    super.initState();
    _poll();
    FirebaseAuth.instance.currentUser!.getIdTokenResult().then((token) {
      if (mounted && token.claims?['translationReviewer'] == true) {
        setState(() => _showReviewerLanguages = true);
      }
    }, onError: (Object _) {});
  }

  @override
  void dispose() {
    _timer?.cancel();
    _text.dispose();
    _scroll.dispose();
    super.dispose();
  }

  bool _endedHere = false, _allowExit = false, _askingName = false;
  bool get _ended => _endedHere || _room?['status'] == 'ended';
  String get _name =>
      (_room?['guestName'] as String? ?? '').isEmpty
          ? tr(context, 'guestWaiting')
          : guestListName(context, null, _room?['guestName'] as String?);

  Future<void> _closeFinishedChat() async {
    if (_askingName || _allowExit || !mounted) return;
    _askingName = true;
    try {
      if (_room?['isOwner'] == true &&
          (_room?['guestName'] as String? ?? '').isNotEmpty &&
          FirebaseAuth.instance.currentUser?.uid == _uid) {
        final name = await showDialog<String>(
          context: context,
          barrierColor: const Color(0xAB101827),
          builder: (_) => const GuestNameDialog(),
        );
        if (!mounted) return;
        if (FirebaseAuth.instance.currentUser?.uid == _uid) {
          await LocalArchive.instance.nameGuest(
            _uid,
            'guest:${widget.id}',
            name ?? '',
          );
        }
      }
      if (!mounted) return;
      setState(() => _allowExit = true);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && ModalRoute.of(context)?.isCurrent == true)
          Navigator.maybePop(context);
      });
    } catch (_) {
      if (mounted) setState(() => _error = 'archiveError');
    } finally {
      _askingName = false;
    }
  }

  Future<void> _poll() async {
    if (_polling || !mounted) return;
    _polling = true;
    _timer?.cancel();
    try {
      final room = await guestApi('read', {'id': widget.id});
      if (!mounted || FirebaseAuth.instance.currentUser?.uid != _uid) return;
      final changed = jsonEncode([room['status'], room['messages']]);
      if (changed != _lastSaved) {
        final rows =
            (room['messages'] as List)
                .map(
                  (m) => <String, dynamic>{
                    ...Map<String, dynamic>.from(m as Map),
                    'mine': m['sender'] == 'member',
                  },
                )
                .toList();
        if (rows.isNotEmpty) {
          await LocalArchive.instance.save(
            _uid,
            'guest:${widget.id}',
            room['guestName'] as String? ?? '',
            true,
            rows,
          );
        }
        if (room['status'] == 'ended' &&
            rows.isNotEmpty &&
            rows.every((m) => ['done', 'failed'].contains(m['status']))) {
          // Ack only after the durable transaction succeeds. Subsequent empty
          // server snapshots never overwrite the device's saved messages.
          await guestApi('ack', {
            'id': widget.id,
            'ids': rows.map((m) => m['id']).toList(),
          });
        }
        _lastSaved = changed;
      }
      if (!mounted) return;
      final nearBottom =
          !_scroll.hasClients || _scroll.position.extentAfter < 100;
      setState(() {
        _room = room;
        _error = null;
      });
      if (nearBottom) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (_scroll.hasClients) {
            _scroll.jumpTo(_scroll.position.maxScrollExtent);
          }
        });
      }
    } catch (e) {
      if (mounted) setState(() => _error = guestError(e));
    }
    _polling = false;
    if (mounted) _timer = Timer(const Duration(seconds: 4), _poll);
  }

  Future<void> _send() async {
    if (_sending || _text.text.trim().isEmpty || _text.text.runes.length > 50) {
      return;
    }
    final value = _text.text;
    if (_sendText != value) {
      _sendText = value;
      _sendId =
          List.generate(
            16,
            (_) =>
                Random.secure().nextInt(256).toRadixString(16).padLeft(2, '0'),
          ).join();
    }
    setState(() => _sending = true);
    try {
      await guestApi('send', {
        'id': widget.id,
        'text': value,
        'messageId': _sendId,
      });
      _sendId = null;
      _sendText = null;
      _text.clear();
      _timer?.cancel();
      await _poll();
    } catch (e) {
      if (mounted) setState(() => _error = guestError(e));
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _end() async {
    final accepted = await showDialog<bool>(
      context: context,
      builder:
          (context) => AlertDialog(
            title: Text(tr(context, 'guestEnd')),
            content: Text(tr(context, 'guestEndConfirm')),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: Text(tr(context, 'cancel')),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: Text(tr(context, 'guestEnd')),
              ),
            ],
          ),
    );
    if (accepted != true || !mounted) return;
    setState(() => _closing = true);
    try {
      await guestApi('end', {'id': widget.id});
      if (!mounted) return;
      setState(() => _endedHere = true);
      _timer?.cancel();
      await _poll();
    } catch (e) {
      if (mounted) setState(() => _error = guestError(e));
    } finally {
      if (mounted) setState(() => _closing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ended = _ended, active = !ended && _room?['status'] == 'active';
    final rows =
        (_room?['messages'] as List? ?? [])
            .map(
              (m) => <String, dynamic>{
                ...Map<String, dynamic>.from(m as Map),
                'mine': m['sender'] == 'member',
              },
            )
            .toList();
    return PopScope<void>(
      canPop: !ended && !_closing || _allowExit,
      onPopInvokedWithResult: (popped, _) {
        if (!popped && ended && !_closing) _closeFinishedChat();
      },
      child: Scaffold(
        appBar: AppBar(
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [Text(_name), const ChatKindBadge(guest: true)],
          ),
          actions: [
            TextButton(
              onPressed: ended || _closing ? null : _end,
              child: Text(
                tr(context, 'guestEnd'),
                style: const TextStyle(color: guestChatColor),
              ),
            ),
          ],
        ),
        body: Column(
          children: [
            _GuestNotice(text: tr(context, 'guestMemberNotice')),
            Row(
              children: [
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Text(
                      tr(context, 'currentChats'),
                      style: const TextStyle(
                        color: guestChatColor,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ),
                TextButton(
                  onPressed:
                      () => Navigator.push(
                        context,
                        MaterialPageRoute<void>(
                          builder:
                              (_) => SavedChatScreen(
                                room: 'guest:${widget.id}',
                                name: _name,
                                guest: true,
                              ),
                        ),
                      ),
                  child: Text(tr(context, 'pastChats')),
                ),
              ],
            ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.all(8),
                child: Text(
                  tr(context, _error!),
                  style: const TextStyle(color: Colors.red),
                ),
              ),
            if (_room == null) const LinearProgressIndicator(),
            Expanded(
              child:
                  ended
                      ? Center(child: Text(tr(context, 'closedWebNotice')))
                      : !active
                      ? Center(child: Text(tr(context, 'guestWaiting')))
                      : ListView.builder(
                        controller: _scroll,
                        padding: const EdgeInsets.all(16),
                        itemCount: rows.length,
                        itemBuilder: (context, i) {
                          final message = rows[i];
                          final source =
                              message['source'] == 'mn' ? 'mn' : 'ko';
                          return MessageBubble(
                            key: ValueKey(message['id']),
                            senderId: message['sender'] as String,
                            currentUserId: 'member',
                            showReviewerLanguages: _showReviewerLanguages,
                            originalText: message['original'] as String,
                            translatedText:
                                message['translation'] as String? ?? '',
                            sourceLang: source,
                            targetLang: source == 'ko' ? 'mn' : 'ko',
                            translationStatus: message['status'] as String,
                            timestamp: DateTime.fromMillisecondsSinceEpoch(
                              (message['time'] as num).toInt(),
                            ),
                          );
                        },
                      ),
            ),
            Padding(
              padding: const EdgeInsets.all(8),
              child: Text(
                tr(context, 'localSavedHint'),
                style: const TextStyle(fontSize: 11, color: Colors.grey),
              ),
            ),
            if (active)
              SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.all(10),
                  child: Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _text,
                          onChanged: (_) => setState(() {}),
                          minLines: 1,
                          maxLines: 4,
                          decoration: InputDecoration(
                            hintText: tr(context, 'message'),
                            counterText: '${_text.text.runes.length}/50',
                          ),
                        ),
                      ),
                      IconButton(
                        onPressed:
                            _sending ||
                                    _text.text.trim().isEmpty ||
                                    _text.text.runes.length > 50
                                ? null
                                : _send,
                        icon: const Icon(Icons.send, color: guestChatColor),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _GuestNotice extends StatelessWidget {
  final String text;
  const _GuestNotice({required this.text});
  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    margin: const EdgeInsets.all(12),
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: guestChatColor.withValues(alpha: .08),
      borderRadius: BorderRadius.circular(12),
    ),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Icon(Icons.info_outline, color: guestChatColor),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            text,
            style: const TextStyle(fontSize: 13, color: guestChatColor),
          ),
        ),
      ],
    ),
  );
}
