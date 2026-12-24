import 'dart:convert';
import 'dart:io';

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vivanaut/core/theme/app_theme.dart';
import 'package:vivanaut/features/my_cage/data/redesign_group_repository.dart';
import 'package:vivanaut/features/my_cage/domain/redesign_management.dart';
import 'package:vivanaut/features/my_cage/presentation/device_management_controller.dart';
import 'package:vivanaut/features/my_cage/presentation/pairing_pet_selection_screen.dart';
import 'package:vivanaut/features/my_cage/presentation/widgets/link_flow_layout.dart';
import 'package:vivanaut/features/my_pets/domain/pet.dart';
import 'package:vivanaut/shared/widgets/figma_icon.dart';
import '../../helpers/fake_lcd_name_sync.dart';

class _Strings extends AssetLoader {
  const _Strings();
  @override
  Future<Map<String, dynamic>> load(String p, Locale l) async =>
      jsonDecode(File('assets/l10n/ko.json').readAsStringSync())
          as Map<String, dynamic>;
}

/// 기기·도마뱀 연결 화면 공용 배치(Figma 섹션 2619:23089, 2026-12-24).
void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
    await EasyLocalization.ensureInitialized();
    final font = FontLoader('Pretendard');
    for (final weight in ['Regular', 'Medium', 'SemiBold', 'Bold']) {
      font.addFont(rootBundle.load('assets/fonts/Pretendard-$weight.otf'));
    }
    await font.load();
  });

  const contentKey = Key('content');
  const footerKey = Key('footer');

  Future<void> pump(WidgetTester tester,
      {required double height,
      double footerHeight = 112,
      Size size = const Size(393, 852)}) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    tester.view.padding = const FakeViewPadding(top: 62, bottom: 34);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(
            body: LinkFlowLayout(
                content: SizedBox(key: contentKey, height: height),
                footer: SizedBox(key: footerKey, height: footerHeight)))));
    await tester.pumpAndSettle();
  }

  Rect content(WidgetTester tester) =>
      tester.getRect(find.byKey(contentKey));

  for (final height in [136.0, 184.0, 424.0, 560.0]) {
    testWidgets('높이 $height 내용의 가운데는 화면 정중앙보다 60 위', (tester) async {
      await pump(tester, height: height);
      expect(content(tester).center.dy, 366);
      expect(content(tester).width, 393);
      expect(tester.getRect(find.byKey(footerKey)),
          const Rect.fromLTWH(12, 696, 369, 112));
    });
  }

  testWidgets('작은 화면도 같은 규칙', (tester) async {
    await pump(tester, height: 200, size: const Size(320, 640));
    expect(content(tester).center.dy, 640 / 2 - 60);
  });

  testWidgets('넘치면 안전 영역+24부터 채우고, 끝까지 내리면 버튼 위로 올라온다', (tester) async {
    await pump(tester, height: 900);
    expect(content(tester).top, 62 + 24);
    await tester.drag(
        find.byType(SingleChildScrollView), const Offset(0, -2000));
    await tester.pumpAndSettle();
    expect(content(tester).bottom, 852 - 34 - 138);
  });

  testWidgets('버튼 영역이 커져도 마지막 줄이 가리지 않는다', (tester) async {
    await pump(tester, height: 900, footerHeight: 220);
    await tester.drag(
        find.byType(SingleChildScrollView), const Offset(0, -2000));
    await tester.pumpAndSettle();
    expect(content(tester).bottom,
        lessThanOrEqualTo(tester.getRect(find.byKey(footerKey)).top - 16));
  });

  testWidgets('아주 낮은 화면에서도 깨지지 않는다', (tester) async {
    await pump(tester, height: 100, size: const Size(320, 280));
    expect(tester.takeException(), isNull);
    expect(content(tester).top, 62 + 24);
  });

  // 기기 → 도마뱀 연결: Figma 2619:23410(한 마리) / 2619:23359(여러 마리).
  for (final (count, title, titleTop, cardTop) in [
    (1, '기기와 도마뱀을 연결합니다', 274.0, 346.0),
    (3, '기기와 어떤 도마뱀을 연결할까요?', 154.0, 226.0),
  ]) {
    testWidgets('도마뱀 고르기 좌표 — $count마리', (tester) async {
      tester.view.physicalSize = const Size(393, 852);
      tester.view.devicePixelRatio = 1;
      tester.view.padding = const FakeViewPadding(top: 62, bottom: 34);
      addTearDown(tester.view.reset);
      final now = DateTime(2026, 12, 24);
      await tester.pumpWidget(EasyLocalization(
          supportedLocales: const [Locale('ko')],
          startLocale: const Locale('ko'),
          path: 'assets/l10n',
          assetLoader: const _Strings(),
          child: Builder(
              builder: (context) => ProviderScope(
                      overrides: [
                        managementInventoryProvider
                            .overrideWith((ref) async => ManagementInventory(
                                    groups: const [
                                      ManagementGroup(id: 'g', name: '사육 환경 1')
                                    ],
                                    items: [
                                      for (var i = 0; i < count; i++)
                                        ManagementItem(
                                            key: ManagementKey(
                                                kind: ManagementKind.pet,
                                                id: 'p$i'),
                                            name: '크레 이름'),
                                    ])),
                        fakeLcdNameSyncOverride(),
                        redesignGroupRepositoryProvider.overrideWith((ref) =>
                            RedesignGroupRepository(
                                loadRows: (_) async => [],
                                rpc: (_, __) async => null)),
                        pairingPetsProvider.overrideWith((ref) => [
                              for (var i = 0; i < count; i++)
                                Pet(
                                    id: 'p$i',
                                    name: '크레 이름',
                                    speciesId: 'crested-gecko',
                                    speciesName: '크레스티드 게코',
                                    sex: 'female',
                                    morph: '아잔틱 릴리 화이트',
                                    weight: 21,
                                    createdAt: now,
                                    updatedAt: now),
                            ]),
                      ],
                      child: MaterialApp(
                          theme: AppTheme.light,
                          locale: context.locale,
                          supportedLocales: context.supportedLocales,
                          localizationsDelegates: context.localizationDelegates,
                          home:
                              const PairingPetSelectionScreen(groupId: 'g'))))));
      await tester.pumpAndSettle();
      Matcher near(double value) => closeTo(value, 0.5);
      void at(Rect rect, double left, double top) {
        expect(rect.left, near(left));
        expect(rect.top, near(top));
      }

      expect(tester.getRect(find.text(title)).top, near(titleTop));
      expect(tester.getRect(find.text('도마뱀의 활동 리포트를 받아볼수 있어요')).top,
          near(titleTop + 29));
      final first = find.byKey(const Key('pairing_pet_p0'));
      final card = tester.getRect(first);
      expect((card.left, card.size), (24, const Size(345, 112)));
      expect(card.top, near(cardTop));
      Finder inCard(String text) =>
          find.descendant(of: first, matching: find.text(text));
      at(tester.getRect(inCard('크레 이름')), 136, cardTop + 34);
      // 앞의 이름 글자 폭이 Figma보다 0.6 좁다(Figma 상자는 올림).
      expect(tester.getRect(inCard('암컷')).left, closeTo(210, 1));
      at(tester.getRect(inCard('아잔틱 릴리 화이트 | 21g')), 136, cardTop + 63.5);
      final check = find.descendant(
          of: first,
          matching: find.byWidgetPredicate(
              (w) => w is FigmaIcon && w.name.contains('check_box')));
      if (count == 1) {
        expect(check, findsNothing);
      } else {
        at(tester.getRect(check), 329, cardTop + 16);
        expect(tester.getRect(find.byKey(const Key('pairing_pet_p1'))).top,
            near(cardTop + 120));
      }
      expect(tester.getRect(find.byKey(const Key('pairing_pet_save'))),
          const Rect.fromLTWH(12, 696, 369, 56));
      expect(find.text('이 도마뱀과 연결하기'), findsOneWidget);
      expect(
          tester.getRect(find.byKey(const Key('pairing_pet_later'))).top, 752);
      expect(tester.takeException(), isNull);
    });
  }
}
