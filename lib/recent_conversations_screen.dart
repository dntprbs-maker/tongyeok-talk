import 'chat_start_bar.dart';
import 'movable_chat_switcher.dart';
import 'guest_chat_screen.dart';
import 'new_conversation_screen.dart';

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

import 'chat_screen.dart';
import 'app_language.dart';
import 'ui_errors.dart';
import 'read_receipts.dart';
import 'conversation_row_card.dart';
import 'notification_prompt.dart';
import 'notice_bell.dart';
import 'query_audit.dart';
import 'settings_screen.dart';
import 'translation_wallet.dart';
import 'reward_ad_service.dart';
import 'reward_ads_screen.dart';
import 'reward_platform.dart' as reward_platform;
import 'guest_rooms_list.dart';
import 'qa_account_switcher.dart';
import 'qa_preview_access.dart';
import 'account_switch_menu.dart';
import 'brand.dart';
import 'contact_aliases.dart';
import 'contact_name_settings.dart';
import 'contact_names.dart';
import 'contact_names_platform.dart';

import 'package:intl/intl.dart';

import 'referral_screen.dart';

class RecentConversationsScreen extends StatefulWidget {
  const RecentConversationsScreen({super.key});
  @override
  State<RecentConversationsScreen> createState() =>
      _RecentConversationsScreenState();
}

