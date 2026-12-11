import 'chat_menu_dialog.dart';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import 'qa_preview_access.dart';

import 'referral_screen.dart';
import 'app_language.dart';

import 'package:flutter/foundation.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

import 'ui_errors.dart';
import 'push_service.dart';
import 'push_platform.dart' as platform;
import 'chat_display_preferences.dart';
import 'account_deletion_screen.dart';
import 'translation_review_screen.dart';
import 'session_sign_out.dart';
import 'contact_name_settings.dart';
import 'contact_names.dart';
import 'contact_names_platform.dart';

class SettingsScreen extends StatefulWidget {
  final bool showNotifications;
  const SettingsScreen({super.key, this.showNotifications = false});
  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen>
    with WidgetsBindingObserver {
  final _pushChanges = ValueNotifier<int>(0);
  late final _profile = FirebaseFirestore.instance
      .collection('users')
      .doc(FirebaseAuth.instance.currentUser!.uid)
      .get();
  late final _contact = FirebaseFirestore.instance
      .collection('users')
      .doc(FirebaseAuth.instance.currentUser!.uid)
      .collection('private')
      .doc('contact')
      .get();
  String? _error;
  bool _busy = false;
  String _push = 'off';
  bool _pushLoading = true;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _readPush();
    if (widget.showNotifications) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _openPush();
      });
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _pushChanges.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && !_busy) _readPush();
  }

  Future<void> _readPush() async {
    try {
      final value = await PushService.state();
      if (mounted) {
        setState(() {
          _push = value;
          _pushLoading = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _pushLoading = false;
          _error = 'pushFailed';
        });
      }
    } finally {
      if (mounted) _pushChanges.value++;
    }
  }

  Future<void> _togglePush() async {
    if (_busy || _pushLoading) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    _pushChanges.value++;
    try {
      if (_push == 'enabled') {
        if (platform.appleMobile) return;
        await PushService.disable();
        if (mounted) setState(() => _push = 'off');
      } else {
        final value = await PushService.enable();
        if (mounted) setState(() => _push = value);
      }
    } catch (_) {
      if (mounted) setState(() => _error = 'pushFailed');
    } finally {
      if (mounted) {
        setState(() => _busy = false);
        _pushChanges.value++;
      }
    }
  }

  Future<void> _signOut() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await signOutSession(
        disableNotifications: PushService.disable,
        signOut: FirebaseAuth.instance.signOut,
      );
      if (mounted) {
        Navigator.pushNamedAndRemoveUntil(context, '/', (_) => false);
      }
    } catch (error) {
      if (mounted) setState(() => _error = errorKey(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _showDetails(String title, Widget child) async {
    if (!mounted) return;

    await showDialog<void>(
      context: context,
      barrierColor: const Color(0xAB101827),
      barrierDismissible: true,
      builder: (dialogContext) {
        return ChatMenuDialog(title: title, headline: null, child: child);
      },
    );
  }

  Future<void> _openAccount() async {
    if (!mounted) return;

    await showDialog<void>(
      context: context,
      barrierColor: const Color(0xAB101827),
      barrierDismissible: true,
      builder: (dialogContext) {
        Widget loading() {
          return const Padding(
            padding: EdgeInsets.symmetric(vertical: 24),
            child: Center(
              child: SizedBox(
                width: 24,
                height: 24,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            ),
          );
        }

        Widget failure(Object? error) => Text(
          tr(
            dialogContext,
            error == null ? 'guestConnectionError' : errorKey(error),
          ),
        );

        return FutureBuilder<DocumentSnapshot<Map<String, dynamic>>>(
          future: _profile,
          builder: (context, profileSnapshot) {
            final profile = profileSnapshot.data?.data();
            final profileLoading =
                profileSnapshot.connectionState == ConnectionState.waiting;
            final profileFailed =
                profileSnapshot.hasError ||
                (!profileLoading && profile == null);

            String? headline;
            if (profile != null) {
              final displayName = (profile['displayName'] as String?)?.trim();
              final username = (profile['username'] as String?)?.trim();

              if (displayName != null && displayName.isNotEmpty) {
                headline = displayName;
              } else if (username != null && username.isNotEmpty) {
                headline = username;
              }
            }

            return ChatMenuDialog(
              title: tr(context, 'account'),
              headline: headline,
              child: profileLoading
                  ? loading()
                  : profileFailed
                  ? failure(profileSnapshot.error)
                  : FutureBuilder<DocumentSnapshot<Map<String, dynamic>>>(
                      future: _contact,
                      builder: (context, contactSnapshot) {
                        final contactLoading =
                            contactSnapshot.connectionState ==
                            ConnectionState.waiting;
                        final contactFailed =
                            contactSnapshot.hasError ||
                            (!contactLoading && contactSnapshot.data == null);

                        if (contactLoading) {
                          return loading();
                        }

                        if (contactFailed) {
                          return failure(contactSnapshot.error);
                        }

                        final profileData = profile!;
                        final contact = contactSnapshot.data?.data();

                        final preferredLanguage =
                            (profileData['preferredLanguage'] as String?)
                                ?.trim();
                        final language = preferredLanguage == 'Korean'
                            ? tr(context, 'ko')
                            : preferredLanguage == 'Mongolian'
                            ? tr(context, 'mn')
                            : (preferredLanguage ?? '');

                        final phone =
                            (contact?['phoneE164'] as String?)?.trim() ?? '';

                        return Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            ProfileDetailRow(
                              icon: Icons.language,
                              label: tr(context, 'language'),
                              value: language,
                            ),
                            const Divider(),
                            if (phone.isNotEmpty)
                              ProfileDetailRow(
                                icon: Icons.phone_outlined,
                                label: tr(context, 'phone'),
                                value: profileDisplayPhone(phone),
                              ),
                          ],
                        );
                      },
                    ),
            );
          },
        );
      },
    );
  }

  void _openPush() => _showDetails(
    tr(context, 'pushTitle'),
    AnimatedBuilder(
      animation: _pushChanges,
      builder: (context, _) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (platform.appleMobile)
            ApplePushEnableControl(
              status: _push,
              busy: _busy || _pushLoading,
              onEnable: _togglePush,
            )
          else
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(tr(context, 'pushReception')),
              subtitle: Text(tr(context, 'pushDeviceOnly')),
              secondary: Icon(
                _push == 'enabled'
                    ? Icons.notifications_active
                    : Icons.notifications_off_outlined,
              ),
              value: _push == 'enabled',
              onChanged: _busy || _pushLoading || _push == 'unsupported'
                  ? null
                  : (_) => _togglePush(),
            ),
          if (_busy || _pushLoading) const LinearProgressIndicator(),
          Text(
            tr(
              context,
              _push == 'enabled'
                  ? 'pushEnabled'
                  : _push == 'denied'
                  ? 'pushDenied'
                  : _push == 'unsupported'
                  ? 'pushUnsupported'
                  : 'pushOff',
            ),
          ),
          const SizedBox(height: 8),
          Text(
            tr(context, 'pushTrial'),
            style: Theme.of(context).textTheme.bodySmall,
          ),
          if (_error == 'pushFailed')
            Text(
              tr(context, 'pushFailed'),
              style: const TextStyle(color: Colors.red),
            ),
        ],
      ),
    ),
  );

  void _showPage(Widget page) {
    showDialog<void>(
      context: context,
      barrierColor: const Color(0xAB101827),
      builder: (_) => Dialog(
        insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 28),
        clipBehavior: Clip.antiAlias,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460, maxHeight: 640),
          child: page,
        ),
      ),
    );
  }

  Future<void> _confirmSignOut() async {
    final result = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(tr(dialogContext, 'signOut')),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(tr(dialogContext, 'cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(tr(dialogContext, 'signOut')),
          ),
        ],
      ),
    );
    if (mounted && result == true) await _signOut();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(
        tr(context, 'settings'),
        style: const TextStyle(fontWeight: FontWeight.w800),
      ),
    ),
    body: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
          children: [
            _item(Icons.person_outline, tr(context, 'account'), _openAccount),
            _screenLanguageOption(),
            FutureBuilder(
              future:
                  Firebase.apps.isEmpty
                      ? null
                      : FirebaseAuth.instance.currentUser?.getIdTokenResult(),
              builder: (context, snapshot) {
                if (snapshot.data?.claims?['translationReviewer'] != true) {
                  return const SizedBox.shrink();
                }
                return _item(
                  Icons.fact_check_outlined,
                  '마도 전용 번역 검수',
                  () => _showPage(const TranslationReviewScreen()),
                );
              },
            ),
            if (androidContactsAvailable)
              _item(
                Icons.contacts_outlined,
                tr(context, 'contactNamesSettings'),
                () async {
                  final user = FirebaseAuth.instance.currentUser;
                  if (user == null) return;
                  final contacts = ContactNames.forAccount(user.uid);
                  if (!contacts.initialized) await contacts.initialize();
                  if (context.mounted)
                    await showContactNameSettings(context, contacts);
                },
              ),
            _item(
              Icons.card_giftcard_outlined,
              referralLabel(context),
              () => showReferralInviteDialog(context),
            ),
            _item(
              Icons.chat_bubble_outline,
              tr(context, 'messageDisplay'),
              () => _showDetails(
                tr(context, 'messageDisplay'),
                const ChatDisplaySettings(),
              ),
            ),
            _item(
              Icons.notifications_outlined,
              tr(context, 'pushTitle'),
              _openPush,
            ),
            if (qaPreviewAccess.allows(Uri.base))
              _item(Icons.system_update, _previewUpdateLabel, _openPreviewUpdate),
            const Divider(),
            _item(
              Icons.logout,
              tr(context, 'signOut'),
              _busy ? null : _confirmSignOut,
            ),
            _item(
              Icons.person_remove_outlined,
              tr(context, 'deletionTitle'),
              _busy ? null : () => _showPage(const AccountDeletionScreen()),
            ),
            if (_error != null && _error != 'pushFailed')
              Text(
                tr(context, _error!),
                style: const TextStyle(color: Colors.red),
              ),
          ],
        ),
      ),
    ),
  );

  static final _previewDownload = Uri.https(
    'drive.google.com',
    '/file/d/13Dy-Re0ZY6-trJo7GkJR5gG3NU4q-1po/view',
  );

  bool get _mongolian => Localizations.localeOf(context).languageCode == 'mn';

  String get _previewUpdateLabel => _mongolian ? 'Апп шинэчлэх' : '앱 업데이트';

  void _openPreviewUpdate() {
    final mongolian = _mongolian;
    _showDetails(
      _previewUpdateLabel,
      Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(mongolian ? 'Туршилтын хувилбар 2011' : '개발판 2011'),
          const SizedBox(height: 8),
          Text(mongolian
              ? 'Холбоос нээгдэхгүй бол хуулж аваад Chrome дээр нээнэ үү.'
              : '다운로드 화면이 열리지 않으면 링크를 복사해 크롬에서 열어 주세요.'),
          const SizedBox(height: 12),
          FilledButton(
            onPressed: () => launchUrl(_previewDownload, webOnlyWindowName: '_blank'),
            child: Text(mongolian ? 'Татах' : '다운로드 열기'),
          ),
          TextButton(
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: _previewDownload.toString()));
              if (!mounted) return;
              ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                content: Text(mongolian ? 'Холбоосыг хууллаа' : '업데이트 링크를 복사했습니다.'),
              ));
            },
            child: Text(mongolian ? 'Холбоос хуулах' : '링크 복사'),
          ),
        ],
      ),
    );
  }

  Widget _item(IconData icon, String title, VoidCallback? action) => ListTile(
    leading: Icon(icon),
    title: Text(title),
    trailing: const Icon(Icons.chevron_right),
    onTap: action,
  );

  Widget _screenLanguageOption() {
    final uid = LanguageScope.of(context).displayLanguageAccount;
    if (uid == null) return const SizedBox.shrink();
    return _item(
      Icons.language,
      tr(context, 'interfaceLanguage'),
      () => _showDetails(
        tr(context, 'interfaceLanguage'),
        _InterfaceLanguageOptions(uid: uid),
      ),
    );
  }
}

