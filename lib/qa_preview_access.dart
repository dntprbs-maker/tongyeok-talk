import 'package:flutter/foundation.dart';

class QaPreviewAccess {
  const QaPreviewAccess({
    required this.enabled,
    required this.web,
    required this.host,
    required this.koreanUid,
    required this.mongolianUid,
  });

  static const trustedHost =
      'tongyeok-talk-lab-20261024--android2010-oqe1xgt8.web.app';
  final bool enabled;
  final bool web;
  final String host;
  final String koreanUid;
  final String mongolianUid;

  bool allows(Uri uri) =>
      enabled &&
      web &&
      host == trustedHost &&
      uri.scheme == 'https' &&
      uri.host == host &&
      uri.port == 443 &&
      uri.userInfo.isEmpty &&
      koreanUid.isNotEmpty &&
      mongolianUid.isNotEmpty &&
      koreanUid != mongolianUid;

  String? languageFor(Uri uri, String uid) {
    if (!allows(uri)) return null;
    if (uid == koreanUid) return 'ko';
    if (uid == mongolianUid) return 'mn';
    return null;
  }
}

const qaPreviewAccess = QaPreviewAccess(
  enabled: bool.fromEnvironment('TONGYEOK_DEVICE_QA_LOGIN'),
  web: kIsWeb,
  host: String.fromEnvironment('TONGYEOK_QA_PREVIEW_HOST'),
  koreanUid: String.fromEnvironment('TONGYEOK_DEV_KO_UID'),
  mongolianUid: String.fromEnvironment('TONGYEOK_DEV_MN_UID'),
);
