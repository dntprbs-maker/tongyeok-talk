import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:bridgechat/app_language.dart';
import 'package:bridgechat/chat_menu_dialog.dart';
import 'package:bridgechat/chat_start_bar.dart';
import 'package:bridgechat/movable_chat_switcher.dart';
import 'package:bridgechat/account_switch_menu.dart';
import 'package:bridgechat/web_phone_frame.dart';

void main() {
  test('Korean mobile numbers use local groups and other numbers survive', () {
    for (final phone in ['+821012345678', '+82 10-1234-5678', '01012345678']) {
      expect(profileDisplayPhone(phone), '010-1234-5678');
    }
    expect(profileDisplayPhone('+976 1234 5678'), '+976 1234 5678');
    expect(profileDisplayPhone(''), isEmpty);
  });

  for (final language in ['ko', 'mn']) {
    for (final scale in [1.0, 2.0]) {
      testWidgets(
        'compact $language x$scale floating actions and four-sided popup',
        (tester) async {
          tester.view.physicalSize = const Size(320, 600);
          tester.view.devicePixelRatio = 1;
          tester.view.padding = const FakeViewPadding(bottom: 26);
          tester.view.viewPadding = const FakeViewPadding(bottom: 26);
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);
          addTearDown(tester.view.resetPadding);
          addTearDown(tester.view.resetViewPadding);
          SharedPreferences.setMockInitialValues({});
          final labels = AppLanguage.instance;
          labels.useAccountLanguage('preview', language);
          addTearDown(() => labels.keepAccountLanguageFor(null));
          final choices = <ChatStartMethod?>[];
          final controller = ScrollController();
          addTearDown(controller.dispose);
          var buttonHeight = 52.0;
          var lastOpened = false;
          await tester.pumpWidget(
            LanguageScope(
              child: MaterialApp(
                builder:
                    (context, child) => MediaQuery(
                      data: MediaQuery.of(
                        context,
                      ).copyWith(textScaler: TextScaler.linear(scale)),
                      child: child!,
                    ),
                home: StatefulBuilder(
                  builder:
                      (context, setState) => Scaffold(
                        body: SafeArea(
                          child: Stack(
                            fit: StackFit.expand,
                            children: [
                              ListView(
                                controller: controller,
                                children: [
                                  for (var i = 0; i < 25; i++)
                                    ListTile(
                                      title: Text('room $i'),
                                      onTap: () => lastOpened = (i == 24),
                                    ),
                                  SizedBox(
                                    height: ChatStartBar.clearance(
                                      buttonHeight,
                                    ),
                                  ),
                                ],
                              ),
                              Positioned.fill(
                                left: 12,
                                right: 12,
                                top: 8,
                                bottom: ChatStartBar.clearance(buttonHeight),
                                child: const MovableChatSwitcher(
                                  child: DisplayLanguageSwitcher(
                                    uid: 'preview',
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        floatingActionButton: ChatStartBar(
                          onHeightChanged: (height) {
                            if (height != buttonHeight)
                              setState(() => buttonHeight = height);
                          },
                          onPressed: () async {
                            choices.add(await chooseChatStart(context));
                          },
                        ),
                      ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          final button = find.widgetWithText(
            FilledButton,
            language == 'ko' ? '새 대화 시작하기' : 'Шинэ чат эхлүүлэх',
          );
          final pill = tester.getRect(button);
          expect(pill.right, closeTo(304, 1));
          expect(pill.left, greaterThan(0));
          if (scale == 1) expect(pill.width, lessThan(225));
          expect(pill.height, greaterThanOrEqualTo(48));
          expect(pill.bottom, lessThanOrEqualTo(600 - 26));
          expect(
            pill.overlaps(tester.getRect(find.byIcon(Icons.drag_indicator))),
            isFalse,
          );
          for (var i = 0; i < 16 && controller.position.extentAfter > 1; i++) {
            await tester.dragFrom(const Offset(20, 240), const Offset(0, -220));
            await tester.pumpAndSettle();
          }
          expect(controller.position.extentAfter, lessThan(1));
          final last = find.text('room 24');
          expect(tester.getRect(last).bottom, lessThanOrEqualTo(pill.top));
          await tester.tap(last);
          expect(lastOpened, isTrue);
          for (final entry
              in {
                'showChatQr': ChatStartMethod.qr,
                'findChatContact': ChatStartMethod.search,
                'sendChatLink': ChatStartMethod.sms,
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
            final qr = find.text(labels.text('showChatQr'));
            final search = find.text(labels.text('findChatContact'));
            final sms = find.text(labels.text('sendChatLink'));
            expect(qr, findsOneWidget);
            expect(search, findsOneWidget);
            expect(sms, findsOneWidget);
            expect(
              tester.getTopLeft(qr).dy,
              lessThan(tester.getTopLeft(search).dy),
            );
            expect(
              tester.getTopLeft(search).dy,
              lessThan(tester.getTopLeft(sms).dy),
            );
            final choice =
                entry.value == null
                    ? find.byIcon(Icons.close)
                    : find.text(labels.text(entry.key));
            await tester.ensureVisible(choice);
            await tester.pumpAndSettle();
            await tester.tap(choice);
            await tester.pumpAndSettle();
            expect(choices.last, entry.value);
            expect(find.byType(ChatMenuDialog), findsNothing);
          }
          expect(tester.takeException(), isNull);
        },
      );
    }
  }

  testWidgets(
    'QA switcher handle moves, survives reopening and rotation, and keeps normal taps',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      var tapCount = 0;
      Widget screen(Size size) => MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: size.width,
              height: size.height,
              child: MovableChatSwitcher(
                child: TextButton(
                  onPressed: () => tapCount++,
                  child: const Text('한국어'),
                ),
              ),
            ),
          ),
        ),
      );
      final handle = find.byIcon(Icons.drag_indicator);
      await tester.pumpWidget(screen(const Size(280, 480)));
      await tester.pumpAndSettle();
      final initial = tester.getCenter(handle);
      await tester.drag(handle, const Offset(-130, -190));
      await tester.pumpAndSettle();
      final moved = tester.getCenter(handle);
      expect(moved.dx, lessThan(initial.dx - 80));
      expect(moved.dy, lessThan(initial.dy - 120));
      expect(tapCount, 0);
      await tester.tap(find.text('한국어'));
      expect(tapCount, 1);
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(screen(const Size(280, 480)));
      await tester.pumpAndSettle();
      expect((tester.getCenter(handle) - moved).distance, lessThan(1));
      await tester.pumpWidget(screen(const Size(180, 150)));
      await tester.pumpAndSettle();
      final viewport = tester.getRect(find.byType(MovableChatSwitcher));
      expect(viewport.contains(tester.getCenter(handle)), isTrue);
      expect(viewport.contains(tester.getCenter(find.text('한국어'))), isTrue);
      expect(tester.takeException(), isNull);
    },
  );

  for (final width in [320.0, 390.0, 1280.0]) {
    testWidgets('header list and floating action share phone frame at $width', (
      tester,
    ) async {
      tester.view.physicalSize = Size(width, 750);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        LanguageScope(
          child: MaterialApp(
            builder: webPhoneFrame,
            home: Scaffold(
              appBar: AppBar(title: const Text('통역톡')),
              body: ListView(children: const [ListTile(title: Text('대화방'))]),
              floatingActionButton: ChatStartBar(
                onHeightChanged: (_) {},
                onPressed: () {},
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final viewportWidth = width.clamp(0, 480).toDouble();
      final left = (width - viewportWidth) / 2;
      final header = tester.getRect(find.byType(AppBar));
      final row = tester.getRect(find.byType(ListTile));
      final button = tester.getRect(find.byType(FilledButton));
      expect(header.left, closeTo(left, 1));
      expect(header.width, closeTo(viewportWidth, 1));
      expect(row.left, closeTo(left, 1));
      expect(row.width, closeTo(viewportWidth, 1));
      expect(button.right, closeTo(left + viewportWidth - 16, 1));
      expect(tester.takeException(), isNull);
    });
  }
}
