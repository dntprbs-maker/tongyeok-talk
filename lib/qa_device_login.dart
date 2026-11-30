import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';

import 'app_language.dart';
import 'firebase_options.dart';
import 'push_service.dart';
import 'qa_preview_access.dart';
import 'session_sign_out.dart';

class QaDeviceLogin extends StatelessWidget {
  const QaDeviceLogin({super.key});

  bool get _mn => AppLanguage.instance.displayCode == 'mn';

  @override
  Widget build(BuildContext context) {
    if (!qaPreviewAccess.allows(Uri.base)) return const SizedBox.shrink();
    return Wrap(
      alignment: WrapAlignment.center,
      spacing: 8,
      children: [
        OutlinedButton(
          onPressed: () => openQaDeviceLogin(context, 'ko'),
          child: Text(_mn ? 'Солонгос хяналт' : '한국어 검수'),
        ),
        OutlinedButton(
          onPressed: () => openQaDeviceLogin(context, 'mn'),
          child: Text(_mn ? 'Монгол хяналт' : '몽골어 검수'),
        ),
      ],
    );
  }
}

Future<FirebaseApp>? _verificationApp;

// Keep this temporary identity in memory, separate from both the active app
// session and the secondary app used for legacy phone account linking.
Future<String?> _verifyCredential(AuthCredential credential) async {
  final app =
      await (_verificationApp ??= Firebase.initializeApp(
        name: 'qaDeviceCredentialCheck',
        options: DefaultFirebaseOptions.currentPlatform,
      ));
  final verifier = FirebaseAuth.instanceFor(app: app);
  await verifier.setPersistence(Persistence.NONE);
  try {
    final candidate = await verifier.signInWithCredential(credential);
    return candidate.user?.uid;
  } finally {
    await verifier.signOut();
  }
}

Future<void> signInToVerifiedQaAccount({
  required String? sourceUid,
  required String targetUid,
  required String? Function() currentUid,
  required Future<String?> Function() verifyCredential,
  required Future<String?> Function() signIn,
  required Future<void> Function() disableNotifications,
}) async {
  if (currentUid() != sourceUid) throw StateError('Session changed');
  if (await verifyCredential() != targetUid)
    throw StateError('Unexpected account');
  if (currentUid() != sourceUid) throw StateError('Session changed');
  Future<void> commit() async {
    if (currentUid() != sourceUid) throw StateError('Session changed');
    if (await signIn() != targetUid || currentUid() != targetUid) {
      throw StateError('Session changed');
    }
  }

  if (sourceUid == null) {
    await commit();
  } else {
    await signOutSession(
      disableNotifications: disableNotifications,
      signOut: commit,
    );
  }
}

Future<void> openQaDeviceLogin(
  BuildContext context,
  String role, {
  String? sourceUid,
}) async {
  if (!qaPreviewAccess.allows(Uri.base) || (role != 'ko' && role != 'mn'))
    return;
  final auth = FirebaseAuth.instance;
  if (auth.currentUser?.uid != sourceUid) return;
  final uid =
      role == 'ko' ? qaPreviewAccess.koreanUid : qaPreviewAccess.mongolianUid;
  if (sourceUid != null &&
      (sourceUid == uid ||
          qaPreviewAccess.languageFor(Uri.base, sourceUid) == null))
    return;
  final mn = LanguageScope.of(context).displayCode == 'mn';
  final signedIn = await showQaPasswordPrompt(
    context,
    role: role,
    mn: mn,
    connect: (password) async {
      final credential = EmailAuthProvider.credential(
        email:
            role == 'ko'
                ? 'qa-ko-2010@dev.tongyeok.invalid'
                : 'qa-mn-2010@dev.tongyeok.invalid',
        password: password,
      );
      await signInToVerifiedQaAccount(
        sourceUid: sourceUid,
        targetUid: uid,
        currentUid: () => auth.currentUser?.uid,
        verifyCredential: () => _verifyCredential(credential),
        signIn:
            () async => (await auth.signInWithCredential(credential)).user?.uid,
        disableNotifications: PushService.disable,
      );
      try {
        await AppLanguage.instance.select(role);
      } catch (_) {
        // A display preference write must not undo a successful sign-in.
      }
    },
  );
  // An authenticated switch disposes the old navigator. WebSessionStartup
  // will check the destination profile and phone and build its own chat list.
  if (sourceUid == null &&
      signedIn == true &&
      context.mounted &&
      auth.currentUser?.uid == uid) {
    Navigator.of(
      context,
    ).pushNamedAndRemoveUntil('/recentConversations', (_) => false);
  }
}

Future<bool?> showQaPasswordPrompt(
  BuildContext context, {
  required String role,
  required bool mn,
  required Future<void> Function(String) connect,
}) => showDialog<bool>(
  context: context,
  barrierDismissible: false,
  builder: (_) => _QaPasswordDialog(role: role, mn: mn, connect: connect),
);

class _QaPasswordDialog extends StatefulWidget {
  const _QaPasswordDialog({
    required this.role,
    required this.mn,
    required this.connect,
  });

  final String role;
  final bool mn;
  final Future<void> Function(String) connect;

  @override
  State<_QaPasswordDialog> createState() => _QaPasswordDialogState();
}

class _QaPasswordDialogState extends State<_QaPasswordDialog> {
  final TextEditingController _password = TextEditingController();
  bool _busy = false;
  bool _error = false;

  @override
  void dispose() {
    _password.dispose();
    super.dispose();
  }

  Future<void> _connect() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = false;
    });
    try {
      await widget.connect(_password.text);
      if (mounted && ModalRoute.of(context)?.isCurrent == true) {
        Navigator.of(context).pop(true);
      }
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final mn = widget.mn;
    return PopScope<bool>(
      canPop: !_busy,
      child: AlertDialog(
        title: Text(
          tr(context, widget.role == 'ko' ? 'qaKorean' : 'qaMongolian'),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: _password,
              autofocus: true,
              obscureText: true,
              enabled: !_busy,
              decoration: InputDecoration(labelText: mn ? 'Нууц үг' : '비밀번호'),
              onSubmitted: (_) => _connect(),
            ),
            if (_error) ...[
              const SizedBox(height: 8),
              Text(
                mn
                    ? 'Алдаа гарлаа. Дахин оролдоно уу.'
                    : '오류가 발생했습니다. 다시 시도하세요.',
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ],
          ],
        ),
        actions: [
          TextButton(
            onPressed: _busy ? null : () => Navigator.of(context).pop(),
            child: Text(mn ? 'Болих' : '취소'),
          ),
          FilledButton(
            onPressed: _busy ? null : _connect,
            child:
                _busy
                    ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                    : Text(mn ? 'Холбох' : '연결'),
          ),
        ],
      ),
    );
  }
}
