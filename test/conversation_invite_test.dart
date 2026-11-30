import 'package:flutter_test/flutter_test.dart';
import '../lib/conversation_invite.dart';

void main() {
  final room = List.filled(40, 'a').join();
  final secret = List.filled(64, 'b').join();
  const origin = 'https://tongyeok-talk-lab-20261024.web.app';

  test('member entry keeps the secret out of the request query', () {
    final invite = ConversationInvite.fromAppLocation(
      Uri.parse('$origin/mobile/?openInvite=1#/joinInvite?room=$room&invite=$secret'),
    );
    expect(invite?.path, '/guest');
    expect(invite?.queryParameters, {'room': room});
    expect(invite?.fragment, 'invite=$secret');
  });

  test('entry rejects malformed and unrelated routes', () {
    expect(ConversationInvite.fromAppLocation(Uri.parse('$origin/mobile/#/recentConversations')), isNull);
    expect(ConversationInvite.fromAppLocation(Uri.parse('$origin/mobile/#/joinInvite?room=$room&invite=bad')), isNull);
    expect(ConversationInvite.fromAppLocation(Uri.parse('$origin/mobile/#//other.example/joinInvite?room=$room&invite=$secret')), isNull);
  });
}
