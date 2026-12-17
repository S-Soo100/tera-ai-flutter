// 둘러보기(데모) 마이크레 — 계획서 docs/superpowers/plans/2026-12-17-demo-browse.md
// Task 7. 개체는 '크레'·크레스티드 게코(사용자 결정 5), 사진이 없으면 자리표시.
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:vivanaut/core/router/router_top_path.dart';
import 'package:vivanaut/features/demo/domain/demo_media.dart';
import 'package:vivanaut/features/demo/presentation/demo_shell.dart';
import 'package:vivanaut/shared/widgets/figma_icon.dart';

import 'support/tap_all.dart';

/// 데모를 띄우고 마이크레 탭(독 2번)으로 간다.
Future<GoRouter> _pumpPetsTab(WidgetTester tester) async {
  final router = buildDemoTestRouter(initialLocation: '/demo');
  await pumpDemoApp(tester, router);
  await tapDemoDock(tester, 2);
  return router;
}

Finder _inProfile(Finder matching) =>
    find.descendant(of: find.byKey(DemoPetsTab.profileKey), matching: matching);

void main() {
  testWidgets('shows pet name and species', (tester) async {
    await _pumpPetsTab(tester);
    expect(find.byKey(DemoPetsTab.profileKey), findsOneWidget);
    expect(_inProfile(find.text('demo_pet_name'.tr())), findsOneWidget);
    expect(_inProfile(find.text('demo_pet_species'.tr())), findsOneWidget);
    expect('demo_pet_name'.tr(), '크레');
    expect('demo_pet_species'.tr(), '크레스티드 게코');
    // 성별은 정해 주지 않았다 — 실제 앱의 '미확인'으로 둔다(값을 지어내지 않음).
    expect(_inProfile(find.text('activity_sex_unknown'.tr())), findsOneWidget);
  });

  testWidgets('edit opens signup modal', (tester) async {
    final network = installNetworkAttemptLog();
    final router = await _pumpPetsTab(tester);
    await tester.tap(find.byKey(DemoPetsTab.editKey));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('viva_modal_surface')), findsOneWidget);
    expect(routerTopPath(router), '/demo', reason: '개체 수정 화면으로 가지 않는다');
    expect(network.attempts, isEmpty);
  });

  testWidgets('no photo shows placeholder', (tester) async {
    expect(DemoMedia.petPhoto, isNull, reason: '사진을 받기 전 상태를 검사한다');
    await _pumpPetsTab(tester);
    final placeholder = find.byKey(DemoPetsTab.placeholderKey);
    expect(placeholder, findsOneWidget);
    expect(tester.widget<Image>(placeholder).image, FigmaImages.petPlaceholder);
    expect(find.byKey(DemoPetsTab.photoKey), findsNothing);
  });

  testWidgets('photo path shows bundled photo', (tester) async {
    final router = GoRouter(
      initialLocation: '/t',
      routes: [
        GoRoute(
            path: '/t',
            builder: (_, __) => DemoPetsTab(
                photo: DemoMedia.clips.isEmpty
                    ? null
                    : DemoMedia.clips.first.thumb)),
      ],
    );
    await pumpDemoApp(tester, router);
    expect(find.byKey(DemoPetsTab.photoKey), findsOneWidget);
    expect(find.byKey(DemoPetsTab.placeholderKey), findsNothing);
  });

  testWidgets('no activity chart in demo pets', (tester) async {
    await _pumpPetsTab(tester);
    // 활동 그래프는 넣지 않는다(계획서 선택지 7).
    expect(find.byKey(const Key('activity_day_chart')), findsNothing);
    expect(find.byKey(const Key('activity_week_chart')), findsNothing);
  });
}
