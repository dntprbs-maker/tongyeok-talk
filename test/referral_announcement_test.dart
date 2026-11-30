import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:bridgechat/app_language.dart';
import 'package:bridgechat/referral_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _DelayedPoster extends CachingAssetBundle {
  _DelayedPoster(this.asset);
  final String asset;
  final requested = Completer<void>();
  final release = Completer<void>();

  @override
  Future<ByteData> load(String key) async {
    if (key == asset) {
      if (!requested.isCompleted) requested.complete();
      await release.future;
      return ByteData.sublistView(
        base64Decode(
          'iVBORw0KGgoAAAANSUhEUgAAAAQAAAAECAYAAACp8Z5+AAAAFUlEQVR4nGPU1Q79z4AEmJA5xAkAAG2GAbSMOnT7AAAAAElFTkSuQmCC',
        ),
      );
    }
    if (key == 'AssetManifest.bin') {
      return const StandardMessageCodec().encodeMessage(<String, Object?>{})!;
    }
    return rootBundle.load(key);
  }
}

void main() {
  for (final role in ['ko', 'mn']) {
    testWidgets(
      '$role returning QA account uses its saved display language before its profile arrives',
      (tester) async {
        final languages = AppLanguage.instance;
        final uid = 'returning-$role';
        final display = role == 'ko' ? 'mn' : 'ko';
        final mn = display == 'mn';
        final artwork =
            mn
                ? 'assets/images/referral-announcement-mn.png'
                : 'assets/images/referral-announcement.png';
        final bundle = _DelayedPoster(artwork);
        SharedPreferences.setMockInitialValues({
          'tongyeok.language': role,
          'tongyeok.displayLanguage.$uid': display,
        });
        await languages.initialize();
        languages.keepAccountLanguageFor(null);
        addTearDown(() => languages.keepAccountLanguageFor(null));
        expect(languages.displayCode, role);
        late BuildContext page;
        await tester.pumpWidget(
          LanguageScope(
            child: MaterialApp(
              home: DefaultAssetBundle(
                bundle: bundle,
                child: Builder(
                  builder: (context) {
                    page = context;
                    return const Scaffold();
                  },
                ),
              ),
            ),
          ),
        );

        unawaited(
          showReferralAnnouncement(page, uid, previewAccountLanguage: role),
        );
        await tester.pump();
        expect(bundle.requested.isCompleted, isTrue);
        expect(find.byType(Dialog), findsNothing);
        bundle.release.complete();
        await tester.pump();
        await tester.runAsync(
          () => precacheImage(AssetImage(artwork, bundle: bundle), page),
        );
        await tester.pumpAndSettle();
        void expectMatchingLanguage() {
          expect(
            (tester.widget<Image>(find.byType(Image)).image as AssetImage)
                .assetName,
            artwork,
          );
          expect(find.text(mn ? 'Найз нэмэх' : '친구 추가하기'), findsOneWidget);
          expect(
            find.textContaining(mn ? 'хоёулаа' : '두 분 모두'),
            findsOneWidget,
          );
          expect(languages.displayCode, display);
          expect(languages.code, role);
        }

        expectMatchingLanguage();
        // Match the empty cache event and later account profile from Firestore.
        languages.keepAccountLanguageFor(uid);
        languages.useAccountLanguage(uid, role);
        await tester.pumpAndSettle();
        expectMatchingLanguage();
        await tester.tap(find.byIcon(Icons.close));
        await tester.pumpAndSettle();
      },
    );
  }
  for (final language in ['ko', 'mn']) {
    testWidgets('$language shows poster and action together, then QR or SMS', (
      tester,
    ) async {
      final mn = language == 'mn';
      final imageName =
          mn
              ? 'assets/images/referral-announcement-mn.png'
              : 'assets/images/referral-announcement.png';
      final action = mn ? 'Найз нэмэх' : '친구 추가하기';
      final bundle = _DelayedPoster(imageName);
      SharedPreferences.setMockInitialValues({'tongyeok.language': language});
      await AppLanguage.instance.initialize();
      tester.view.physicalSize = const Size(320, 600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      late BuildContext page;
      await tester.pumpWidget(
        LanguageScope(
          child: MaterialApp(
            home: DefaultAssetBundle(
              bundle: bundle,
              child: Builder(
                builder: (context) {
                  page = context;
                  return const Scaffold();
                },
              ),
            ),
          ),
        ),
      );
      var statusRequests = 0;
      final response = Completer<Map<String, dynamic>>();
      Future<Map<String, dynamic>> status() {
        statusRequests++;
        return response.future;
      }

      unawaited(showReferralAnnouncement(page, language, loadStatus: status));
      await tester.pump();
      expect(find.byType(Dialog), findsNothing);
      expect(find.text(action), findsNothing);
      expect(statusRequests, 0);
      expect(bundle.requested.isCompleted, isTrue);
      bundle.release.complete();
      await tester.pump();
      await tester.runAsync(
        () => precacheImage(AssetImage(imageName, bundle: bundle), page),
      );
      await tester.pumpAndSettle();
      expect(find.byType(Dialog), findsOneWidget);
      final image = tester.widget<Image>(find.byType(Image));
      expect((image.image as AssetImage).assetName, imageName);
      expect(image.fit, BoxFit.contain);
      expect(find.text(action), findsOneWidget);
      expect(statusRequests, 0);
      await tester.tap(find.text(action));
      await tester.pumpAndSettle();
      expect(statusRequests, 1);
      expect(find.byIcon(Icons.qr_code), findsOneWidget);
      expect(find.byIcon(Icons.sms_outlined), findsOneWidget);
      expect(find.textContaining(mn ? 'хоёулаа' : '두 분 모두'), findsOneWidget);
      expect(find.textContaining('30'), findsNothing);
      expect(find.textContaining('—'), findsWidgets);
      await tester.tap(find.byIcon(Icons.qr_code));
      await tester.pumpAndSettle();
      await tester.tap(find.text(mn ? 'Солонгос хэл' : '몽골어'));
      await tester.pump();
      expect(find.byType(LinearProgressIndicator), findsOneWidget);
      response.complete({
        'code': 'A1B2C3D4E5F6A7B8',
        'pending': 0,
        'rewarded': 0,
      });
      await tester.pumpAndSettle();
      expect(
        find.text(mn ? '카메라로 QR을 찍어 주세요' : 'QR кодыг камераар уншуулна уу'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });
  }
}
