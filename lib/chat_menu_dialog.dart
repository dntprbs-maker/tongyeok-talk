import 'package:flutter/material.dart';

const Color _chatMenuBlue = Color(0xFF173DB1);

class ChatMenuDialog extends StatelessWidget {
  const ChatMenuDialog({
    super.key,
    required this.title,
    this.headline,
    required this.child,
  });

  final String title;
  final String? headline;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 28),
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      clipBehavior: Clip.hardEdge,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            _ChatMenuHeader(
              title: title,
              headline: headline,
              closeTooltip: MaterialLocalizations.of(context)
                  .closeButtonTooltip,
            ),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(20),
                child: child,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ChatMenuHeader extends StatelessWidget {
  const _ChatMenuHeader({
    required this.title,
    required this.headline,
    required this.closeTooltip,
  });

  final String title;
  final String? headline;
  final String closeTooltip;

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: _chatMenuBlue,
      child: Stack(
        clipBehavior: Clip.hardEdge,
        children: <Widget>[
          Positioned(
            right: -26,
            bottom: -42,
            child: ExcludeSemantics(
              child: IgnorePointer(
                child: Icon(
                  Icons.forum_outlined,
                  size: 108,
                  color: Color(0x30FFFFFF),
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 18, 4, 20),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        title,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          height: 1.25,
                        ),
                      ),
                      if (headline != null && headline!.isNotEmpty) ...<Widget>[
                        const SizedBox(height: 6),
                        Text(
                          headline!,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 32,
                            fontWeight: FontWeight.w800,
                            height: 1.15,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                IconButton(
                  tooltip: closeTooltip,
                  onPressed: () {
                    Navigator.maybePop(context);
                  },
                  color: Colors.white,
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class ProfileDetailRow extends StatelessWidget {
  const ProfileDetailRow({
    super.key,
    required this.icon,
    required this.label,
    required this.value,
  });

  final IconData icon;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      container: true,
      excludeSemantics: true,
      label: '$label: $value',
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Icon(icon, size: 22, color: _chatMenuBlue),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  label,
                  style: const TextStyle(
                    color: _chatMenuBlue,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    height: 1.3,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  value,
                  style: const TextStyle(
                    color: Color(0xFF1B1B1F),
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    height: 1.35,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

String profileDisplayPhone(String raw) {
  final String compact = raw.replaceAll(RegExp(r'[\s-]'), '');
  final RegExp domesticMobile = RegExp(r'^010\d{8}$');
  final RegExp internationalMobile = RegExp(r'^\+8210\d{8}$');

  String? digits;
  if (domesticMobile.hasMatch(compact)) {
    digits = compact;
  } else if (internationalMobile.hasMatch(compact)) {
    digits = '0${compact.substring(3)}';
  }

  if (digits == null) {
    return raw;
  }

  return '${digits.substring(0, 3)}-${digits.substring(3, 7)}-${digits.substring(7, 11)}';
}
