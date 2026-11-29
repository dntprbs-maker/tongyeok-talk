import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:bridgechat/app_language.dart';
import 'package:bridgechat/chat_menu_dialog.dart';
import 'package:bridgechat/chat_start_bar.dart';

void main() {
  test('Korean mobile numbers use local groups and other numbers survive', () {
    for (final phone in ['+821012345678', '+82 10-1234-5678', '01012345678']) {
      expect(profileDisplayPhone(phone), '010-1234-5678');
    }
    expect(profileDisplayPhone('+976 1234 5678'), '+976 1234 5678');
    expect(profileDisplayPhone(''), isEmpty);
  });

  for (final language in ['ko', 'mn']) {
    testWidgets('compact $language start actions and four-sided popup', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(320, 600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final labels = AppLanguage.instance;
      labels.useAccountLanguage('test', language);
      addTearDown(() => labels.keepAccountLanguageFor(null));
      final choices = <ChatStartMethod?>[];
      const rowKey = ValueKey('existing-room'), switchKey = ValueKey('switch');
      await tester.pumpWidget(
        LanguageScope(
          child: MaterialApp(
            home: Builder(
              builder:
                  (context) => Scaffold(
                    body: ListView(
                      children: const [
                        ListTile(key: rowKey, title: Text('Existing chat')),
                      ],
                    ),
                    bottomNavigationBar: ChatStartBar(
                      onPressed: () async {
                        choices.add(await chooseChatStart(context));
                      },
                      switcher: const SizedBox(key: switchKey, height: 40),
                    ),
                  ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final button = find.widgetWithText(
        FilledButton,
        labels.text('startChat'),
      );
      final bottom = tester.getRect(button);
      expect(
        bottom.top,
        greaterThan(tester.getBottomLeft(find.byKey(rowKey)).dy),
      );
      expect(
        bottom.top,
        greaterThanOrEqualTo(tester.getBottomLeft(find.byKey(switchKey)).dy),
      );
      expect(600 - bottom.bottom, lessThanOrEqualTo(20));
      for (final entry
          in {
            'startWithQr': ChatStartMethod.qr,
            'startWithSms': ChatStartMethod.sms,
            'close': null,
          }.entries) {
        await tester.tap(button);
        await tester.pumpAndSettle();
        final surface =
            find
                .descendant(
                  of: find.byType(Dialog),
                  matching: find.byType(Material),
                )
                .first;
        final rect = tester.getRect(surface);
        expect(rect.left, greaterThanOrEqualTo(20));
        expect(320 - rect.right, greaterThanOrEqualTo(20));
        expect(rect.top, greaterThanOrEqualTo(28));
        expect(600 - rect.bottom, greaterThanOrEqualTo(28));
        expect(find.text(labels.text('startWithQr')), findsOneWidget);
        expect(find.text(labels.text('startWithSms')), findsOneWidget);
        final action =
            entry.value == null
                ? find.byIcon(Icons.close)
                : find.text(labels.text(entry.key));
        await tester.tap(action);
        await tester.pumpAndSettle();
        expect(choices.last, entry.value);
        expect(find.byType(ChatMenuDialog), findsNothing);
      }
      expect(tester.takeException(), isNull);
    });
  }
}
