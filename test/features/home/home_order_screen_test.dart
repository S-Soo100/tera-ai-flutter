// 카드 순서 변경(Figma 2303:18329).
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
// ignore: depend_on_referenced_packages
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vivanaut/core/theme/app_text_scaler.dart';
import 'package:vivanaut/core/theme/app_theme.dart';
import 'package:vivanaut/features/auth/presentation/auth_providers.dart';
import 'package:vivanaut/features/home/domain/home_card.dart';
import 'package:vivanaut/features/home/presentation/home_card_providers.dart';
import 'package:vivanaut/features/home/presentation/home_order_screen.dart';
import 'package:vivanaut/features/my_cage/presentation/widgets/management_widgets.dart';

import '../notification/notification_repository_test.dart'
    show notificationUser;
import 'control/schedule_sheet_fixtures.dart' show loadKo;
import 'home_card_fixtures.dart';

const _cards = [
  HomeCard(id: '1', kind: HomeCardKind.cageOnly, name: '크레 1번 사육장'),
  HomeCard(id: '2', kind: HomeCardKind.integrated, name: '레오파드 사육장'),
  HomeCard(id: '3', kind: HomeCardKind.camOnly, name: '거실'),
  HomeCard(id: '4', kind: HomeCardKind.cageOnly, name: '3번 사육장'),
  HomeCard(id: '5', kind: HomeCardKind.cageOnly, name: '4번 사육장'),
];

Future<MemoryOrderStore> _pump(WidgetTester tester,
    {List<HomeCard> cards = _cards,
    Size size = const Size(393, 852),
    double scale = 1,
    bool dark = false}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.reset);
  final store = MemoryOrderStore();
  await tester.pumpWidget(ProviderScope(
      overrides: [
        currentUserProvider.overrideWithValue(notificationUser('u')),
        homeCardOrderStoreProvider.overrideWithValue(store),
        homeCardsProvider.overrideWith((ref) => AsyncData(
            applyCardOrder(cards, ref.watch(homeCardOrderProvider)))),
      ],
      child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: dark ? AppTheme.dark : AppTheme.light,
          locale: const Locale('ko'),
          supportedLocales: const [Locale('ko')],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(
                  padding: const EdgeInsets.only(top: 62, bottom: 34),
                  textScaler: AppTextScaler(TextScaler.linear(scale))),
              child: child!),
          home: Builder(
              builder: (context) => TextButton(
                  onPressed: () => Navigator.of(context).push<void>(
                      MaterialPageRoute(
                          builder: (_) => const HomeOrderScreen())),
                  child: const Text('open'))))));
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
  return store;
}

Finder _row(String id) => find.byKey(HomeOrderScreen.rowKey(id));
Finder _handle(String id) => find.byKey(HomeOrderScreen.handleKey(id));

List<String> _shown(WidgetTester tester) => [..._cards]
    .map((c) => c.id)
    .toList()
  ..sort((a, b) =>
      tester.getTopLeft(_row(a)).dy.compareTo(tester.getTopLeft(_row(b)).dy));

