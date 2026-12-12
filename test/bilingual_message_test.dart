import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:bridgechat/app_language.dart';
import 'package:bridgechat/message_bubble.dart';
import 'package:bridgechat/chat_display_preferences.dart';
import 'package:intl/date_symbol_data_local.dart';

void main() {
  setUpAll(() async {
    await initializeDateFormatting('ko');
    await initializeDateFormatting('mn');
  });
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await AppLanguage.instance.initialize();
    await ChatDisplayPreferences.instance.initialize();
  });
  Widget bubble({
    String status = 'done',
    String source = 'ko',
    bool reviewer = false,
    VoidCallback? retry,
  }) => LanguageScope(
    child: MaterialApp(
      home: Scaffold(
        body: MessageBubble(
          senderId: 'a',
          currentUserId: 'a',
          showReviewerLanguages: reviewer,
          originalText: source == 'ko' ? '청소해 주세요' : 'Цэвэрлээрэй',
          translatedText: source == 'ko' ? 'Цэвэрлээрэй' : '청소해 주세요',
          sourceLang: source,
          targetLang: source == 'ko' ? 'mn' : 'ko',
          timestamp: DateTime(2026, 10, 25),
          translationStatus: status,
          onRetry: retry,
        ),
      ),
    ),
  );
  for (final language in ['ko', 'mn']) {
    testWidgets('shows only the viewer language ($language)', (tester) async {
      await AppLanguage.instance.select(language);
      for (final source in ['ko', 'mn']) {
        await tester.pumpWidget(bubble(source: source));
        await tester.pumpAndSettle();
        expect(
          find.text(language == 'ko' ? '청소해 주세요' : 'Цэвэрлээрэй'),
          findsOneWidget,
        );
        expect(
          find.text(language == 'ko' ? 'Цэвэрлээрэй' : '청소해 주세요'),
          findsNothing,
        );
        expect(find.byType(OutlinedButton), findsNothing);
      }
    });
  }

  testWidgets('reviewer sees both languages without a toggle', (tester) async {
    await AppLanguage.instance.select('mn');
    await tester.pumpWidget(bubble(reviewer: true));
    await tester.pumpAndSettle();
    expect(find.text('청소해 주세요'), findsOneWidget);
    expect(find.text('Цэвэрлээрэй'), findsOneWidget);
    expect(find.byType(OutlinedButton), findsNothing);
  });

  testWidgets(
    'long bilingual messages fit narrow screen and large text without overflow',
    (t) async {
      await t.binding.setSurfaceSize(const Size(320, 740));
      addTearDown(() => t.binding.setSurfaceSize(null));
      await t.pumpWidget(
        LanguageScope(
          child: MaterialApp(
            home: MediaQuery(
              data: const MediaQueryData(
                size: Size(320, 740),
                textScaler: TextScaler.linear(1.5),
              ),
              child: Scaffold(
                body: SingleChildScrollView(
                  child: MessageBubble(
                    senderId: 'other',
                    currentUserId: 'me',
                    originalText: List.filled(20, '청소를 완료했어요.').join(' '),
                    translatedText: List.filled(
                      20,
                      'Цэвэрлэгээ дууслаа.',
                    ).join(' '),
                    sourceLang: 'ko',
                    targetLang: 'mn',
                    timestamp: DateTime(2026),
                    translationStatus: 'done',
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      expect(t.takeException(), isNull);
      final surface = find.byKey(const ValueKey('message-surface'));
      expect(t.getSize(surface).width, lessThanOrEqualTo(320));
      expect(
        find.descendant(of: surface, matching: find.textContaining('00:00')),
        findsNothing,
      );
    },
  );
}
