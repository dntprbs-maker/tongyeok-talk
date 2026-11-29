import 'package:bridgechat/direct_chat_name_action.dart';
import 'package:bridgechat/app_language.dart';
import 'package:bridgechat/contact_aliases.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('the rename label remains visible when editing is unavailable', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: DirectChatNameAction(
            name: 'Бат',
            label: 'Нэр солих',
            onEdit: null,
          ),
        ),
      ),
    );
    final action = find.widgetWithText(TextButton, 'Нэр солих');
    expect(action, findsOneWidget);
    expect(tester.widget<TextButton>(action).onPressed, isNull);
    expect(messages['contactAliasEdit'], ['이름 바꾸기', 'Нэр солих']);
  });

  test('only direct conversations identify a peer', () {
    final direct = {
      'participants': ['me', 'peer'],
    };
    expect(directChatPeer(direct, 'me'), 'peer');
    expect(directChatPeer({...direct, 'isGroup': true}, 'me'), isNull);
    expect(directChatPeer(direct, 'outsider'), isNull);
    expect(
      directChatPeer({
        'participants': ['me', 'me'],
      }, 'me'),
      isNull,
    );
  });

  testWidgets(
    'set, change, and clear a private alias while showing original name',
    (tester) async {
      String? saved;
      await tester.pumpWidget(
        LanguageScope(
          child: MaterialApp(
            home: Scaffold(
              body: Builder(
                builder:
                    (context) => DirectChatNameAction(
                      name: '홍길동',
                      label: tr(context, 'contactAliasEdit'),
                      onEdit:
                          () => showDialog<void>(
                            context: context,
                            builder:
                                (_) => ContactAliasDialog(
                                  original: '홍길동',
                                  alias: saved,
                                  onSave: (value) async => saved = value,
                                ),
                          ),
                    ),
              ),
            ),
          ),
        ),
      );

      Future<void> open() async {
        await tester.tap(find.text('이름 바꾸기'));
        await tester.pumpAndSettle();
        expect(
          find.descendant(
            of: find.byType(AlertDialog),
            matching: find.textContaining('홍길동'),
          ),
          findsOneWidget,
        );
        expect(find.text('내 화면에만 보이는 이름이에요.'), findsOneWidget);
      }

      await open();
      await tester.tap(find.text('저장'));
      await tester.pumpAndSettle();
      expect(find.text('별칭을 1~60자로 입력해 주세요.'), findsOneWidget);
      await tester.enterText(find.byType(TextField), '  현장 팀장님  ');
      await tester.tap(find.text('저장'));
      await tester.pumpAndSettle();
      expect(saved, '현장 팀장님');
      await open();
      await tester.enterText(find.byType(TextField), '현장 담당자');
      await tester.tap(find.text('저장'));
      await tester.pumpAndSettle();
      expect(saved, '현장 담당자');
      await open();
      await tester.tap(find.text('별칭 지우기'));
      await tester.pumpAndSettle();
      expect(saved, isNull);
    },
  );
}
