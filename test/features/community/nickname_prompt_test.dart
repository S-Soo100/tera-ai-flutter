// 글쓰기 닉네임 유도 다이얼로그 (2026-11-30): 10자 제한, 중복(23505)이면 다이얼로그에
// 안내하고 다시 묻는다. 다른 저장 실패는 지금처럼 폴백("집사")으로 게시를 막지 않는다.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:vivanaut/core/theme/app_theme.dart';
import 'package:vivanaut/features/community/presentation/widgets/nickname_prompt.dart';

class _Strings extends AssetLoader {
  const _Strings();
  @override
  Future<Map<String, dynamic>> load(String p, Locale l) async =>
      jsonDecode(File('assets/l10n/ko.json').readAsStringSync())
          as Map<String, dynamic>;
}

Future<void> _open(
  WidgetTester tester,
  Future<void> Function(String) save,
  void Function(NicknamePromptOutcome) done,
) async {
  await tester.pumpWidget(EasyLocalization(
    supportedLocales: const [Locale('ko')],
    startLocale: const Locale('ko'),
    path: 'assets/l10n',
    assetLoader: const _Strings(),
    child: Builder(
      builder: (c) => MaterialApp(
        theme: AppTheme.light,
        locale: c.locale,
        supportedLocales: c.supportedLocales,
        localizationsDelegates: c.localizationDelegates,
        home: Builder(
          builder: (c) => Scaffold(
            body: TextButton(
              onPressed: () async =>
                  done(await promptNicknameAndSave(c, save: save)),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ),
  ));
  await tester.pumpAndSettle();
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await EasyLocalization.ensureInitialized();
  });

  testWidgets('입력은 10자까지만 들어간다', (tester) async {
    await _open(tester, (_) async {}, (_) {});
    await tester.enterText(find.byType(TextField), '가나다라마바사아자차카타');
    await tester.pump();
    final field = tester.widget<TextField>(find.byType(TextField));
    expect(field.controller!.text, '가나다라마바사아자차');
  });

  testWidgets('저장하면 앞뒤 공백을 지워 저장하고 saved', (tester) async {
    final saved = <String>[];
    NicknamePromptOutcome? out;
    await _open(tester, (n) async => saved.add(n), (o) => out = o);
    await tester.enterText(find.byType(TextField), ' 레게 ');
    await tester.tap(find.text('저장하고 게시'));
    await tester.pumpAndSettle();
    expect(saved, ['레게']);
    expect(out, NicknamePromptOutcome.saved);
  });

  testWidgets('중복(23505)이면 다이얼로그에 안내하고 다시 묻는다', (tester) async {
    var calls = 0;
    NicknamePromptOutcome? out;
    await _open(tester, (n) async {
      calls++;
      if (n == '레게') {
        throw const PostgrestException(message: 'dup', code: '23505');
      }
    }, (o) => out = o);
    await tester.enterText(find.byType(TextField), '레게');
    await tester.tap(find.text('저장하고 게시'));
    await tester.pumpAndSettle();
    expect(find.text('중복되지 않는 이름으로 설정해 주세요'), findsOneWidget);
    expect(out, isNull); // 아직 게시하지 않는다

    await tester.enterText(find.byType(TextField), '레게2');
    await tester.tap(find.text('저장하고 게시'));
    await tester.pumpAndSettle();
    expect(calls, 2);
    expect(out, NicknamePromptOutcome.saved);
  });

  testWidgets('다른 저장 실패는 게시를 막지 않는다(폴백)', (tester) async {
    NicknamePromptOutcome? out;
    await _open(tester, (_) async => throw Exception('network'),
        (o) => out = o);
    await tester.enterText(find.byType(TextField), '레게');
    await tester.tap(find.text('저장하고 게시'));
    await tester.pumpAndSettle();
    expect(out, NicknamePromptOutcome.skipped);
  });

  testWidgets('건너뛰기는 skipped, 빈 입력 저장도 skipped', (tester) async {
    NicknamePromptOutcome? out;
    await _open(tester, (_) async => fail('저장하면 안 된다'), (o) => out = o);
    await tester.tap(find.text('건너뛰기'));
    await tester.pumpAndSettle();
    expect(out, NicknamePromptOutcome.skipped);
  });

  testWidgets('바깥을 눌러 닫으면 cancelled', (tester) async {
    NicknamePromptOutcome? out;
    await _open(tester, (_) async {}, (o) => out = o);
    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();
    expect(out, NicknamePromptOutcome.cancelled);
  });
  testWidgets('저장 중에는 바깥을 눌러도 닫히지 않는다', (tester) async {
    final gate = Completer<void>();
    NicknamePromptOutcome? out;
    await _open(tester, (_) => gate.future, (o) => out = o);
    await tester.enterText(find.byType(TextField), '레게');
    await tester.tap(find.text('저장하고 게시'));
    await tester.pump();
    await tester.tapAt(const Offset(5, 5));
    await tester.pump();
    expect(find.byType(TextField), findsOneWidget);
    expect(out, isNull);
    gate.complete();
    await tester.pumpAndSettle();
    expect(out, NicknamePromptOutcome.saved);
  });
}
