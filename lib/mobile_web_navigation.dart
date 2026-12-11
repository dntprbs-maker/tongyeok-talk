import 'package:flutter/foundation.dart';

const socialLocalPreview =
    kDebugMode && bool.fromEnvironment('TONGYEOK_SOCIAL_LOCAL_PREVIEW');

const _androidPreviewHost = String.fromEnvironment('TONGYEOK_ANDROID_PREVIEW_HOST');
const _publishedHost = 'tongyeok-talk-lab-20261024.web.app';

String get mobileTongyeokHost {
  const build = String.fromEnvironment('TONGYEOK_BUILD_NUMBER');
  if (defaultTargetPlatform == TargetPlatform.iOS && build == '3011') {
    // TestFlight 3011 shares the same hosted QA features as Android 2011.
    return 'tongyeok-talk-lab-20261024--android2010-oqe1xgt8.web.app';
  }
  if (kDebugMode &&
      defaultTargetPlatform == TargetPlatform.android &&
      RegExp(r'^tongyeok-talk-lab-20261024--android(?:2009|2010)-[a-z0-9]+\.web\.app$')
          .hasMatch(_androidPreviewHost)) {
    return _androidPreviewHost;
  }
  return _publishedHost;
}

bool isTongyeokMobilePage(Uri uri) =>
    uri.scheme == 'https' &&
    (uri.host == _publishedHost || uri.host == mobileTongyeokHost) &&
    !uri.hasPort &&
    uri.userInfo.isEmpty &&
    (uri.path == '/mobile' || uri.path.startsWith('/mobile/'));

Uri? validatedConversationInvite(Uri? uri) {
  if (uri == null ||
      uri.scheme != 'https' ||
      uri.host != mobileTongyeokHost ||
      uri.hasPort ||
      uri.userInfo.isNotEmpty ||
      uri.path != '/guest' ||
      !RegExp(r'^room=[a-f0-9]{40}$').hasMatch(uri.query) ||
      !RegExp(r'^invite=[a-f0-9]{64}$').hasMatch(uri.fragment)) {
    return null;
  }
  return uri;
}

/// The embedded app may navigate only within the deployed application path.
/// This check is shared by navigation and any future native bridge: allowing
/// JavaScript for a page does not grant arbitrary pages access to app features.
bool isTrustedTongyeokPage(Uri uri) {
  if (socialLocalPreview &&
      uri.scheme == 'http' &&
      uri.host == '127.0.0.1' &&
      uri.port == 8768 &&
      uri.userInfo.isEmpty) {
    return true;
  }
  if (isTongyeokMobilePage(uri)) return true;
  const root = '/tongyeok-talk';
  return uri.scheme == 'https' &&
      uri.host.toLowerCase() == 'dntprbs-maker.github.io' &&
      !uri.hasPort &&
      uri.userInfo.isEmpty &&
      (uri.path == root || uri.path.startsWith('$root/'));
}
