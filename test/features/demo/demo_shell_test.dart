// 둘러보기(데모) 셸 — 계획서 Task 4.
import 'dart:io';

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vivanaut/core/router/router_top_path.dart';
import 'package:vivanaut/features/demo/presentation/demo_shell.dart';
import 'package:vivanaut/shared/widgets/glass_dock.dart';
import 'package:vivanaut/shared/widgets/redesign_tab_header.dart';

import 'support/tap_all.dart';

void main() {
  // 헬퍼 자체 검사 — 기록기가 시도를 못 잡으면 아래 '0'은 의미가 없다.
  testWidgets('network log catches attempts', (tester) async {
    final network = installNetworkAttemptLog();
    final client = HttpClient();
    expect(() => client.getUrl(Uri.parse('https://example.invalid/')),
        throwsA(isA<SocketException>()));
    expect(network.attempts, isNotEmpty);
  });

  testWidgets('tap everything stays in demo', (tester) async {
    final network = installNetworkAttemptLog();
    final router = buildDemoTestRouter();
    await pumpDemoApp(tester, router);
    router.push('/demo');
    await tester.pumpAndSettle();
    expect(find.byType(DemoShell), findsOneWidget);

    final report = await tapEverythingInDemo(tester, router,
        midway: () => pauseAndResume(tester));

    // 탭마다 헤더 pill·관리·계정 세 곳은 있다.
    expect(report.taps, greaterThanOrEqualTo(4 * 3));
    expect(network.attempts, isEmpty, reason: '데모는 서버를 부르지 않는다');
    expect(report.visited.where((p) => !p.startsWith('/demo')), isEmpty,
        reason: '데모 안 누름은 /demo 밖으로 나가지 않는다: ${report.visited}');
    expect(routerTopPath(router), '/demo');
    expect(find.byType(DemoShell), findsOneWidget);
  });

  testWidgets('header manage and account open signup modal', (tester) async {
    final router = buildDemoTestRouter(initialLocation: '/demo');
    await pumpDemoApp(tester, router);
    final header = find.byType(RedesignTabHeader);
    expect(header, findsOneWidget, reason: '보이는 탭의 헤더 하나');

    await tester.tap(find.descendant(
        of: header, matching: find.byTooltip('redesign_manage'.tr())));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('viva_modal_surface')), findsOneWidget);
    expect(find.text('redesign_device_add'.tr()), findsNothing,
        reason: '실제 관리 메뉴(기기 추가 등)는 열리지 않는다');
    await tester.tap(find.byKey(const Key('viva_modal_cancel')));
    await tester.pumpAndSettle();

    await tester.tap(
        find.descendant(of: header, matching: find.byTooltip('home_account'.tr())));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('viva_modal_surface')), findsOneWidget);
    expect(routerTopPath(router), '/demo', reason: '/profile로 가지 않는다');
  });

  testWidgets('dock switches tab index only', (tester) async {
    final router = buildDemoTestRouter(initialLocation: '/demo');
    await pumpDemoApp(tester, router);
    for (final i in [2, 1, 3, 0]) {
      await tapDemoDock(tester, i);
      expect(tester.widget<GlassDock>(find.byType(GlassDock)).currentIndex, i);
      expect(routerTopPath(router), '/demo');
    }
  });

  testWidgets('hidden tab tickers are off', (tester) async {
    final router = buildDemoTestRouter(initialLocation: '/demo');
    await pumpDemoApp(tester, router);
    bool tickerOn(Type tab) =>
        TickerMode.of(tester.element(find.byType(tab, skipOffstage: false)));

    expect(tickerOn(DemoHomeTab), isTrue);
    expect(tickerOn(DemoCameraTab), isFalse);
    expect(tickerOn(DemoPetsTab), isFalse);
    expect(tickerOn(DemoCommunityTab), isFalse);
    expect(find.byType(DemoCameraTab), findsNothing, reason: '숨긴 탭은 offstage다');

    await tapDemoDock(tester, 1);
    expect(tickerOn(DemoHomeTab), isFalse);
    expect(tickerOn(DemoCameraTab), isTrue);
  });
}
