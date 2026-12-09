import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

import 'chat_service.dart';
import 'chat_screen.dart';
import 'auth_service.dart';
import 'phone_identity.dart';
import 'app_language.dart';
import 'ui_errors.dart';
import 'guest_chat_screen.dart';
import 'contact_names_platform.dart';

const _mobilePrefix = '010-';
const _emptyPhone = TextEditingValue(
  text: _mobilePrefix,
  selection: TextSelection.collapsed(offset: _mobilePrefix.length),
);

class _PhoneSearchFormatter extends TextInputFormatter {
  const _PhoneSearchFormatter();

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final input = newValue.text;
    if (!newValue.composing.isCollapsed ||
        !RegExp(r'^[0-9-]*$').hasMatch(input)) {
      return newValue;
    }
    if (input.isEmpty || (oldValue.text == _mobilePrefix && input == '010')) {
      return _emptyPhone;
    }
    final suffix = input.startsWith(_mobilePrefix)
        ? input.substring(_mobilePrefix.length)
        : input;
    final digits = suffix.replaceAll('-', '');
    final String formatted;
    if (digits.length == 11 && digits.startsWith('010')) {
      formatted =
          '${digits.substring(0, 3)}-${digits.substring(3, 7)}-${digits.substring(7)}';
    } else if (digits.length <= 8) {
      if (digits.length <= 4) {
        formatted = '$_mobilePrefix$digits';
      } else {
        formatted =
            '$_mobilePrefix${digits.substring(0, 4)}-${digits.substring(4)}';
      }
    } else {
      return newValue;
    }
    if (formatted == input) return newValue;
    return TextEditingValue(
      text: formatted,
      selection: TextSelection.collapsed(offset: formatted.length),
    );
  }
}

class NewConversationScreen extends StatefulWidget {
  final bool smsSearch;
  final bool allowGuest;
  final bool directSms;
  const NewConversationScreen({
    super.key,
    this.smsSearch = false,
    this.allowGuest = true,
    this.directSms = false,
  });
  @override
  State<NewConversationScreen> createState() => _NewConversationScreenState();
}

class _NewConversationScreenState extends State<NewConversationScreen> {
  final _phone = TextEditingController.fromValue(_emptyPhone);
  final List<Map<String, dynamic>> _selected = [];
  bool _group = false, _busy = false;
  String? _error;

  bool get _canPickPhone => kIsWeb
      ? androidContactsAvailable
      : defaultTargetPlatform == TargetPlatform.android;

  bool get _phoneConversation => widget.smsSearch && !widget.directSms;

  bool get _validPhone {
    try {
      PhoneIdentity.parseSearch(_phone.text);
      return true;
    } on FormatException {
      return false;
    }
  }

  Future<void> _pickPhone() async {
    if (_busy) return;
    try {
      final picked = kIsWeb
          ? await requestAndroidContacts({'op': 'pickPhone'})
          : await const MethodChannel('tongyeok/contacts')
                .invokeMethod<String>('pickPhone');
      if (!mounted || picked is! String) return;
      final phone = PhoneIdentity.parseSearch(picked).e164;
      final displayed = phone.startsWith('+8210')
          ? '010-${phone.substring(5, 9)}-${phone.substring(9)}'
          : phone;
      _phone.value = TextEditingValue(
        text: displayed,
        selection: TextSelection.collapsed(offset: displayed.length),
      );
      if (_phoneConversation) {
        setState(() => _error = null);
      } else {
        await _find();
      }
    } catch (_) {
      if (mounted) setState(() => _error = 'phoneSearchHelp');
    }
  }

  @override
  void dispose() {
    _phone.dispose();
    super.dispose();
  }