class _InterfaceLanguageOptions extends StatelessWidget {
  const _InterfaceLanguageOptions({required this.uid});

  final String uid;

  @override
  Widget build(BuildContext context) {
    final language = LanguageScope.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(tr(context, 'interfaceLanguageHelp')),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          children: [
            for (final item in const {'ko': '한국어', 'mn': 'Монгол хэл'}.entries)
              ChoiceChip(
                label: Text(item.value),
                selected: language.displayCode == item.key,
                onSelected: (_) async {
                  await language.selectDisplayLanguage(uid, item.key);
                  if (context.mounted) Navigator.pop(context);
                },
              ),
          ],
        ),
      ],
    );
  }
}

/// iPhone/iPad offers enabling only; permission remains under iOS control.
class ApplePushEnableControl extends StatelessWidget {
  final String status;
  final bool busy;
  final VoidCallback onEnable;
  const ApplePushEnableControl({
    super.key,
    required this.status,
    required this.busy,
    required this.onEnable,
  });
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text(tr(context, kIsWeb ? 'applePushHelp' : 'nativeApplePushHelp')),
      const SizedBox(height: 12),
      FilledButton.icon(
        onPressed: busy || status == 'enabled' || status == 'unsupported'
            ? null
            : onEnable,
        icon: Icon(
          status == 'enabled'
              ? Icons.check_circle_outline
              : Icons.notifications_active_outlined,
        ),
        label: Text(
          tr(context, status == 'enabled' ? 'pushEnabled' : 'pushEnable'),
        ),
      ),
    ],
  );
}
