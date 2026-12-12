import 'direct_chat_name_action.dart';
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:intl/intl.dart';

import 'message_bubble.dart';
import 'translation_report_api.dart';
import 'group_settings_screen.dart';
import 'app_language.dart';
import 'ui_errors.dart';
import 'read_receipts.dart';
import 'message_history.dart';
import 'safety_controls.dart';
import 'local_archive.dart';
import 'reward_ads_screen.dart';
import 'contact_aliases.dart';
import 'contact_names.dart';

class ChatScreen extends StatefulWidget {
  final String conversationId;
  final String otherUserName;

  const ChatScreen({
    super.key,
    required this.conversationId,
    required this.otherUserName,
  });

  @override
  ChatScreenState createState() => ChatScreenState();
}

class ChatScreenState extends State<ChatScreen>
    with WidgetsBindingObserver, RouteAware {
  final TextEditingController _messageController = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  final User _currentUser = FirebaseAuth.instance.currentUser!;
  late final _aliases = ContactAliases(_currentUser.uid);
  late final _contactNames = ContactNames.forAccount(_currentUser.uid);
  Stream<String?>? _aliasStream;
  String? _peerUid, _peerOriginalName;

  List<Map<String, dynamic>> _msgList = [];
  bool _isInitialLoad = true;
  bool _isGroupChat = false;
  bool _sending = false;
  final _confirmedOutgoingIds = <String>{};
  bool _selectingReport = false, _reportSending = false;
  final Set<String> _reportIds = {};
  int _messageLimit = 2000;
  Timestamp? _visibleThrough, _markedThrough;
  bool _marking = false;
  final Map<String, Timestamp> _receipts = {};
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _receiptSubscription;
  final Set<String> _retrying = {};
  ModalRoute<void>? _route;
  late final MessageHistory _history;
  String? _newestShown;
  String? _archiveRevision;
  bool _archiveSaving = false;
  String? _queuedArchiveRevision;
  List<Map<String, dynamic>>? _queuedArchiveRows;
  final Map<String, String> _creditTranslations = {};
  static const int _lowCreditThreshold = 10;
  bool _creditGate = false;
  bool _lowCreditShown = false;
  bool _emptyCreditShown = false;
  bool _creditDialogOpen = false;
  bool _creditCheckQueued = false;
  num? _spendable;
  StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>?
  _walletSubscription;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context);
    if (route != _route) {
      chatRouteObserver.unsubscribe(this);
      _route = route;
      if (route != null) chatRouteObserver.subscribe(this, route);
    }
  }

  @override
  void didPopNext() {
    _markVisibleRead();
    _recheckCreditGate();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _markVisibleRead();
  }

  Future<void> _markVisibleRead() async {
    final through = _visibleThrough;
    if (!mounted ||
        _marking ||
        through == null ||
        _route?.isCurrent != true ||
        (WidgetsBinding.instance.lifecycleState != null &&
            WidgetsBinding.instance.lifecycleState !=
                AppLifecycleState.resumed) ||
        (_markedThrough != null && through.compareTo(_markedThrough!) <= 0)) {
      return;
    }
    _marking = true;
    try {
      await ReadReceipts.mark(widget.conversationId, _currentUser.uid, through);
      _markedThrough = through;
    } catch (_) {
      // Keep unread intact on failure; reopening/reconnecting retries safely.
    } finally {
      _marking = false;
    }
    if (_markedThrough == through && _visibleThrough != through) {
      _markVisibleRead();
    }
  }

  bool _showReviewerLanguages = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _currentUser.getIdTokenResult().then((token) {
      if (mounted && token.claims?['translationReviewer'] == true) {
        setState(() => _showReviewerLanguages = true);
      }
    }, onError: (Object _) {});
    _history = MessageHistory(FirestoreMessageSource(widget.conversationId));
    _receiptSubscription = FirebaseFirestore.instance
        .collection('conversations')
        .doc(widget.conversationId)
        .collection('reads')
        .snapshots()
        .listen((snapshot) {
          if (!mounted) return;
          setState(() {
            _receipts.clear();
            for (final doc in snapshot.docs) {
              final value = doc.data()['readThrough'];
              if (doc.id != _currentUser.uid && value is Timestamp) {
                _receipts[doc.id] = value;
              }
            }
          });
        }, onError: (_) {});
    _fetchParticipantsAndLanguages().catchError((_) {}).whenComplete(() {
      if (mounted) {
        setState(() => _isInitialLoad = false);
      }
    });
    _loadCreditGate().catchError((_) {});
  }

  Future<void> _loadCreditGate() async {
    final profile =
        await FirebaseFirestore.instance
            .collection('users')
            .doc(_currentUser.uid)
            .get();
    final data = profile.data();
    if (data == null ||
        data['preferredLanguage'] != 'Mongolian' ||
        data['rewardAdEnabled'] != true ||
        !mounted) {
      return;
    }
    setState(() => _creditGate = true);
    _walletSubscription = FirebaseFirestore.instance
        .collection('translationWallets')
        .doc(_currentUser.uid)
        .snapshots()
        .listen(_onWalletSnapshot, onError: (_) {});
  }

  void _onWalletSnapshot(DocumentSnapshot<Map<String, dynamic>> snapshot) {
    if (!mounted || !_creditGate) return;
    final data = snapshot.data();
    final spendable =
        ((data?['balance'] as num? ?? 0) - (data?['reserved'] as num? ?? 0));
    setState(() => _spendable = spendable);
    if (spendable > 0) _emptyCreditShown = false;
    if (spendable > _lowCreditThreshold) _lowCreditShown = false;
    if (_creditDialogOpen || _route?.isCurrent != true) {
      _creditCheckQueued = true;
      return;
    }
    _evaluateCreditGate();
  }

  void _evaluateCreditGate() {
    if (!mounted || _creditDialogOpen || _route?.isCurrent != true) return;
    final spendable = _spendable;
    if (spendable == null) return;
    if (spendable <= 0) {
      if (!_emptyCreditShown) _showCreditDialog(depleted: true);
    } else if (spendable <= _lowCreditThreshold && !_lowCreditShown) {
      _showCreditDialog(depleted: false);
    }
  }

  void _recheckCreditGate() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted ||
          !_creditCheckQueued ||
          _creditDialogOpen ||
          _route?.isCurrent != true) {
        return;
      }
      _creditCheckQueued = false;
      _evaluateCreditGate();
    });
  }

  Future<void> _showCreditDialog({required bool depleted}) async {
    if (!mounted || _creditDialogOpen) return;
    _creditDialogOpen = true;
    if (depleted) {
      _emptyCreditShown = true;
    } else {
      _lowCreditShown = true;
    }
    try {
      await showDialog<void>(
        context: context,
        builder:
            (dialogContext) => AlertDialog(
              title: Text(
                tr(
                  dialogContext,
                  depleted ? 'chatNoCreditTitle' : 'chatLowCreditTitle',
                ),
              ),
              content: Text(
                depleted
                    ? tr(dialogContext, 'chatNoCreditBody')
                    : tr(dialogContext, 'chatLowCreditBody', {
                      'count': NumberFormat('0.###').format(_spendable ?? 0),
                    }),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(dialogContext),
                  child: Text(
                    tr(
                      dialogContext,
                      depleted ? 'chatCreditClose' : 'chatCreditContinue',
                    ),
                  ),
                ),
                FilledButton(
                  onPressed: () {
                    Navigator.pop(dialogContext);
                    Navigator.push<void>(
                      context,
                      MaterialPageRoute(
                        builder: (_) => const RewardAdsScreen(),
                      ),
                    );
                  },
                  child: Text(tr(dialogContext, 'adWatchCredits')),
                ),
              ],
            ),
      );
    } finally {
      _creditDialogOpen = false;
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    chatRouteObserver.unsubscribe(this);
    _receiptSubscription?.cancel();
    _walletSubscription?.cancel();
    _history.dispose();
    _scrollController.dispose();
    _messageController.dispose();
    super.dispose();
  }

  /// Called whenever screen metrics change (e.g. keyboard open/close).
  @override
  void didChangeMetrics() {
    super.didChangeMetrics();
    WidgetsBinding.instance.addPostFrameCallback((_) => _scrollToBottom());
  }

  Future<void> _fetchParticipantsAndLanguages() async {
    final convDoc =
        await FirebaseFirestore.instance
            .collection('conversations')
            .doc(widget.conversationId)
            .get();
    if (!convDoc.exists) return;

    final data = convDoc.data();
    if (data == null) return;

    _isGroupChat = (data['isGroup'] ?? false) as bool;
    final participants = List<String>.from(data['participants'] as List? ?? []);
    if (participants.length != 2) return;
    final profiles = await Future.wait(
      participants.map(
        (uid) => FirebaseFirestore.instance.collection('users').doc(uid).get(),
      ),
    );
    final peer = directChatPeer(data, _currentUser.uid);
    if (peer != null) {
      final profile =
          profiles.firstWhere((profile) => profile.id == peer).data();
      if (profile != null && profile['deleted'] != true) {
        _peerUid = peer;
        _peerOriginalName =
            profile['displayName'] as String? ?? profile['username'] as String?;
        _aliasStream = _aliases.watch(peer);
      }
    }
    final languages = <String>{};
    for (final profile in profiles) {
      final value = profile.data();
      if (value?['rewardAdEnabled'] != true) return;
      final language = value?['preferredLanguage'];
      if (language is String) languages.add(language);
    }
    if (languages.containsAll(['Korean', 'Mongolian'])) _messageLimit = 50;
  }

  Future<void> _sendMessage() async {
    if (_sending) return;
    final text = _messageController.text.trim();
    if (text.isEmpty) return;
    if (_creditGate && _spendable != null && _spendable! <= 0) {
      _showCreditDialog(depleted: true);
      return;
    }
    if ((_messageLimit == 50 ? text.runes.length : text.length) >
        _messageLimit) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            tr(
              context,
              _messageLimit == 50 ? 'adMessageTooLong' : 'messageTooLong',
            ),
          ),
        ),
      );
      return;
    }
    setState(() => _sending = true);
    try {
      final source = AppLanguage.instance.code;
      final room = FirebaseFirestore.instance
          .collection('conversations')
          .doc(widget.conversationId);
      final batch = FirebaseFirestore.instance.batch();
      final message = room.collection('messages').doc();
      batch.set(message, {
        'senderId': _currentUser.uid,
        'originalText': text,
        'translations': <String, String>{},
        'timestamp': FieldValue.serverTimestamp(),
        'sourceLang': source,
      });
      batch.update(room, {
        'lastMessage': text,
        'timestamp': FieldValue.serverTimestamp(),
      });
      await batch.commit();
      if (!mounted) return;
      _confirmedOutgoingIds.add(message.id);
      if (_confirmedOutgoingIds.length > MessageHistory.pageSize) {
        _confirmedOutgoingIds.remove(_confirmedOutgoingIds.first);
      }
      _messageController.clear();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(tr(context, errorKey(e)))));
      }
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  void _cancelReport() => setState(() {
    _selectingReport = false;
    _reportIds.clear();
  });

  Future<void> _reportTranslation() async {
    final selected = _reportIds.toList(growable: false);
    if (selected.isEmpty || _reportSending) return;
    setState(() => _reportSending = true);
    try {
      final confirmed = await showDialog<bool>(
        context: context,
        builder:
            (dialog) => AlertDialog(
              title: Text(tr(dialog, 'reportTranslation')),
              content: Text(tr(dialog, 'reportConversationConfirm')),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(dialog, false),
                  child: Text(tr(dialog, 'cancel')),
                ),
                FilledButton(
                  onPressed: () => Navigator.pop(dialog, true),
                  child: Text(tr(dialog, 'sendTranslationReport')),
                ),
              ],
            ),
      );
      if (confirmed != true || !mounted) return;
      await translationReportApi({
        'action': 'submit',
        'roomId': widget.conversationId,
        'messageIds': selected,
      });
      if (!mounted) return;
      _cancelReport();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(tr(context, 'translationReportSent'))),
      );
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(tr(context, 'reportConversationFailed'))),
        );
      }
    } finally {
      if (mounted) setState(() => _reportSending = false);
    }
  }

  Widget _reportBar() {
    final text =
        _selectingReport ? 'selectTranslationReport' : 'translationReportHint';
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 10, 12, 0),
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        border: Border.all(color: const Color(0xFFE5CF9F)),
        color: const Color(0xFFFFF4DC),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              tr(context, text),
              style: const TextStyle(color: Color(0xFF59421E)),
            ),
          ),
          const SizedBox(width: 8),
          ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: MediaQuery.sizeOf(context).width * 0.43,
            ),
            child: FilledButton(
              onPressed:
                  _selectingReport
                      ? (_reportIds.isEmpty || _reportSending
                          ? null
                          : _reportTranslation)
                      : () => setState(() => _selectingReport = true),
              child: Text(
                tr(
                  context,
                  _selectingReport
                      ? 'sendTranslationReport'
                      : 'reportTranslation',
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _retryTranslation(String messageId) async {
    if (!_retrying.add(messageId)) return;
    setState(() {});
    try {
      await FirebaseFirestore.instance
          .collection('conversations')
          .doc(widget.conversationId)
          .collection('translationRetries')
          .add({
            'messageId': messageId,
            'requestedBy': _currentUser.uid,
            'requestedAt': FieldValue.serverTimestamp(),
          });
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(tr(context, 'translationRequested'))),
        );
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(tr(context, errorKey(error)))));
      }
    } finally {
      _retrying.remove(messageId);
      if (mounted) setState(() {});
    }
  }

  void _scrollToBottom([int attempts = 5]) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _scrollController.hasClients) {
        _scrollController
            .animateTo(
              _scrollController.position.maxScrollExtent,
              duration: const Duration(milliseconds: 150),
              curve: Curves.easeOut,
            )
            .then((_) {
              // Variable-height bilingual bubbles refine the lazy list's extent
              // after layout. Follow the refined end, without a permanent loop.
              if (mounted &&
                  attempts > 0 &&
                  _scrollController.hasClients &&
                  _scrollController.position.extentAfter > 2) {
                _scrollToBottom(attempts - 1);
              }
            });
      }
    });
  }

  void _queueArchiveSave(String revision, List<Map<String, dynamic>> rows) {
    if (revision == _archiveRevision && !_archiveSaving) return;
    if (_archiveSaving) {
      if (revision != _archiveRevision) {
        _queuedArchiveRevision = revision;
        _queuedArchiveRows = rows;
      }
      return;
    }
    _archiveRevision = revision;
    _archiveSaving = true;
    LocalArchive.instance
        .save(
          _currentUser.uid,
          widget.conversationId,
          widget.otherUserName,
          false,
          rows,
        )
        .catchError((_) {
          // Leave the revision marked; retry only on the next changed render.
        })
        .whenComplete(() {
          _archiveSaving = false;
          final nextRevision = _queuedArchiveRevision;
          final nextRows = _queuedArchiveRows;
          _queuedArchiveRevision = null;
          _queuedArchiveRows = null;
          if (nextRevision != null && nextRows != null) {
            _queueArchiveSave(nextRevision, nextRows);
          }
        });
  }

  void _persistCreditTranslation(String id, String text) {
    if (text.isEmpty || _creditTranslations[id] == text) return;
    _creditTranslations[id] = text;
    LocalArchive.instance
        .translation(_currentUser.uid, widget.conversationId, id, text)
        .catchError((_) {
          if (_creditTranslations[id] == text) {
            _creditTranslations.remove(id);
          }
        });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      // Allows the chat to move above the keyboard
      resizeToAvoidBottomInset: true,
      // ADDED: Make the background a gradient
      body: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            colors: [Color(0xFFE4EBF3), Color(0xFFE4EBF3)],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
        ),
        child: SafeArea(
          child:
              _isInitialLoad
                  ? const Center(child: CircularProgressIndicator())
                  : Column(
                    children: [
                      _buildHeader(),
                      _reportBar(),
                      Expanded(child: _buildMessagesStream()),
                      if (_selectingReport)
                        TextButton(
                          onPressed: _reportSending ? null : _cancelReport,
                          child: Text(tr(context, 'cancel')),
                        )
                      else
                        _buildMessageInput(),
                    ],
                  ),
        ),
      ),
    );
  }

  Widget _buildHeader() {
    return Container(
      // ADDED: Slight frosted-white with boxShadow to make header stand out
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.75),
        boxShadow: [
          BoxShadow(
            color: Colors.black12,
            blurRadius: 4,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      padding: const EdgeInsets.symmetric(horizontal: 4.0, vertical: 2.0),
      child: Row(
        children: [
          IconButton(
            tooltip: tr(context, 'back'),
            icon: const Icon(Icons.arrow_back),
            onPressed: () => Navigator.pop(context),
          ),
          Expanded(child: _buildPeerTitle()),
          IconButton(
            tooltip: tr(context, 'chatDeliveryInfo'),
            icon: const Icon(Icons.info_outline, size: 21),
            onPressed:
                () => showDialog<void>(
                  context: context,
                  builder:
                      (context) => AlertDialog(
                        content: Text(tr(context, 'chatDeliveryNotice')),
                      ),
                ),
          ),
          IconButton(
            tooltip: tr(context, 'safetyTitle'),
            icon: const Icon(Icons.shield_outlined, size: 21),
            onPressed:
                () => Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder:
                        (_) => SafetyControls(
                          conversationId: widget.conversationId,
                        ),
                  ),
                ),
          ),
          if (_isGroupChat)
            IconButton(
              tooltip: tr(context, 'groupSettings'),
              icon: const Icon(Icons.settings),
              onPressed: () {
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder:
                        (_) => GroupSettingsScreen(
                          conversationId: widget.conversationId,
                        ),
                  ),
                );
              },
            ),
        ],
      ),
    );
  }

  Widget _buildPeerTitle() {
    final peer = _peerUid;
    final original = _peerOriginalName ?? widget.otherUserName;
    Widget name(String value) => Text(
      value,
      style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
      overflow: TextOverflow.ellipsis,
      maxLines: 1,
    );
    if (peer == null) return name(original);
    return ListenableBuilder(
      listenable: _contactNames,
      builder:
          (context, _) => StreamBuilder<String?>(
            stream: _aliasStream,
            builder:
                (context, snapshot) => DirectChatNameAction(
                  name: snapshot.data ?? _contactNames.name(peer) ?? original,
                  label: tr(context, 'contactAliasEdit'),
                  onEdit:
                      snapshot.connectionState == ConnectionState.waiting ||
                              snapshot.hasError
                          ? null
                          : () => showDialog<void>(
                            context: context,
                            barrierDismissible: false,
                            builder:
                                (_) => ContactAliasDialog(
                                  original: original,
                                  alias: snapshot.data,
                                  onSave:
                                      (alias) => _aliases.update(peer, alias),
                                  onPickContact:
                                      _contactNames.available
                                          ? () => _contactNames.pick(peer)
                                          : null,
                                  onClearContact:
                                      _contactNames.hasManual(peer)
                                          ? () => _contactNames.clear(peer)
                                          : null,
                                ),
                          ),
                ),
          ),
    );
  }

  Widget _buildMessagesStream() {
    return AnimatedBuilder(
      animation: _history,
      builder: (ctx, _) {
        if (!_history.ready) {
          return const SizedBox();
        }
        if (_history.error != null && _history.messages.isEmpty) {
          return Center(child: Text(tr(context, errorKey(_history.error!))));
        }
        final docs = _history.messages;
        if (docs.isEmpty) {
          return Center(child: Text(tr(context, 'noMessages')));
        }

        for (final doc in docs) {
          final value = doc.data()?['timestamp'];
          if (!doc.metadata.hasPendingWrites &&
              value is Timestamp &&
              (_visibleThrough == null ||
                  value.compareTo(_visibleThrough!) > 0)) {
            _visibleThrough = value;
          }
        }
        WidgetsBinding.instance.addPostFrameCallback((_) => _markVisibleRead());

        final previousNewest = _msgList.isEmpty ? null : _msgList.last;
        final nearBottom =
            !_scrollController.hasClients ||
            _scrollController.position.extentAfter < 100;

        // Build local list
        _msgList =
            docs.map((doc) {
              final data = doc.data()!;
              final senderId = data['senderId'] ?? '';
              final originalText = data['originalText'] ?? '';
              final ts = data['timestamp'] as Timestamp?;
              final dt = ts?.toDate() ?? DateTime.now();
              final sourceLang = data['sourceLang'] ?? 'ko';
              final translations =
                  data['translations'] as Map<String, dynamic>? ?? {};

              final isMe = senderId == _currentUser.uid;
              final targetLang = sourceLang == 'ko' ? 'mn' : 'ko';
              final translatedText = translations[targetLang] as String? ?? '';
              final status = data['translationStatus'] as String? ?? 'pending';
              final others =
                  _receipts.values
                      .where((value) => ts != null && value.compareTo(ts) >= 0)
                      .length;

              return {
                'senderId': senderId,
                'originalText': originalText,
                'translatedText': translatedText,
                'timestamp': dt,
                'sourceLang': sourceLang,
                'targetLang': targetLang,
                'id': doc.id,
                'translationStatus': status,
                'creditManaged': data['creditManaged'] == true,
                'sent':
                    !doc.metadata.hasPendingWrites ||
                    (isMe && _confirmedOutgoingIds.contains(doc.id)),
                'read': isMe && others > 0,
                'retryAllowed':
                    (data['translationAttempts'] as num? ?? 0) < 3 &&
                    status == 'failed',
              };
            }).toList();

        // Follow the latest message near the bottom when its translation
        // changes the row height or adds the language button.
        final newest = _msgList.last;
        final newestId = docs.last.id;
        final newestChanged =
            newestId != _newestShown ||
            previousNewest?['translationStatus'] !=
                newest['translationStatus'] ||
            previousNewest?['translatedText'] != newest['translatedText'];
        if (_newestShown == null || (nearBottom && newestChanged)) {
          _scrollToBottom();
        }
        _newestShown = newestId;

        _queueArchiveSave(
          _msgList
              .map(
                (message) =>
                    '${message['id']}|${message['translationStatus']}'
                    '|${message['translatedText']}|${message['sent']}',
              )
              .join(';'),
          _msgList
              .map(
                (message) => <String, dynamic>{
                  'id': message['id'],
                  'mine': message['senderId'] == _currentUser.uid,
                  'original': message['originalText'],
                  'translation': message['translatedText'],
                  'source': message['sourceLang'],
                  'status': message['translationStatus'],
                  'time':
                      (message['timestamp'] as DateTime).millisecondsSinceEpoch,
                },
              )
              .toList(),
        );
        return Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 600),
            child: ListView.builder(
              controller: _scrollController,
              physics: const AlwaysScrollableScrollPhysics(),
              itemCount: _msgList.length + 1,
              itemBuilder: (ctx, position) {
                if (position == 0) {
                  return Center(
                    child:
                        _history.loadingOlder
                            ? const Padding(
                              padding: EdgeInsets.all(12),
                              child: CircularProgressIndicator(),
                            )
                            : (_history.hasOlder || _history.pageError != null)
                            ? TextButton(
                              onPressed: _loadOlder,
                              child: Text(
                                tr(
                                  context,
                                  _history.pageError == null
                                      ? 'olderMessages'
                                      : 'historyRetry',
                                ),
                              ),
                            )
                            : const SizedBox(height: 8),
                  );
                }
                final index = position - 1;
                final msg = _msgList[index];
                final dt = msg['timestamp'] as DateTime;

                // Show day marker if new day
                Widget? dayMarker;
                if (index == 0) {
                  dayMarker = _buildDayMarker(dt);
                } else {
                  final prevDt = _msgList[index - 1]['timestamp'] as DateTime;
                  final isNewDay =
                      dt.year != prevDt.year ||
                      dt.month != prevDt.month ||
                      dt.day != prevDt.day;
                  if (isNewDay) {
                    dayMarker = _buildDayMarker(dt);
                  }
                }

                Widget buildBubble(String translation, String status) {
                  final id = msg['id'] as String;
                  final bubble = MessageBubble(
                    key: ValueKey(id),
                    senderId: msg['senderId'] as String,
                    currentUserId: _currentUser.uid,
                    showReviewerLanguages: _showReviewerLanguages,
                    originalText: msg['originalText'] as String,
                    translatedText: translation,
                    timestamp: dt,
                    sourceLang: msg['sourceLang'] as String?,
                    targetLang: msg['targetLang'] as String?,
                    translationStatus: status,
                    sent: msg['sent'] as bool,
                    read: msg['read'] as bool,
                    onRetry:
                        ((status == 'failed' &&
                                        (msg['creditManaged'] == true ||
                                            msg['retryAllowed'] == true)) ||
                                    (msg['translationStatus'] == 'pending' &&
                                        DateTime.now()
                                                .difference(dt)
                                                .inSeconds >
                                            60)) &&
                                !_retrying.contains(id)
                            ? () => _retryTranslation(id)
                            : null,
                  );
                  if (!_selectingReport ||
                      msg['senderId'] == _currentUser.uid ||
                      msg['targetLang'] != LanguageScope.of(context).code ||
                      status != 'done' ||
                      translation.trim().isEmpty)
                    return bubble;
                  return Row(
                    children: [
                      Checkbox(
                        value: _reportIds.contains(id),
                        semanticLabel: tr(context, 'selectTranslationReport'),
                        onChanged:
                            _reportSending
                                ? null
                                : (selected) {
                                  setState(() {
                                    if (selected == true &&
                                        _reportIds.length < 50) {
                                      _reportIds.add(id);
                                    } else if (selected == false) {
                                      _reportIds.remove(id);
                                    }
                                  });
                                },
                      ),
                      Expanded(child: bubble),
                    ],
                  );
                }

                final bubble =
                    msg['creditManaged'] == true
                        ? _CreditTranslation(
                          key: ValueKey(msg['id']),
                          access: FirebaseFirestore.instance
                              .collection('conversations')
                              .doc(widget.conversationId)
                              .collection('messages')
                              .doc(msg['id'] as String)
                              .collection('creditTranslations')
                              .doc(_currentUser.uid),
                          builder: buildBubble,
                          onTranslation:
                              (translation) => _persistCreditTranslation(
                                msg['id'] as String,
                                translation,
                              ),
                        )
                        : buildBubble(
                          msg['translatedText'] as String,
                          msg['translationStatus'] as String,
                        );

                if (dayMarker != null) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [dayMarker, bubble],
                  );
                } else {
                  return bubble;
                }
              },
            ),
          ),
        );
      },
    );
  }

  Future<void> _loadOlder() async {
    final oldExtent =
        _scrollController.hasClients
            ? _scrollController.position.maxScrollExtent
            : 0.0;
    final oldOffset =
        _scrollController.hasClients ? _scrollController.offset : 0.0;
    _history.retryGaps();
    await _history.loadOlder();
    if (!mounted) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scrollController.hasClients) return;
      final p = _scrollController.position;
      _scrollController.jumpTo(
        (oldOffset + p.maxScrollExtent - oldExtent).clamp(
          0.0,
          p.maxScrollExtent,
        ),
      );
    });
  }

  Widget _buildDayMarker(DateTime date) {
    final dayString = DateFormat(
      'y.M.d EEEE',
      AppLanguage.instance.code,
    ).format(date);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Center(
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 12),
          decoration: BoxDecoration(
            color: Colors.grey.shade300,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Text(
            dayString,
            style: const TextStyle(fontSize: 11, color: Colors.black54),
          ),
        ),
      ),
    );
  }

  Widget _buildMessageInput() {
    return Container(
      // ADDED: Slight frosted-white background & shadow for the bottom input bar
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.8),
        boxShadow: [
          BoxShadow(
            color: Colors.black12,
            blurRadius: 4,
            offset: const Offset(0, -2),
          ),
        ],
      ),
      padding: const EdgeInsets.fromLTRB(8, 4, 4, 4),
      child: Row(
        children: [
          Expanded(
            child: TextField(
              controller: _messageController,
              minLines: 1,
              maxLines: 4,
              decoration: InputDecoration(
                hintText: tr(context, 'message'),
                isDense: true,
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
              ),
              style: const TextStyle(fontSize: 15),
              buildCounter:
                  (
                    context, {
                    required currentLength,
                    required isFocused,
                    required maxLength,
                  }) =>
                      _messageLimit == 50 || currentLength >= 1800
                          ? Text('$currentLength/$maxLength')
                          : null,
              maxLength: _messageLimit,
              enabled: !_sending,
              onTap: _scrollToBottom,
            ),
          ),
          IconButton(
            tooltip: tr(context, 'send'),
            icon: const Icon(Icons.send),
            onPressed: _sending ? null : _sendMessage,
          ),
        ],
      ),
    );
  }
}

