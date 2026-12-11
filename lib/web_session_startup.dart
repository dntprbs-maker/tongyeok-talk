import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'app_language.dart';
import 'auth_service.dart';
import 'brand.dart';
import 'guest_summary.dart';
import 'local_archive.dart';
import 'qa_account_switcher.dart';
import 'startup_session.dart';
import 'ui_errors.dart';
import 'web_phone_frame.dart';

Future<void> enableWebChatCache() async {
  try {
    // The pinned FlutterFire web settings setter has no multi-tab option.
    // ignore: deprecated_member_use
    await FirebaseFirestore.instance.enablePersistence(
      const PersistenceSettings(synchronizeTabs: true),
    );
  } on FirebaseException catch (error) {
    // Firestore can still serve this session from memory in a restricted
    // browser. This exception only concerns opening IndexedDB.
    debugPrint('Firestore web cache unavailable (${error.code})');
  } catch (_) {
    // Some WebViews report storage restrictions as a browser exception.
    debugPrint('Firestore web cache unavailable');
  }
}

class WebSessionStartup extends StatefulWidget {
  const WebSessionStartup({super.key, required this.app});

  final Widget Function(bool signedIn, bool needsPhone, bool startAtSignIn) app;

  @override
  State<WebSessionStartup> createState() => _WebSessionStartupState();
}

class _WebSessionStartupState extends State<WebSessionStartup>
    with WidgetsBindingObserver {
  final _auth = FirebaseAuth.instance;
  late final StreamSubscription<User?> _authChanges;
  StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>? _reconnect;
  Stream<List<Map<String, dynamic>>>? _rooms;
  int _attempt = 0;
  User? _user;
  String? _runningUid;
  String? _error;
  Widget? _ready;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _authChanges = _auth.authStateChanges().listen(_start);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _authChanges.cancel();
    _reconnect?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _error == 'networkError') {
      _start(_auth.currentUser);
    }
  }

  bool _current(String uid, int attempt) =>
      mounted && _attempt == attempt && _auth.currentUser?.uid == uid;

  void _start(User? user) {
    if (!mounted) return;
    if (_ready != null) {
      if (_runningUid == user?.uid) return;
      // A sign-in from the welcome screen is completed by the existing
      // registration/login flow, which may still be creating its profile.
      if (_runningUid == null && user != null) {
        _runningUid = user.uid;
        return;
      }
      // Logout or a direct switch (including another tab) disposes all of
      // the previous account's routes, streams and cached widget state.
      _ready = null;
    }
    final attempt = ++_attempt;
    final adminLogin = user == null && takeAdminLoginRequest(_runningUid);
    _reconnect?.cancel();
    _reconnect = null;
    setState(() {
      _user = user;
      _runningUid = user?.uid;
      _error = null;
      _rooms =
          user != null && _auth.currentUser?.uid == user.uid
              ? LocalArchive.instance.rooms(user.uid)
              : null;
      if (user == null)
        _ready = KeyedSubtree(
          key: UniqueKey(),
          child: widget.app(false, false, adminLogin),
        );
    });
    if (user != null) unawaited(_verify(user, attempt));
  }

  Future<void> _verify(User user, int attempt) async {
    final uid = user.uid;
    final profile = FirebaseFirestore.instance.collection('users').doc(uid);
    const server = GetOptions(source: Source.server);
    try {
      final qaSession = isQaTestSession(user);
      final destination = await resolveStartupSession(
        uid: uid,
        currentUid:
            () =>
                mounted && _attempt == attempt ? _auth.currentUser?.uid : null,
        profileExistsOnServer: () async {
          final snapshot = await profile.get(server);
          return snapshot.exists && snapshot.data()?['deleted'] != true;
        },
        signOut: _auth.signOut,
        isQaSession: () => qaSession,
        hasPhoneOnServer: () => AuthService().hasRegisteredPhone(user, server),
      );
      // The auth stream handles sign-out and changes of account independently.
      if (!_current(uid, attempt) ||
          destination == StartupDestination.changedAccount)
        return;
      setState(() {
        _rooms = null;
        _ready = KeyedSubtree(
          key: ValueKey(uid),
          child: widget.app(
            true,
            destination == StartupDestination.phone,
            false,
          ),
        );
      });
    } catch (e) {
      if (!_current(uid, attempt)) return;
      final message = errorKey(e);
      setState(() {
        _error = message;
        if (message != 'networkError') _rooms = null;
      });
      if (message != 'networkError') return;
      // Let the SDK wake us when it has a server response again. Never use a
      // cached account or phone document as authorization for the live UI.
      _reconnect = profile
          .snapshots(includeMetadataChanges: true)
          .listen(
            (s) {
              if (!s.metadata.isFromCache &&
                  !s.metadata.hasPendingWrites &&
                  _current(uid, attempt)) {
                _start(user);
              }
            },
            onError: (Object e) {
              if (!_current(uid, attempt)) return;
              final key = errorKey(e);
              if (key != 'networkError')
                setState(() {
                  _error = key;
                  _rooms = null;
                });
            },
          );
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_ready != null) return _ready!;
    final owner = _user?.uid;
    return LanguageScope(
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        locale: Locale(AppLanguage.instance.displayCode),
        supportedLocales: const [Locale('ko'), Locale('mn')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        builder: webPhoneFrame,
        home: Scaffold(
          appBar: AppBar(title: const BrandBarTitle()),
          body: SafeArea(
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                if (_error == null) const LinearProgressIndicator(),
                if (_error != null)
                  Builder(
                    builder:
                        (context) => Column(
                          children: [
                            Text(tr(context, _error!)),
                            TextButton(
                              onPressed: () => _start(_auth.currentUser),
                              child: Text(tr(context, 'retry')),
                            ),
                            if (_error == 'permissionError' && owner != null)
                              TextButton(
                                onPressed: () async {
                                  if (_auth.currentUser?.uid == owner)
                                    await _auth.signOut();
                                },
                                child: Text(tr(context, 'signOut')),
                              ),
                          ],
                        ),
                  ),
                if (owner != null && _rooms != null)
                  StreamBuilder<List<Map<String, dynamic>>>(
                    key: ValueKey(owner),
                    stream: _rooms,
                    builder: (context, snapshot) {
                      if (_auth.currentUser?.uid != owner || snapshot.hasError)
                        return const SizedBox.shrink();
                      final names = (snapshot.data ??
                              const <Map<String, dynamic>>[])
                          .where((r) => r['uid'] == owner)
                          .take(12)
                          .map(
                            (r) =>
                                r['guest'] == true
                                    ? guestListName(context, r, null)
                                    : r['name'] as String? ?? '',
                          )
                          .where((name) => name.isNotEmpty);
                      if (names.isEmpty) return const SizedBox.shrink();
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const SizedBox(height: 18),
                          Text(
                            tr(context, 'pastChats'),
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                          for (final name in names)
                            ListTile(
                              contentPadding: EdgeInsets.zero,
                              title: Text(
                                name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                        ],
                      );
                    },
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