/// 손잡이를 잡아 [rows]줄 아래로 끈다. 길게 누르지 않는다.
Future<void> _dragDown(WidgetTester tester, String id, int rows) async {
  final g = await tester.startGesture(tester.getCenter(_handle(id)));
  await tester.pump(const Duration(milliseconds: 20));
  for (var i = 0; i < rows * 8; i++) {
    await g.moveBy(const Offset(0, 8));
    await tester.pump(const Duration(milliseconds: 20));
  }
  await g.moveBy(const Offset(0, 6));
  await tester.pump(const Duration(milliseconds: 300));
  await g.up();
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(loadKo);

  testWidgets('Figma 좌표와 글자', (tester) async {
    await _pump(tester);
    expect(
        tester.getRect(find.descendant(
            of: find.byType(ManagementTopBar),
            matching: find.byType(IconButton))),
        const Rect.fromLTWH(12, 62, 44, 44));
    final title = find.text('기기 순서 변경');
    expect(tester.getCenter(title), const Offset(196.5, 84));
    for (final (i, c) in _cards.indexed) {
      final top = 118.0 + 64 * i;
      expect(tester.getRect(_row(c.id)), Rect.fromLTWH(12, top, 369, 64));
      final circle = tester.getRect(find.descendant(
          of: _row(c.id), matching: find.byType(ManagementItemIcon)));
      expect(circle.left, 28);
      expect(circle.size, const Size(36, 36));
      expect(circle.top, closeTo(top + 13.75, .76));
      expect(tester.getTopLeft(find.text(c.name)).dx, 76);
      expect(tester.getTopLeft(find.text(c.name)).dy, closeTo(top + 11.5, 1));
      final icon = tester.getRect(find.descendant(
          of: _handle(c.id), matching: find.byType(Icon)));
      expect(icon.left, 333);
      expect(icon.size, const Size(32, 32));
      // 손가락으로 잡을 자리.
      expect(tester.getSize(_handle(c.id)).width, greaterThanOrEqualTo(48));
      expect(tester.getSize(_handle(c.id)).height, greaterThanOrEqualTo(48));
    }
    expect(tester.getRect(find.byKey(HomeOrderScreen.confirmKey)),
        const Rect.fromLTWH(12, 696, 369, 56));

    void style(Finder f, double size, FontWeight weight, Color color) {
      final s = tester.widget<Text>(f).style!;
      expect((s.fontSize, s.fontWeight, s.color), (size, weight, color));
    }

    style(title, 16, FontWeight.w700, const Color(0xFF1E1E1E));
    style(find.text('거실'), 16, FontWeight.w600, const Color(0xFF3C3C3C));
    style(find.text('크레캠'), 14, FontWeight.w500, const Color(0xFF949090));
    expect(find.text('사육 모듈'), findsNWidgets(3));
    expect(find.text('통합 모듈'), findsOneWidget);
    expect(find.text('확인'), findsOneWidget);
    expect(find.textContaining('히터'), findsNothing);
    expect(tester.widget<Scaffold>(find.byType(Scaffold)).backgroundColor,
        Colors.white);
  });

  testWidgets('손잡이를 바로 끌어 옮기고 [확인] → 저장', (tester) async {
    final store = await _pump(tester);
    await _dragDown(tester, '1', 2);
    expect(_shown(tester), ['2', '3', '1', '4', '5']);
    await tester.tap(find.byKey(HomeOrderScreen.confirmKey));
    await tester.pumpAndSettle();
    expect(find.byType(HomeOrderScreen), findsNothing);
    expect(store.values['u'], ['2', '3', '1', '4', '5']);
  });

  for (final system in [false, true]) {
    testWidgets('옮긴 뒤 ${system ? '안드로이드 뒤로' : '뒤로가기'} → 저장', (tester) async {
      final store = await _pump(tester);
      await _dragDown(tester, '4', 1);
      if (system) {
        await tester.binding.handlePopRoute();
      } else {
        await tester.tap(find.byTooltip('뒤로'));
      }
      await tester.pumpAndSettle();
      expect(find.byType(HomeOrderScreen), findsNothing);
      expect(store.values['u'], ['1', '2', '3', '5', '4']);
    });
  }

  testWidgets('손잡이가 아닌 곳을 끌면 순서가 바뀌지 않고, 보기만 하면 저장하지 않는다',
      (tester) async {
    final store = await _pump(tester);
    await tester.timedDrag(find.text('크레 1번 사육장'), const Offset(0, 150),
        const Duration(milliseconds: 600));
    await tester.pumpAndSettle();
    expect(_shown(tester), ['1', '2', '3', '4', '5']);
    await tester.tap(find.byKey(HomeOrderScreen.confirmKey));
    await tester.pumpAndSettle();
    expect(store.values, isEmpty);
  });

  testWidgets('화면 낭독기로 위·아래로 옮길 수 있다', (tester) async {
    final semantics = tester.ensureSemantics();
    final store = await _pump(tester);
    SemanticsNode node(String id) => tester.getSemantics(_row(id));
    List<String?> actions(String id) => [
          for (final a in node(id).getSemanticsData().customSemanticsActionIds!)
            CustomSemanticsAction.getAction(a)!.label
        ];
    expect(node('1').label, contains('크레 1번 사육장'));
    expect(node('1').label, contains('사육 모듈'));
    expect(actions('1'), unorderedEquals(['아래로 이동', '끝으로 이동']));
    expect(actions('3'),
        unorderedEquals(['시작으로 이동', '위로 이동', '아래로 이동', '끝으로 이동']));
    tester.binding.performSemanticsAction(SemanticsActionEvent(
        type: SemanticsAction.customAction,
        viewId: tester.view.viewId,
        nodeId: node('3').id,
        arguments: CustomSemanticsAction.getIdentifier(
            const CustomSemanticsAction(label: '위로 이동'))));
    await tester.pumpAndSettle();
    expect(_shown(tester), ['1', '3', '2', '4', '5']);
    expect(store.values['u'], ['1', '3', '2', '4', '5']);
    semantics.dispose();
  });

  testWidgets('카드가 많으면 마지막 줄이 [확인] 위로 올라온다', (tester) async {
    await _pump(tester, cards: [
      for (var i = 0; i < 20; i++)
        HomeCard(id: '$i', kind: HomeCardKind.cageOnly, name: '사육장 $i')
    ]);
    await tester.fling(find.text('사육장 3'), const Offset(0, -2000), 6000);
    await tester.pumpAndSettle();
    expect(tester.getRect(_row('19')).bottom,
        lessThan(tester.getRect(find.byKey(HomeOrderScreen.confirmKey)).top));
  });

  for (final dark in [false, true]) {
    testWidgets('320 폭·글자 2배에서 넘치지 않는다 (다크 $dark)', (tester) async {
      await _pump(tester,
          size: const Size(320, 640),
          scale: 2,
          dark: dark,
          cards: const [
            HomeCard(
                id: '1',
                kind: HomeCardKind.integrated,
                name: '이름이 아주아주 긴 사육장 이름입니다'),
            HomeCard(id: '2', kind: HomeCardKind.camOnly, name: '거실'),
          ]);
      expect(tester.takeException(), isNull);
      await _dragDown(tester, '1', 2);
      expect(tester.takeException(), isNull);
    });
  }
}