class _RecentConversationsScreenState extends State<RecentConversationsScreen>
    with WidgetsBindingObserver {
  double _startButtonHeight = 52;
  String? _registeredLanguage;
  final currentUser = FirebaseAuth.instance.currentUser!;
  late final _previewAccountLanguage = qaPreviewAccess.languageFor(
    Uri.base,
    currentUser.uid,
  );
  StreamSubscription<Map<String, String>>? _aliasSubscription;
  Map<String, String> _aliases = const {};
  late final _contactNames = ContactNames.forAccount(currentUser.uid);
  late final VoidCallback _stopContactReadyListener;
  Timer? _contactRefresh;
  bool _contactReady = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _contactNames.addListener(_contactNamesChanged);
    _stopContactReadyListener = onAndroidContactsReady(_setupContactNames);
    if (_contactNames.available) _setupContactNames();
    _aliasSubscription = ContactAliases(currentUser.uid).watchAll().listen(
      (aliases) {
        if (mounted) setState(() => _aliases = aliases);
      },
      onError: (Object error) {
        if (mounted && _aliases.isNotEmpty) setState(() => _aliases = const {});
      },
    );
    _stopRewardListener = reward_platform.listenAvailability(() {
      if (mounted) setState(() {});
    });
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      if (_contactNames.available) await _offerContactSetup();
      if (!mounted || FirebaseAuth.instance.currentUser?.uid != currentUser.uid)
        return;
      await showReferralAnnouncement(
        context,
        currentUser.uid,
        previewAccountLanguage: _previewAccountLanguage,
      );
      if (mounted) await _offerContactSetup();
    });
  }

  void _contactNamesChanged() {
    if (mounted) setState(() {});
  }

  void _setupContactNames() {
    if (!mounted || _contactReady) return;
    _contactReady = true;
    _contactRefresh = Timer.periodic(
      const Duration(minutes: 2),
      (_) => _contactNames.refresh(),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) => _offerContactSetup());
  }

  bool _offeringContacts = false;
  Future<void> _offerContactSetup() async {
    if (!mounted || _offeringContacts || !_contactNames.available) return;
    _offeringContacts = true;
    try {
      if (!_contactNames.initialized) await _contactNames.initialize();
      if (await _contactNames.needsSetup && mounted) {
        if (ModalRoute.of(context)?.isCurrent != true) return;
        await showContactNameSettings(context, _contactNames);
      }
      await _contactNames.refresh();
    } catch (_) {
      // Contact naming is optional. Leave the chat list usable.
    } finally {
      _offeringContacts = false;
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _offerContactSetup();
      _contactNames.refresh();
    }
  }

  final _names = <String, Future<Map<String, dynamic>?>>{};
  final _roomNames = <String, Future<String>>{};
  late final void Function() _stopRewardListener;
  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _stopContactReadyListener();
    _contactRefresh?.cancel();
    _contactNames.removeListener(_contactNamesChanged);
    _aliasSubscription?.cancel();
    _stopRewardListener();
    super.dispose();
  }

  late final _rewardProfile = FirebaseFirestore.instance
      .collection('users')
      .doc(currentUser.uid)
      .snapshots()
      .map((snapshot) {
        if (FirebaseAuth.instance.currentUser?.uid != currentUser.uid) {
          return snapshot;
        }
        final profile = snapshot.data();
        final language = profile?['preferredLanguage'];
        _registeredLanguage = language as String?;
        if ((profile?['canPickDisplayLanguage'] == true ||
                _previewAccountLanguage != null) &&
            (language == 'Korean' || language == 'Mongolian')) {
          AppLanguage.instance.useAccountLanguage(
            currentUser.uid,
            language == 'Mongolian' ? 'mn' : 'ko',
          );
        } else {
          AppLanguage.instance.keepAccountLanguageFor(
            _previewAccountLanguage == null ? null : currentUser.uid,
          );
        }
        return snapshot;
      });

  Widget _watchAdsButton() => FilledButton.icon(
    icon: const Icon(Icons.play_arrow_rounded, size: 18),
    label:
        LanguageScope.of(context).displayCode == 'ko'
            ? FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                tr(context, 'watchAds'),
                maxLines: 1,
                softWrap: false,
              ),
            )
            : Text(tr(context, 'watchAds'), textAlign: TextAlign.center),
    style: FilledButton.styleFrom(
      padding: const EdgeInsets.symmetric(horizontal: 10),
      minimumSize: const Size(0, 44),
      backgroundColor: const Color(0xFF0739E4),
      foregroundColor: Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
    ),
    onPressed:
        () => Navigator.push<void>(
          context,
          MaterialPageRoute(builder: (_) => const RewardAdsScreen()),
        ),
  );

  Widget _rewardSummary() =>
      StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
        stream: _rewardProfile,
        builder: (context, snapshot) {
          final profile = snapshot.data?.data();
          final enabled = profile?['rewardAdEnabled'] == true;
          final canWatch =
              rewardAdsSupported && (enabled || rewardPlaybackTest);
          return Container(
            margin: const EdgeInsets.fromLTRB(16, 12, 16, 12),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(
              color: const Color(0xFFEBF3FE),
              borderRadius: BorderRadius.circular(14),
            ),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final wallet = TranslationWallet(
                  compact: true,
                  balanceOnly: true,
                  showLeaderPass: profile?['preferredLanguage'] == 'Korean',
                );
                if (!canWatch) return wallet;
                final stacked =
                    constraints.maxWidth < 270 ||
                    MediaQuery.textScalerOf(context).scale(16) > 21;
                if (stacked) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      wallet,
                      const SizedBox(height: 8),
                      _watchAdsButton(),
                    ],
                  );
                }
                return Row(
                  children: [
                    Expanded(child: wallet),
                    const SizedBox(width: 8),
                    ConstrainedBox(
                      constraints: BoxConstraints(
                        maxWidth: constraints.maxWidth * 0.46,
                      ),
                      child: _watchAdsButton(),
                    ),
                  ],
                );
              },
            ),
          );
        },
      );
  late final _rooms =
      FirebaseFirestore.instance
          .collection('conversations')
          .where('participants', arrayContains: currentUser.uid)
          .orderBy('timestamp', descending: true)
          .snapshots();
  Future<void> _open(String route) async {
    await Navigator.pushNamed(context, route);
  }

  Future<void> _startConversation() async {
    final canInviteGuest = _registeredLanguage == 'Mongolian';
    final choice = await chooseChatStart(context);
    if (!mounted || choice == null) return;
    if (choice == ChatStartMethod.qr) {
      if (canInviteGuest) {
        await showGuestInvite(context);
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(tr(context, 'memberQrUnavailable'))),
        );
      }
    } else {
      await Navigator.push<void>(
        context,
        MaterialPageRoute<void>(
          builder:
              (_) => NewConversationScreen(
                smsSearch: true,
                allowGuest: canInviteGuest,
              ),
        ),
      );
    }
  }

  Future<String> _displayName(Map<String, dynamic> data) async {
    final group = data['groupName'] as String?;
    if (group != null && group.trim().isNotEmpty) return group;
    final names = <String>[];
    for (final uid in (data['participants'] as List).where(
      (id) => id != currentUser.uid,
    )) {
      final profile = await _names.putIfAbsent(uid as String, () async {
        auditQuery('profile_get');
        return (await FirebaseFirestore.instance
                .collection('users')
                .doc(uid)
                .get())
            .data();
      });
      names.add(
        profile?['displayName'] as String? ??
            profile?['username'] as String? ??
            AppLanguage.instance.text('unknownUser'),
      );
    }
    return names.isEmpty
        ? AppLanguage.instance.text('unknownUser')
        : names.join(', ');
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Colors.white,
    floatingActionButton: ChatStartBar(
      onPressed: _startConversation,
      onHeightChanged: (height) {
        if (mounted && height != _startButtonHeight) {
          setState(() => _startButtonHeight = height);
        }
      },
    ),
    floatingActionButtonLocation: FloatingActionButtonLocation.endFloat,
    appBar: AppBar(
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      title: const BrandBarTitle(),
      titleSpacing: 8,
      actionsPadding: const EdgeInsetsDirectional.only(end: 4),
      actions: [
        IconButtonTheme(
          data: IconButtonThemeData(
            style: IconButton.styleFrom(
              minimumSize: const Size(44, 48),
              padding: EdgeInsets.zero,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              IconButton(
                tooltip: tr(context, 'findPeople'),
                icon: const Icon(Icons.search),
                onPressed: () => _open('/newConversation'),
              ),
              IconButton(
                tooltip: tr(context, 'archiveSearch'),
                icon: const Icon(Icons.manage_search),
                onPressed: () => _open('/pastChats'),
              ),
              StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
                stream: _rooms,
                builder:
                    (context, snapshot) => ConversationNoticeBell(
                      uid: currentUser.uid,
                      revisions: {
                        for (final room
                            in snapshot.data?.docs ??
                                const <
                                  QueryDocumentSnapshot<Map<String, dynamic>>
                                >[])
                          room.id: room.data()['timestamp'] as Timestamp?,
                      },
                      onOpen:
                          () => Navigator.push<void>(
                            context,
                            MaterialPageRoute(
                              builder: (_) => const IncomingNoticesScreen(),
                            ),
                          ),
                    ),
              ),
              IconButton(
                tooltip: tr(context, 'settings'),
                icon: const Icon(Icons.settings_outlined),
                onPressed: () => _open('/settings'),
              ),
            ],
          ),
        ),
      ],
    ),
    body: SafeArea(
      top: false,
      child: _withReviewSwitcher(
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 700),
            child: CustomScrollView(
              slivers: [
                SliverToBoxAdapter(child: _rewardSummary()),
                GuestRoomsList(
                  builder:
                      (
                        savedRooms,
                      ) => StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
                        stream: _rooms,
                        builder: (context, snapshot) {
                          if (snapshot.hasError && savedRooms.isEmpty) {
                            return SliverToBoxAdapter(
                              child: Padding(
                                padding: const EdgeInsets.all(24),
                                child: Text(
                                  tr(context, errorKey(snapshot.error!)),
                                ),
                              ),
                            );
                          }
                          if (!snapshot.hasData && savedRooms.isEmpty) {
                            return const SliverToBoxAdapter(
                              child: Center(child: CircularProgressIndicator()),
                            );
                          }
                          final docs = snapshot.data?.docs ?? [];
                          final members = {for (final doc in docs) doc.id: doc};
                          final ids = orderConversationIds({
                            for (final doc in docs)
                              doc.id:
                                  (doc.data()['timestamp'] as Timestamp?)
                                      ?.millisecondsSinceEpoch ??
                                  0,
                          }, savedRooms);
                          if (_contactNames.available) {
                            final rooms = <String>[];
                            final peers = <String>{};
                            for (final room in docs) {
                              final peer = directChatPeer(
                                room.data(),
                                currentUser.uid,
                              );
                              if (peer != null) {
                                rooms.add(room.id);
                                peers.add(peer);
                              }
                            }
                            rooms.sort();
                            final orderedPeers = peers.toList()..sort();
                            WidgetsBinding.instance.addPostFrameCallback((_) {
                              if (!mounted) return;
                              _contactNames.loadManualNames(orderedPeers);
                              _contactNames.setRooms(rooms);
                            });
                          }
                          if (ids.isEmpty) {
                            return SliverPadding(
                              padding: const EdgeInsets.all(20),
                              sliver: SliverToBoxAdapter(
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 24,
                                    vertical: 40,
                                  ),
                                  decoration: BoxDecoration(
                                    color: Colors.white,
                                    borderRadius: BorderRadius.circular(24),
                                  ),
                                  child: Column(
                                    children: [
                                      const Icon(
                                        Icons.forum_outlined,
                                        size: 48,
                                        color: Color(0xFF7581CA),
                                      ),
                                      const SizedBox(height: 16),
                                      Text(
                                        tr(context, 'noChats'),
                                        textAlign: TextAlign.center,
                                      ),
                                      const SizedBox(height: 20),
                                      OutlinedButton.icon(
                                        onPressed:
                                            () => _open('/newConversation'),
                                        icon: const Icon(
                                          Icons.person_search_outlined,
                                        ),
                                        label: Text(tr(context, 'findPeople')),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            );
                          }
                          return SliverPadding(
                            padding: const EdgeInsets.symmetric(horizontal: 16),
                            sliver: SliverList.builder(
                              itemCount: ids.length,
                              findChildIndexCallback: (key) {
                                if (key is! ValueKey<String>) return null;
                                final index = ids.indexOf(key.value);
                                return index < 0 ? null : index;
                              },
                              itemBuilder: (context, index) {
                                final id = ids[index], room = members[id];
                                if (room == null)
                                  return KeyedSubtree(
                                    key: ValueKey(id),
                                    child: savedRooms[id]!.tile(context),
                                  );
                                final data = room.data();
                                return FutureBuilder<String>(
                                  key: ValueKey(room.id),
                                  future: _roomNames.putIfAbsent(
                                    '${room.id}/${data['groupName']}/${data['participants']}/${AppLanguage.instance.code}',
                                    () => _displayName(data),
                                  ),
                                  builder: (context, name) {
                                    final original =
                                        name.data ?? tr(context, 'unknownUser');
                                    final peer = directChatPeer(
                                      data,
                                      currentUser.uid,
                                    );
                                    final label =
                                        _aliases[peer] ??
                                        (peer == null
                                            ? null
                                            : _contactNames.name(peer)) ??
                                        original;
                                    return ChatRowCard(
                                      onTap:
                                          () => Navigator.push(
                                            context,
                                            MaterialPageRoute<void>(
                                              builder:
                                                  (_) => ChatScreen(
                                                    conversationId: room.id,
                                                    otherUserName: original,
                                                  ),
                                            ),
                                          ),
                                      child: ListTile(
                                        contentPadding:
                                            const EdgeInsets.symmetric(
                                              horizontal: 0,
                                              vertical: 4,
                                            ),
                                        minLeadingWidth: 24,
                                        horizontalTitleGap: 12,
                                        leading: UnreadAvatar(
                                          key: ValueKey('unread-${room.id}'),
                                          conversationId: room.id,
                                          uid: currentUser.uid,
                                          displayName: label,
                                          group: data['isGroup'] == true,
                                          bubbleIcon: true,
                                          messageRevision:
                                              data['timestamp'] as Timestamp?,
                                        ),
                                        title: Text(
                                          label,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                        subtitle:
                                            (data['lastMessage'] as String? ??
                                                        '')
                                                    .trim()
                                                    .isEmpty
                                                ? null
                                                : Padding(
                                                  padding:
                                                      const EdgeInsets.only(
                                                        top: 5,
                                                      ),
                                                  child: Text(
                                                    data['lastMessage']
                                                            as String? ??
                                                        '',
                                                    maxLines: 1,
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                  ),
                                                ),
                                        trailing:
                                            data['timestamp'] is Timestamp
                                                ? Text(
                                                  DateFormat(
                                                    'MM.dd HH:mm',
                                                    AppLanguage.instance.code,
                                                  ).format(
                                                    (data['timestamp']
                                                            as Timestamp)
                                                        .toDate()
                                                        .toLocal(),
                                                  ),
                                                  style: const TextStyle(
                                                    fontSize: 11,
                                                    color: Color(0xFF757D8B),
                                                  ),
                                                )
                                                : null,
                                      ),
                                    );
                                  },
                                );
                              },
                            ),
                          );
                        },
                      ),
                ),
                SliverToBoxAdapter(
                  child: SizedBox(
                    height: ChatStartBar.clearance(_startButtonHeight),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );

  Widget _withReviewSwitcher(Widget list) => Stack(
    fit: StackFit.expand,
    children: [
      list,
      Positioned.fill(
        left: 12,
        right: 12,
        top: 8,
        bottom: ChatStartBar.clearance(_startButtonHeight),
        child:
            LanguageScope.of(context).displayLanguageAccount ==
                        currentUser.uid &&
                    _previewAccountLanguage == null
                ? MovableChatSwitcher(
                  child: DisplayLanguageSwitcher(uid: currentUser.uid),
                )
                : QaAccountSwitcher(user: currentUser, movable: true),
      ),
    ],
  );
}

class ConversationHomeHeading extends StatelessWidget {
  final String displayName;
  final VoidCallback onNewChat;
  const ConversationHomeHeading({
    super.key,
    required this.displayName,
    required this.onNewChat,
  });
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        displayName.isEmpty
            ? tr(context, 'homeGreeting')
            : tr(context, 'helloName', {'name': displayName}),
        style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w800),
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
      ),
      const SizedBox(height: 8),
      Text(
        tr(context, 'homeSubtitle'),
        style: const TextStyle(color: Color(0xFF646B82), height: 1.5),
      ),
      const SizedBox(height: 18),
      SizedBox(
        width: double.infinity,
        child: FilledButton.icon(
          onPressed: onNewChat,
          icon: const Icon(Icons.add_comment_outlined),
          label: Text(tr(context, 'newChat')),
        ),
      ),
    ],
  );
}

class IncomingNoticesScreen extends StatefulWidget {
  const IncomingNoticesScreen({super.key});
  @override
  State<IncomingNoticesScreen> createState() => _IncomingNoticesScreenState();
}

class _IncomingNoticesScreenState extends State<IncomingNoticesScreen> {
  final currentUser = FirebaseAuth.instance.currentUser!;
  final _names = <String, Future<Map<String, dynamic>?>>{};
  late final _rooms =
      FirebaseFirestore.instance
          .collection('conversations')
          .where('participants', arrayContains: currentUser.uid)
          .orderBy('timestamp', descending: true)
          .snapshots();

  Future<String> _displayName(Map<String, dynamic> data) async {
    final group = data['groupName'] as String?;
    if (group != null && group.trim().isNotEmpty) return group;
    final names = <String>[];
    final participants = List<String>.from(data['participants'] as List? ?? []);
    for (final uid in participants.where((id) => id != currentUser.uid)) {
      final profile = await _names.putIfAbsent(uid, () async {
        auditQuery('profile_get');
        return (await FirebaseFirestore.instance
                .collection('users')
                .doc(uid)
                .get())
            .data();
      });
      names.add(
        profile?['displayName'] as String? ??
            profile?['username'] as String? ??
            AppLanguage.instance.text('unknownUser'),
      );
    }
    return names.isEmpty
        ? AppLanguage.instance.text('unknownUser')
        : names.join(', ');
  }

  Future<String> _senderName(String uid) async {
    final profile = await _names.putIfAbsent(uid, () async {
      auditQuery('profile_get');
      return (await FirebaseFirestore.instance
              .collection('users')
              .doc(uid)
              .get())
          .data();
    });
    return profile?['displayName'] as String? ??
        profile?['username'] as String? ??
        AppLanguage.instance.text('unknownUser');
  }

  final _notices = <String, Future<_IncomingNotice?>>{};
  String _combinedKey = '';
  Future<List<_IncomingNotice?>>? _combined;

  Future<_IncomingNotice?> _notice(
    String roomId,
    Map<String, dynamic> room,
    Timestamp? revision,
  ) {
    final key = '$roomId@${revision?.millisecondsSinceEpoch ?? 0}';
    return _notices.putIfAbsent(key, () => _loadNotice(roomId, room));
  }

  Future<_IncomingNotice?> _loadNotice(
    String roomId,
    Map<String, dynamic> room,
  ) async {
    final receipt = await ReadReceipts.ref(roomId, currentUser.uid).get();
    final through = receipt.data()?['readThrough'] as Timestamp?;
    Query<Map<String, dynamic>> query = FirebaseFirestore.instance
        .collection('conversations')
        .doc(roomId)
        .collection('messages')
        .orderBy('timestamp', descending: true)
        .limit(30);
    if (through != null) {
      query = query.where('timestamp', isGreaterThan: through);
    }
    auditQuery('incoming_notice_query');
    final result = await query.get();
    var docs =
        result.docs
            .where((d) => (d.data()['senderId'] as String?) != currentUser.uid)
            .toList();
    if (docs.isEmpty && result.size == 30) {
      final older =
          await ReadReceipts.unreadMessages(
            roomId,
            currentUser.uid,
            through,
          ).limit(1).get();
      docs = older.docs;
    }
    if (docs.isEmpty) return null;
    final message = docs.first.data();
    final senderId = message['senderId'] as String?;
    if (senderId == null) return null;
    return _IncomingNotice(
      roomName: await _displayName(room),
      senderName: await _senderName(senderId),
      text: message['originalText'] as String? ?? '',
      timestamp: message['timestamp'] as Timestamp?,
    );
  }

  Future<void> _openNotice(String roomId, String roomName) async {
    await Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder:
            (_) => ChatScreen(conversationId: roomId, otherUserName: roomName),
      ),
    );
    _notices.removeWhere((key, _) => key.startsWith('$roomId@'));
    if (mounted) setState(() => _combinedKey = '');
  }

  Widget _noticeTile(
    QueryDocumentSnapshot<Map<String, dynamic>> room,
    _IncomingNotice notice,
  ) {
    final data = room.data();
    return ListTile(
      leading: UnreadAvatar(
        key: ValueKey(room.id),
        conversationId: room.id,
        uid: currentUser.uid,
        displayName: notice.roomName,
        group: data['isGroup'] == true,
        messageRevision: data['timestamp'] as Timestamp?,
      ),
      title: Text(
        notice.senderName,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(fontWeight: FontWeight.w700),
      ),
      subtitle: Text(notice.text, maxLines: 2, overflow: TextOverflow.ellipsis),
      trailing:
          notice.timestamp == null
              ? null
              : Text(
                DateFormat(
                  'MM.dd HH:mm',
                  AppLanguage.instance.code,
                ).format(notice.timestamp!.toDate().toLocal()),
                style: const TextStyle(fontSize: 11, color: Color(0xFF757D8B)),
              ),
      onTap: () => _openNotice(room.id, notice.roomName),
    );
  }

  Widget _empty(BuildContext context) => Padding(
    padding: const EdgeInsets.all(32),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const Icon(
          Icons.notifications_none,
          size: 48,
          color: Color(0xFF7581CA),
        ),
        const SizedBox(height: 16),
        Text(tr(context, 'noticeEmpty'), textAlign: TextAlign.center),
      ],
    ),
  );
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(tr(context, 'noticesTitle')),
      actions: [
        IconButton(
          tooltip: tr(context, 'settings'),
          icon: const Icon(Icons.settings_outlined),
          onPressed:
              () => Navigator.push(
                context,
                MaterialPageRoute<void>(
                  builder: (_) => const SettingsScreen(showNotifications: true),
                ),
              ),
        ),
      ],
    ),
    body: Column(
      children: [
        const Padding(
          padding: EdgeInsets.fromLTRB(16, 12, 16, 0),
          child: NotificationPrompt(canDismiss: false),
        ),
        Expanded(
          child: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
            stream: _rooms,
            builder: (context, snapshot) {
              if (snapshot.hasError) {
                return Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text(tr(context, errorKey(snapshot.error!))),
                );
              }
              if (!snapshot.hasData) {
                return const Center(child: CircularProgressIndicator());
              }
              final docs = snapshot.data!.docs;
              if (docs.isEmpty) return _empty(context);
              final signature = docs
                  .map(
                    (d) =>
                        '${d.id}@${(d.data()['timestamp'] as Timestamp?)?.millisecondsSinceEpoch ?? 0}',
                  )
                  .join('|');
              if (signature != _combinedKey) {
                _combinedKey = signature;
                _combined = Future.wait(<Future<_IncomingNotice?>>[
                  for (final room in docs)
                    _notice(
                      room.id,
                      room.data(),
                      room.data()['timestamp'] as Timestamp?,
                    ),
                ]);
              }
              return FutureBuilder<List<_IncomingNotice?>>(
                future: _combined,
                builder: (context, all) {
                  if (all.connectionState != ConnectionState.done) {
                    return const Center(child: CircularProgressIndicator());
                  }
                  if (all.hasError) {
                    return Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Text(tr(context, errorKey(all.error!))),
                      ),
                    );
                  }
                  final notices = all.data ?? const <_IncomingNotice?>[];
                  final rows = <Widget>[
                    for (var i = 0; i < docs.length && i < notices.length; i++)
                      if (notices[i] != null) _noticeTile(docs[i], notices[i]!),
                  ];
                  if (rows.isEmpty) return Center(child: _empty(context));
                  return ListView(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 8,
                    ),
                    children: rows,
                  );
                },
              );
            },
          ),
        ),
      ],
    ),
  );
}

class _IncomingNotice {
  final String roomName, senderName, text;
  final Timestamp? timestamp;
  const _IncomingNotice({
    required this.roomName,
    required this.senderName,
    required this.text,
    required this.timestamp,
  });
}