class _CreditTranslation extends StatefulWidget {
  const _CreditTranslation({
    super.key,
    required this.access,
    required this.builder,
    required this.onTranslation,
  });

  final DocumentReference<Map<String, dynamic>> access;
  final Widget Function(String translation, String status) builder;
  final void Function(String translation) onTranslation;

  @override
  State<_CreditTranslation> createState() => _CreditTranslationState();
}

class _CreditTranslationState extends State<_CreditTranslation> {
  String? _forwardedTranslation;
  late Stream<DocumentSnapshot<Map<String, dynamic>>> _updates =
      widget.access.snapshots();

  @override
  void didUpdateWidget(covariant _CreditTranslation oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.access != oldWidget.access) {
      _updates = widget.access.snapshots();
    }
  }

  @override
  Widget build(BuildContext context) => StreamBuilder(
    stream: _updates,
    builder: (context, snapshot) {
      final data = snapshot.data?.data();
      final translation = data?['translation'] as String? ?? '';
      if (translation.isNotEmpty && translation != _forwardedTranslation) {
        _forwardedTranslation = translation;
        widget.onTranslation(translation);
      }
      return widget.builder(
        translation,
        snapshot.hasError
            ? 'unavailable'
            : data?['status'] as String? ?? 'pending',
      );
    },
  );
}
