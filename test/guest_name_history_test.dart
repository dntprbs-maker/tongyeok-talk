import 'package:bridgechat/past_chats_screen.dart';
import 'package:bridgechat/guest_rooms_list.dart';
import 'package:bridgechat/app_language.dart';
import 'package:bridgechat/guest_name_dialog.dart';
import 'package:bridgechat/guest_summary.dart';
import 'package:bridgechat/local_archive.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sembast/sembast_memory.dart';

void main() {
  test('currentChats has the exact labels 현재 대화 and Одоогийн чат', () {
    expect(messages['currentChats'], equals(['현재 대화', 'Одоогийн чат']));
  });
  test('search opens a saved copy without marking a guest conversation ended', () {
    final screen = PastChats.openResult({'room': 'guest:one', 'guest': true}, '손님');
    expect(screen.room, 'guest:one');
    expect(screen.guest, isTrue);
    expect(screen.closed, isFalse);
    expect(messages['memberBadge'], ['회원 대화', 'Гишүүний чат']);
  });
  test('all recent rooms share a chronological list with no duplicate', () {
    final archived = {
      'old': SavedRoomRow('old', {'time': 12}, null),
      'guest:x': SavedRoomRow('guest:x', {'time': 30}, null),
    };
    expect(orderConversationIds({'old': 18, 'new': 22}, archived), [
      'guest:x',
      'new',
      'old',
    ]);
  });
  test(
    'naming or skipping keeps the last message and its actual time for that member',
    () async {
      final db = await databaseFactoryMemory.openDatabase(
        'guest-archive-upgrade',
      );
      final archive = LocalArchive(() async => db);
      final at = DateTime(2026, 11, 29, 14, 8).millisecondsSinceEpoch;
      Map<String, dynamic> message(String id, String text, int time) => {
        'id': id,
        'time': time,
        'original': text,
        'translation': '',
        'source': 'ko',
      };
      const room = 'guest:one';
      await archive.save('a', room, '손님', true, [
        message('one', '서울역 정문이에요.', at),
      ]);
      await archive.nameGuest('a', room, '');
      await archive.save('a', room, '손님', true, [
        message('old', '이전 메시지', at - 1000),
      ]);
      await archive.save('a', room, '손님', true, []);
      final saved = (await archive.rooms('a').first).single;
      expect(saved['alias'], '');
      expect(saved['time'], at);
      expect(saved['preview']['original'], '서울역 정문이에요.');
      await archive.nameGuest('b', room, '택시 기사님');
      await archive.save('b', room, '손님', true, [
        message('two', '다음에 봬요.', at + 1000),
      ]);
      expect((await archive.rooms('b').first).single['name'], '택시 기사님');
      expect((await archive.rooms('a').first).single['name'], '');
      expect((await archive.messages('a', room).first).length, 2);
      await db.close();
    },
  );

  testWidgets(
    'guest list label, message and date are visible, and the time stays below the name',
    (tester) async {
      final stamp = DateTime(2026, 11, 29, 14, 8).millisecondsSinceEpoch;
      await tester.pumpWidget(
        LanguageScope(
          child: MaterialApp(
            home: Scaffold(
              body: Builder(
                builder: (ctx) {
                  final saved = <String, dynamic>{
                    'alias': '',
                    'name': '',
                    'time': stamp,
                    'preview': {'original': '서울역 정문이에요.', 'source': 'ko'},
                  };
                  return ListTile(
                    title: Text(guestListName(ctx, saved, null)),
                    subtitle: GuestRoomDetails(saved: saved),
                  );
                },
              ),
            ),
          ),
        ),
      );
      expect(find.text('이름 없음'), findsOneWidget);
      expect(find.text('서울역 정문이에요.'), findsOneWidget);
      expect(
        tester.getTopLeft(find.text('2026.11.29 14:08')).dy,
        greaterThan(tester.getTopLeft(find.text('이름 없음')).dy),
      );
    },
  );

  testWidgets('owner can skip or save a trimmed name', (tester) async {
    String? value;
    await tester.pumpWidget(
      LanguageScope(
        child: MaterialApp(
          home: Scaffold(
            body: Builder(
              builder:
                  (ctx) => TextButton(
                    onPressed: () async {
                      value = await showDialog<String>(
                        context: ctx,
                        builder: (_) => const GuestNameDialog(),
                      );
                    },
                    child: const Text('열기'),
                  ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('열기'));
    await tester.pumpAndSettle();
    expect(find.text('지금 대화한 사람의 이름을 적으세요.'), findsOneWidget);
    expect(
      tester
          .widget<FilledButton>(find.widgetWithText(FilledButton, '이름 저장'))
          .onPressed,
      isNull,
    );
    await tester.tap(find.text('저장 안 함'));
    await tester.pumpAndSettle();
    expect(value, '');
    await tester.tap(find.text('열기'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '  택시 기사님  ');
    await tester.pump();
    await tester.tap(find.text('이름 저장'));
    await tester.pumpAndSettle();
    expect(value, '택시 기사님');
  });
}
