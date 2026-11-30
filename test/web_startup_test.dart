import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../lib/startup_session.dart';
import '../lib/web_phone_frame.dart';
import '../lib/app_language.dart';
import '../lib/auth_screen.dart';
import '../lib/home_screen.dart';
import '../lib/main.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets(
    'QA administrator sign-out opens sign-in, ordinary logout opens home',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      await AppLanguage.instance.initialize();
      await tester.pumpWidget(
        const MyApp(isLoggedIn: false, startAtSignIn: true),
      );
      await tester.pumpAndSettle();
      expect(find.byType(AuthScreen), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(const MyApp(isLoggedIn: false));
      await tester.pumpAndSettle();
      expect(find.byType(HomeScreen), findsOneWidget);
    },
  );
  group('Returning account gates', () {
    String? uid;
    late List<String> seen;

    setUp(() {
      uid = 'A';
      seen = [];
    });

    Future<StartupDestination> check({
      bool exists = true,
      bool qa = false,
      bool phone = true,
      Future<bool> Function()? profileRead,
      Future<bool> Function()? phoneRead,
    }) => resolveStartupSession(
      uid: 'A',
      currentUid: () => uid,
      profileExistsOnServer: () async {
        seen.add('profile');
        return profileRead == null ? exists : await profileRead();
      },
      signOut: () async {
        seen.add('signout');
        uid = null;
      },
      isQaSession: () async {
        seen.add('qa');
        return qa;
      },
      hasPhoneOnServer: () async {
        seen.add('phone');
        return phoneRead == null ? phone : await phoneRead();
      },
    );

    test('profile and phone needed for normal access', () async {
      expect(await check(), StartupDestination.chats);
      expect(seen, ['profile', 'qa', 'phone']);
      expect(await check(phone: false), StartupDestination.phone);
    });
    test('server-confirmed removal signs out', () async {
      expect(await check(exists: false), StartupDestination.welcome);
      expect(seen, ['profile', 'signout']);
    });
    test('existing QA proof does not require a phone', () async {
      expect(await check(qa: true, phone: false), StartupDestination.chats);
      expect(seen, ['profile', 'qa']);
    });
    for (final step in ['profile', 'phone']) {
      test('unavailable $step never grants access or signs out', () async {
        Future<bool> unavailable() async => throw StateError('unavailable');
        await expectLater(
          check(
            profileRead: step == 'profile' ? unavailable : null,
            phoneRead: step == 'phone' ? unavailable : null,
          ),
          throwsStateError,
        );
        expect(seen, isNot(contains('signout')));
      });
    }
    test('old lookup cannot sign out a different account', () async {
      final result = Completer<bool>();
      final attempt = check(profileRead: () => result.future);
      uid = 'B';
      result.complete(false);
      expect(await attempt, StartupDestination.changedAccount);
      expect(seen, ['profile']);
    });
    test('old phone lookup cannot open a different account', () async {
      final attempt = check(
        phoneRead: () async {
          uid = 'B';
          return true;
        },
      );
      expect(await attempt, StartupDestination.changedAccount);
    });
  });

  for (final width in [320.0, 390.0, 480.0, 1280.0]) {
    testWidgets('Page, floating button, and modal share the $width viewport', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size(width, 900);
      addTearDown(tester.view.reset);
      late Size logicalSize;
      await tester.pumpWidget(
        MaterialApp(
          builder: webPhoneFrame,
          home: Builder(
            builder: (context) {
              logicalSize = MediaQuery.sizeOf(context);
              return Scaffold(
                key: const Key('page'),
                floatingActionButton: FloatingActionButton(
                  onPressed:
                      () => showDialog<void>(
                        context: context,
                        builder:
                            (_) => const AlertDialog(title: Text('details')),
                      ),
                  child: const Icon(Icons.chat),
                ),
              );
            },
          ),
        ),
      );
      final frameWidth = width > 480 ? 480.0 : width;
      final left = (width - frameWidth) / 2;
      expect(logicalSize, Size(frameWidth, 900));
      expect(
        tester.getRect(find.byKey(const Key('page'))),
        Rect.fromLTWH(left, 0, frameWidth, 900),
      );
      final button = find.byType(FloatingActionButton);
      expect(
        tester.getRect(button).right,
        lessThanOrEqualTo(left + frameWidth),
      );
      expect(tester.getRect(button).right, greaterThan(left + frameWidth - 35));
      await tester.tap(button);
      await tester.pumpAndSettle();
      final dialog = tester.getRect(find.text('details'));
      expect(dialog.left, greaterThan(left));
      expect(dialog.right, lessThan(left + frameWidth));
      expect(tester.getRect(find.byType(ModalBarrier).last).width, frameWidth);
    });
  }
}