  String _name(Map<String, dynamic> data) =>
      data['displayName'] as String? ??
      data['username'] as String? ??
      tr(context, 'unknownUser');
  Future<void> _find() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      if (_group && _selected.length >= 10) {
        setState(() => _error = 'maxParticipants');
        return;
      }
      final phone = PhoneIdentity.parseSearch(_phone.text);
      if (widget.directSms) {
        await showGuestInvite(context, smsOnly: true, recipient: phone.e164);
        return;
      }
      final user = await AuthService().findByPhone(phone);
      if (!mounted) return;
      if (user == null) {
        if (widget.smsSearch && widget.allowGuest && !_group) {
          await showGuestInvite(context, smsOnly: true, recipient: phone.e164);
          return;
        }
        setState(() => _error = 'userNotFound');
        return;
      }
      if (user['uid'] == FirebaseAuth.instance.currentUser!.uid) {
        setState(() => _error = 'selfChat');
        return;
      }
      if (_group) {
        if (_selected.any((u) => u['uid'] == user['uid'])) {
          setState(() => _error = 'alreadyAdded');
          return;
        }
        setState(() => _selected.add(user));
        _phone.value = _emptyPhone;
      } else {
        final cid = await ChatService().createOrGetConversation(
          FirebaseAuth.instance.currentUser!.uid,
          user['uid'] as String,
        );
        if (mounted) {
          Navigator.pushReplacement(
            context,
            MaterialPageRoute<void>(
              builder: (_) =>
                  ChatScreen(conversationId: cid, otherUserName: _name(user)),
            ),
          );
        }
      }
    } catch (e) {
      if (mounted) {
        setState(
          () => _error = e is FormatException ? 'phoneSearchHelp' : errorKey(e),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _createGroup() async {
    if (_busy || _selected.isEmpty) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      var name = _selected.map(_name).join(', ');
      if (name.length > 100) name = name.substring(0, 100);
      final room = await FirebaseFirestore.instance
          .collection('conversations')
          .add({
            'participants': [
              FirebaseAuth.instance.currentUser!.uid,
              ..._selected.map((u) => u['uid']),
            ],
            'isGroup': true,
            'groupName': name,
            'lastMessage': '',
            'timestamp': FieldValue.serverTimestamp(),
          });
      if (mounted) {
        Navigator.pushReplacement(
          context,
          MaterialPageRoute<void>(
            builder: (_) =>
                ChatScreen(conversationId: room.id, otherUserName: name),
          ),
        );
      }
    } catch (e) {
      if (mounted) setState(() => _error = errorKey(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: _phoneConversation ? const Color(0xFFFCF6F2) : null,
    appBar: AppBar(
      backgroundColor: _phoneConversation ? const Color(0xFFFCF6F2) : null,
      title: Text(
        tr(
          context,
          _phoneConversation
              ? 'phoneConversationTitle'
              : widget.directSms
              ? 'sendChatLink'
              : 'newChat',
        ),
      ),
    ),
    body: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
        child: ListView(
          padding: const EdgeInsets.all(24),
          children: [
            if (_phoneConversation)
              DecoratedBox(
                decoration: BoxDecoration(
                  color: const Color(0xFFF4ECFA),
                  borderRadius: BorderRadius.circular(22),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: _fields(context),
                  ),
                ),
              )
            else
              ..._fields(context),
            if (_phoneConversation)
              Padding(
                padding: const EdgeInsets.only(top: 30),
                child: Image.asset(
                  'assets/images/phone-conversation.webp',
                  excludeFromSemantics: true,
                ),
              ),
          ],
        ),
      ),
    ),
  );

  List<Widget> _fields(BuildContext context) => [
    if (_canPickPhone && !_phoneConversation)
      OutlinedButton.icon(
        icon: const Icon(Icons.contacts_outlined),
        onPressed: _busy ? null : _pickPhone,
        label: Text(tr(context, 'selectChatContact')),
      ),
    if (widget.directSms) Text(tr(context, 'chatSmsNotice')),
    if (!widget.directSms && !_phoneConversation)
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: Text(tr(context, 'groupChat')),
        value: _group,
        onChanged: _busy ? null : (v) => setState(() => _group = v),
      ),
    if (!_phoneConversation) const SizedBox(height: 16),
    if (!widget.smsSearch && widget.allowGuest)
      OutlinedButton.icon(
        icon: const Icon(Icons.qr_code_2),
        label: Text(tr(context, 'guestInvite')),
        onPressed: () => showGuestInvite(context),
      ),
    if (!_phoneConversation) const SizedBox(height: 20),
    ExcludeSemantics(
      child: Text(
        tr(context, 'searchPhone'),
        style: Theme.of(context).textTheme.titleSmall,
      ),
    ),
    const SizedBox(height: 8),
    Semantics(
      label: tr(context, 'searchPhone'),
      child: TextField(
        key: const ValueKey('search-phone'),
        controller: _phone,
        onChanged: (_) {
          if (_phoneConversation || _error != null) {
            setState(() => _error = null);
          }
        },
        autofocus:
            !_phoneConversation &&
            (kIsWeb || defaultTargetPlatform != TargetPlatform.android),
        inputFormatters: const [_PhoneSearchFormatter()],
        enabled: !_busy,
        keyboardType: TextInputType.phone,
        onSubmitted: (_) {
          if (!_phoneConversation || _validPhone) _find();
        },
        decoration: InputDecoration(
          filled: _phoneConversation ? true : null,
          fillColor: _phoneConversation ? Colors.white : null,
          hintText: '1234-5678',
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 16,
            vertical: 18,
          ),
          constraints: const BoxConstraints(minHeight: 58),
        ),
      ),
    ),
    const SizedBox(height: 8),
    Text(
      tr(context, 'phoneSearchHelp'),
      style: Theme.of(context).textTheme.bodySmall
          ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
    ),
    const SizedBox(height: 20),
    if (_phoneConversation && _canPickPhone) ...[
      OutlinedButton.icon(
        icon: const Icon(Icons.contacts_outlined),
        onPressed: _busy ? null : _pickPhone,
        label: Text(tr(context, 'pickPhoneContact')),
        style: OutlinedButton.styleFrom(
          minimumSize: const Size.fromHeight(50),
          foregroundColor: const Color(0xFF505593),
        ),
      ),
      const SizedBox(height: 16),
    ],
    FilledButton(
      onPressed: _busy || (_phoneConversation && !_validPhone) ? null : _find,
      style: _phoneConversation
          ? FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(50),
              backgroundColor: const Color(0xFF53588F),
              foregroundColor: Colors.white,
            )
          : null,
      child: Text(
        tr(
          context,
          widget.directSms
              ? 'sendChatLink'
              : _group
              ? 'addParticipant'
              : 'startChat',
        ),
      ),
    ),
    if (_error != null)
      Padding(
        padding: const EdgeInsets.only(top: 16),
        child: Text(
          tr(context, _error!),
          style: TextStyle(color: Theme.of(context).colorScheme.error),
        ),
      ),
    if (_group) ...[
      const SizedBox(height: 20),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: _selected
            .map(
              (u) => InputChip(
                label: Text(_name(u)),
                deleteButtonTooltipMessage: tr(context, 'removeParticipant'),
                onDeleted: _busy
                    ? null
                    : () => setState(() => _selected.remove(u)),
              ),
            )
            .toList(),
      ),
      if (_selected.isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(top: 20),
          child: FilledButton.icon(
            onPressed: _busy ? null : _createGroup,
            icon: const Icon(Icons.group_add_outlined),
            label: Text(tr(context, 'createGroup')),
          ),
        ),
    ],
  ];
}
