import 'dart:async';

import 'package:bridgechat/account_switch_menu.dart';
import 'package:bridgechat/app_language.dart';
import 'package:bridgechat/qa_device_login.dart';
import 'package:bridgechat/qa_preview_access.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  const host = QaPreviewAccess.trustedHost;
  final origin = Uri.https(host, '/app/');
  QaPreviewAccess access({
    bool enabled = true,
    bool web = true,
    String configuredHost = host,
    String koreanUid = 'test-korean',
    String mongolianUid = 'test-mongolian',
  }) => QaPreviewAccess(
    enabled: enabled,
    web: web,
    host: configuredHost,
    koreanUid: koreanUid,
    mongolianUid: mongolianUid,
  );

  test(
    'only the two fixed users at the exact enabled preview origin match',
    () {
      final rule = access();
      expect(rule.languageFor(origin, 'test-korean'), 'ko');
      expect(rule.languageFor(origin, 'test-mongolian'), 'mn');
      expect(rule.languageFor(origin, 'other'), isNull);
      expect(rule.languageFor(origin, ''), isNull);
      for (final url in [
        'http://$host/',
        'https://$host:8443/',
        'https://$host.example.com/',
        'https://example.com@$host/',
        'https://tongyeok-talk-lab-20261024.web.app/',
      ]) {
        expect(
          rule.languageFor(Uri.parse(url), 'test-korean'),
          isNull,
          reason: url,
        );
      }
      for (final disabled in [
        access(enabled: false),
        access(web: false),
        access(koreanUid: ''),
        access(mongolianUid: ''),
        access(mongolianUid: 'test-korean'),
      ]) {
        expect(disabled.languageFor(origin, 'test-korean'), isNull);
      }
      const production = 'tongyeok-talk-lab-20261024.web.app';
      expect(
        access(configuredHost: production).allows(Uri.https(production, '/')),
        isFalse,
      );
    },
  );

  test(
    'invalid credentials, wrong UID, and superseded session cannot replace login',
    () async {
      for (final scenario in [
        'rejected',
        'wrongUid',
        'superseded',
        'success',
      ]) {
        var current = 'first';
        var cleanups = 0;
        var logins = 0;
        final attempt = signInToVerifiedQaAccount(
          sourceUid: 'first',
          targetUid: 'second',
          currentUid: () => current,
          verifyCredential: () async {
            if (scenario == 'rejected') throw StateError('Rejected');
            if (scenario == 'wrongUid') return 'unknown';
            if (scenario == 'superseded') current = 'other-tab';
            return 'second';
          },
          disableNotifications: () async {
            cleanups++;
          },
          signIn: () async {
            logins++;
            return current = 'second';
          },
        );
        if (scenario == 'success') {
          await attempt;
          expect([cleanups, logins, current], [1, 1, 'second']);
        } else {
          await expectLater(attempt, throwsStateError);
          expect([cleanups, logins], [0, 0]);
          expect(current, scenario == 'superseded' ? 'other-tab' : 'first');
        }
      }
    },
  );

  for (final account in ['ko', 'mn']) {
    testWidgets(
      'changing the display for $account preserves its account role',
      (tester) async {
        final language = AppLanguage.instance;
        SharedPreferences.setMockInitialValues({});
        await language.initialize();
        language.keepAccountLanguageFor(null);
        final uid = account == 'ko' ? 'test-korean' : 'test-mongolian';
        language.useAccountLanguage(uid, account);
        final selected = <String>[];
        await tester.pumpWidget(
          LanguageScope(
            child: MaterialApp(
              home: Scaffold(
                body: AccountSwitchMenu(
                  selected: account,
                  labels: const {'ko': '계정 A', 'mn': '계정 B'},
                  tooltip: '검수',
                  onSelected: selected.add,
                  displayUid: uid,
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.byTooltip('검수'));
        await tester.pumpAndSettle();
        expect(find.text(language.text('interfaceLanguage')), findsOneWidget);
        await tester.tap(find.text(account == 'ko' ? 'Монгол хэл' : '한국어'));
        await tester.pumpAndSettle();
        expect(selected, isEmpty);
        expect(language.code, account);
        expect(language.displayLanguageAccount, uid);
        expect(language.displayCode, account == 'ko' ? 'mn' : 'ko');
        await tester.tap(find.byTooltip('검수'));
        await tester.pumpAndSettle();
        await tester.tap(find.text(account == 'ko' ? '계정 B' : '계정 A'));
        await tester.pumpAndSettle();
        expect(selected, [account == 'ko' ? 'mn' : 'ko']);
        language.keepAccountLanguageFor(null);
      },
    );
  }

  testWidgets('cancel and rejected password leave the active login in place', (
    tester,
  ) async {
    var attempts = 0;
    var signedIn = 'first';
    final response = Completer<void>();
    await tester.pumpWidget(
      LanguageScope(
        child: MaterialApp(
          home: Scaffold(
            body: Builder(
              builder:
                  (context) => TextButton(
                    onPressed:
                        () => showQaPasswordPrompt(
                          context,
                          role: 'mn',
                          mn: false,
                          connect: (password) async {
                            attempts++;
                            if (password != 'widget-example')
                              throw StateError('invalid');
                            await response.future;
                            signedIn = 'second';
                          },
                        ),
                    child: const Text('계정 바꾸기'),
                  ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('계정 바꾸기'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('취소'));
    await tester.pumpAndSettle();
    expect(attempts, 0);
    expect(signedIn, 'first');
    await tester.tap(find.text('계정 바꾸기'));
    await tester.pumpAndSettle();
    expect(
      tester.widget<TextField>(find.byType(TextField)).obscureText,
      isTrue,
    );
    await tester.enterText(find.byType(TextField), 'invalid');
    await tester.tap(find.text('연결'));
    await tester.pumpAndSettle();
    expect(attempts, 1);
    expect(signedIn, 'first');
    expect(find.byType(AlertDialog), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'widget-example');
    await tester.tap(find.text('연결'));
    await tester.pump();
    await tester.binding.handlePopRoute();
    await tester.pump();
    expect(find.byType(AlertDialog), findsOneWidget);
    expect(signedIn, 'first');
    response.complete();
    await tester.pumpAndSettle();
    expect(signedIn, 'second');
    expect(find.byType(AlertDialog), findsNothing);
  });
}
