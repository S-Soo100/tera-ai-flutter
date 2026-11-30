// 회원가입 이름·닉네임 (2026-11-30 사용자 결정): 이름(실명)과 닉네임 둘 다 필수,
// 가입 때 닉네임 중복 확인. 설계 docs/superpowers/plans/2026-11-30-signup-name-nickname.md
import 'dart:convert';
import 'dart:io';

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:vivanaut/core/theme/app_theme.dart';
import 'package:vivanaut/features/auth/data/auth_repository.dart';
import 'package:vivanaut/features/auth/presentation/signup_screen.dart';

class _Strings extends AssetLoader {
  const _Strings();
  @override
  Future<Map<String, dynamic>> load(String p, Locale l) async =>
      jsonDecode(File('assets/l10n/ko.json').readAsStringSync())
          as Map<String, dynamic>;
}

class _FakeAuth implements AuthRepository {
  bool available = true;
  final checked = <String>[];
  final signUps = <Map<String, String>>[];

  @override
  Future<bool> isDisplayNameAvailable(String name) async {
    checked.add(name);
    return available;
  }

  @override
  Future<AuthResponse> signUp({
    required String email,
    required String password,
    required String realName,
    required String displayName,
  }) async {
    signUps.add({
      'email': email,
      'realName': realName,
      'displayName': displayName,
    });
    return AuthResponse();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Future<void> _pump(WidgetTester tester, _FakeAuth auth) async {
  tester.view.physicalSize = const Size(393, 1400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final router = GoRouter(initialLocation: '/signup', routes: [
    GoRoute(path: '/signup', builder: (_, __) => const SignupScreen()),
    GoRoute(
        path: '/verify-email',
        builder: (_, __) => const Scaffold(body: Text('VERIFY'))),
  ]);
  await tester.pumpWidget(ProviderScope(
    overrides: [authRepositoryProvider.overrideWithValue(auth)],
    child: EasyLocalization(
      supportedLocales: const [Locale('ko')],
      startLocale: const Locale('ko'),
      path: 'assets/l10n',
      assetLoader: const _Strings(),
      child: Builder(
        builder: (c) => MaterialApp.router(
          theme: AppTheme.light,
          locale: c.locale,
          supportedLocales: c.supportedLocales,
          localizationsDelegates: c.localizationDelegates,
          routerConfig: router,
        ),
      ),
    ),
  ));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
}

Future<void> _fill(
  WidgetTester tester, {
  String realName = '홍길동',
  String nickname = '레게',
}) async {
  await tester.enterText(find.byKey(SignupScreen.realNameKey), realName);
  await tester.enterText(find.byKey(SignupScreen.nicknameKey), nickname);
  await tester.enterText(find.byKey(SignupScreen.emailKey), 'a@b.co');
  await tester.enterText(find.byKey(SignupScreen.passwordKey), 'abc12!');
  await tester.enterText(find.byKey(SignupScreen.confirmKey), 'abc12!');
}

Future<void> _submit(WidgetTester tester) async {
  await tester.tap(find.byKey(SignupScreen.submitKey));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
}

void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await EasyLocalization.ensureInitialized();
  });

  testWidgets('칸 순서는 이름 → 닉네임 → 이메일', (tester) async {
    await _pump(tester, _FakeAuth());
    final name = tester.getTopLeft(find.byKey(SignupScreen.realNameKey)).dy;
    final nick = tester.getTopLeft(find.byKey(SignupScreen.nicknameKey)).dy;
    final email = tester.getTopLeft(find.byKey(SignupScreen.emailKey)).dy;
    expect(name, lessThan(nick));
    expect(nick, lessThan(email));
    expect(find.text('이름'), findsOneWidget);
    expect(find.text('닉네임'), findsOneWidget);
  });

  testWidgets('이름이 비면 안내하고 가입하지 않는다', (tester) async {
    final auth = _FakeAuth();
    await _pump(tester, auth);
    await _fill(tester, realName: '  ');
    await _submit(tester);
    expect(find.text('이름을 입력해주세요'), findsOneWidget);
    expect(auth.checked, isEmpty);
    expect(auth.signUps, isEmpty);
  });

  testWidgets('이름은 30자까지', (tester) async {
    final auth = _FakeAuth();
    await _pump(tester, auth);
    await _fill(tester, realName: '가' * 31);
    await _submit(tester);
    expect(find.text('이름은 30자까지 쓸 수 있어요'), findsOneWidget);
    expect(auth.signUps, isEmpty);
  });

  testWidgets('닉네임이 비면 안내한다', (tester) async {
    final auth = _FakeAuth();
    await _pump(tester, auth);
    await _fill(tester, nickname: '');
    await _submit(tester);
    expect(find.text('닉네임을 입력해 주세요'), findsOneWidget);
    expect(auth.signUps, isEmpty);
  });

  testWidgets('닉네임은 글자(문자소) 기준 10자까지', (tester) async {
    final auth = _FakeAuth();
    await _pump(tester, auth);
    await _fill(tester, nickname: '가나다라마바사아자차카');
    await _submit(tester);
    expect(find.text('닉네임은 10자까지 쓸 수 있어요'), findsOneWidget);
    expect(auth.signUps, isEmpty);
  });

  testWidgets('이모지 10개 닉네임은 통과한다(String.length가 아니라 글자 수)',
      (tester) async {
    final auth = _FakeAuth();
    await _pump(tester, auth);
    await _fill(tester, nickname: '🦎' * 10);
    await _submit(tester);
    expect(auth.signUps, hasLength(1));
  });

  testWidgets('다른 사람이 쓰는 닉네임이면 중복 안내, 가입하지 않는다', (tester) async {
    final auth = _FakeAuth()..available = false;
    await _pump(tester, auth);
    await _fill(tester);
    await _submit(tester);
    expect(auth.checked, ['레게']);
    expect(find.text('중복되지 않는 이름으로 설정해 주세요'), findsOneWidget);
    expect(auth.signUps, isEmpty);
    // 다른 칸 입력은 남는다
    expect(find.text('홍길동'), findsOneWidget);
  });

  testWidgets('닉네임을 고치면 중복 안내가 사라진다', (tester) async {
    final auth = _FakeAuth()..available = false;
    await _pump(tester, auth);
    await _fill(tester);
    await _submit(tester);
    expect(find.text('중복되지 않는 이름으로 설정해 주세요'), findsOneWidget);
    await tester.enterText(find.byKey(SignupScreen.nicknameKey), '레게2');
    await tester.pump();
    expect(find.text('중복되지 않는 이름으로 설정해 주세요'), findsNothing);
  });

  testWidgets('정상 입력이면 앞뒤 공백을 지워 이름·닉네임을 보내고 인증 화면으로 간다',
      (tester) async {
    final auth = _FakeAuth();
    await _pump(tester, auth);
    await _fill(tester, realName: ' 홍길동 ', nickname: ' 레게 ');
    await _submit(tester);
    await tester.pumpAndSettle();
    expect(auth.checked, ['레게']);
    expect(auth.signUps.single['realName'], '홍길동');
    expect(auth.signUps.single['displayName'], '레게');
    expect(find.text('VERIFY'), findsOneWidget);
  });

  test('가입 metadata 키는 display_name·real_name (OAuth full_name과 분리)', () {
    expect(
      AuthRepository.signupMetadata(realName: '홍길동', displayName: '레게'),
      {'display_name': '레게', 'real_name': '홍길동'},
    );
  });
}
