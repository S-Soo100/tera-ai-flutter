// 둘러보기(데모) 홈·환경 상세 — 계획서 docs/superpowers/plans/2026-12-17-demo-browse.md
// Task 5 Step 2.
//
// 시각은 demoClockProvider로 2026-12-17(목) 15:10 로컬에 고정한다. 데모 기록은
// 기준일(KST 10-09)이 오늘이 되도록 옮겨지고, 로컬 벽시계가 원본 KST 벽시계와
// 같다(demo_fixture.dart rebasedTo).
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:vivanaut/core/router/router_top_path.dart';
import 'package:vivanaut/core/theme/app_theme.dart';
import 'package:vivanaut/features/demo/presentation/demo_env_detail_screen.dart';
import 'package:vivanaut/features/demo/presentation/demo_home_tab.dart';
import 'package:vivanaut/features/demo/presentation/widgets/demo_control_grid.dart';
import 'package:vivanaut/features/demo/presentation/widgets/demo_env_summary_card.dart';
import 'package:vivanaut/features/demo/presentation/widgets/demo_live_loop.dart';
import 'package:vivanaut/features/home/presentation/widgets/cage_device_tile.dart';
import 'package:vivanaut/features/home/presentation/widgets/control_feedback.dart';
import 'package:vivanaut/features/home/presentation/widgets/control_log_list.dart';
import 'package:vivanaut/features/home/presentation/widgets/env_day_chart.dart';
import 'package:vivanaut/shared/domain/actuator_marker.dart';

import 'support/tap_all.dart';

/// 10-09 KST 15:00 칸의 SQL 결과값(tools/demo/export_demo_cage.sql —
/// demo_fixture_test.dart와 같은 상수).
const _t1500 = 25.80744500846;
const _h1500 = 50.7543147208122;

final _now = DateTime(2026, 12, 17, 15, 10);

/// 환경 상세용 넓은 화면 — 이 테스트는 번역 없이 키를 그대로 그려, 제어 기록
/// 줄의 값 칸('env_detail_env_value' 키 글자)이 실제 문구("25.8° 50%")보다
/// 길어 393 폭에서 넘친다. 실제 문구의 폭 검사는 Task 9 글자 크기 테스트 몫이다.
const _wide = Size(600, 1000);

/// 데모를 [_now]에 고정해 띄운다. 라우터는 실제 데모 라우트를 쓴다.
Future<GoRouter> _pumpDemo(WidgetTester tester,
    {Size size = const Size(393, 852)}) async {
  final router = buildDemoTestRouter(initialLocation: '/demo');
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  addTearDown(router.dispose);
  await tester.pumpWidget(ProviderScope(
    overrides: [demoClockProvider.overrideWithValue(() => _now)],
    child: MaterialApp.router(theme: AppTheme.light, routerConfig: router),
  ));
  await tester.pumpAndSettle();
  return router;
}

CageDeviceTile _tile(WidgetTester tester, Key key) =>
    tester.widget<CageDeviceTile>(find.byKey(key));

/// 안내·토스트 타이머를 흘려보낸다.
Future<void> _settleNotices(WidgetTester tester) async {
  await tester.pump(const Duration(seconds: 5));
  await tester.pumpAndSettle();
}

Future<void> _openEnvDetail(WidgetTester tester, GoRouter router) async {
  await tester.tap(find.byKey(DemoEnvSummaryCard.cardKey));
  await tester.pumpAndSettle();
  expect(routerTopPath(router), DemoEnvDetailScreen.path);
}

List<(int, int)> _times(Iterable<DateTime> at) =>
    [for (final t in at) (t.toLocal().hour, t.toLocal().minute)];

void main() {
  testWidgets('home shows current bucket values', (tester) async {
    await _pumpDemo(tester);
    final card =
        tester.widget<DemoEnvSummaryCard>(find.byType(DemoEnvSummaryCard));
    // 15:10이면 15:00 칸 값 그대로(날짜만 옮김, 값은 기준 기록).
    expect(card.temperature, _t1500);
    expect(card.humidity, _h1500);
    // 오늘 최고·최저는 지금까지의 칸에서 — 비어 있지 않다.
    expect(card.extremes?.tempMax, isNotNull);
    expect(card.extremes!.tempMax!, greaterThanOrEqualTo(_t1500));
    // 위젯 테스트엔 비디오 플랫폼이 없어 라이브 자리는 폴백 면이다(Step 1).
    expect(find.byKey(DemoLiveLoop.fallbackKey), findsOneWidget);
  });

  testWidgets('grid order and heat mat disabled', (tester) async {
    final network = installNetworkAttemptLog();
    final router = await _pumpDemo(tester);
    final names = tester
        .widgetList<CageDeviceTile>(find.byType(CageDeviceTile))
        .map((t) => t.name)
        .toList();
    expect(names,
        ['device_vent_fan', 'device_mist', 'device_cool_fan', 'device_led']);
    expect(_tile(tester, DemoControlGrid.heatMatKey).status,
        'device_state_disabled');

    // 실제 앱과 같은 '사용할 수 없는 기능' 안내 — 상태는 그대로.
    await tester.tap(find.byKey(DemoControlGrid.heatMatKey));
    await tester.pump();
    expect(find.text('feature_unavailable_toast'), findsOneWidget);
    expect(_tile(tester, DemoControlGrid.heatMatKey).status,
        'device_state_disabled');
    expect(find.text('demo_notice_not_sent'), findsNothing);
    expect(network.attempts, isEmpty);
    expect(routerTopPath(router), '/demo');
    await _settleNotices(tester);
  });

  testWidgets('fan tap toggles locally and shows notice', (tester) async {
    final network = installNetworkAttemptLog();
    final router = await _pumpDemo(tester);
    expect(_tile(tester, DemoControlGrid.ventFanKey).status, 'device_state_off');

    await tester.tap(find.byKey(DemoControlGrid.ventFanKey));
    await tester.pump();
    expect(_tile(tester, DemoControlGrid.ventFanKey).status, 'device_state_on');
    expect(_tile(tester, DemoControlGrid.ventFanKey).active, isTrue);
    expect(find.text('demo_notice_not_sent'), findsOneWidget);
    expect(find.byType(SnackBar), findsNothing,
        reason: '홈 제어 안내는 스낵바가 아니라 ControlFeedback');

    await tester.tap(find.byKey(DemoControlGrid.ventFanKey));
    await tester.pump();
    expect(_tile(tester, DemoControlGrid.ventFanKey).status, 'device_state_off');
    expect(find.text('demo_notice_not_sent'), findsOneWidget,
        reason: '새 안내가 이전 것을 대신한다(쌓이지 않음)');

    expect(network.attempts, isEmpty, reason: '데모 제어는 서버를 부르지 않는다');
    expect(routerTopPath(router), '/demo');
    await _settleNotices(tester);
  });

  testWidgets('demo_mist_ignores_repeat_while_running', (tester) async {
    final network = installNetworkAttemptLog();
    await _pumpDemo(tester);
    expect(_tile(tester, DemoControlGrid.mistKey).status, 'device_state_off');

    await tester.tap(find.byKey(DemoControlGrid.mistKey));
    await tester.pump();
    expect(_tile(tester, DemoControlGrid.mistKey).status, 'device_state_running');
    expect(find.text('demo_notice_not_sent'), findsOneWidget);

    // 안내를 걷고 분무 중에 다시 누른다 — 무시, 안내도 다시 뜨지 않는다.
    ControlFeedback.hideCurrent();
    await tester.pump();
    expect(find.text('demo_notice_not_sent'), findsNothing);
    await tester.tap(find.byKey(DemoControlGrid.mistKey));
    await tester.pump(const Duration(seconds: 1));
    expect(_tile(tester, DemoControlGrid.mistKey).status, 'device_state_running');
    expect(find.text('demo_notice_not_sent'), findsNothing);

    // kDemoMistDuration(3초)가 지나면 돌아온다 — 처음 누른 때부터 3초.
    await tester.pump(kDemoMistDuration - const Duration(seconds: 1));
    await tester.pump();
    expect(_tile(tester, DemoControlGrid.mistKey).status, 'device_state_off');

    // 끝난 뒤에는 다시 누를 수 있다.
    await tester.tap(find.byKey(DemoControlGrid.mistKey));
    await tester.pump();
    expect(_tile(tester, DemoControlGrid.mistKey).status, 'device_state_running');
    expect(find.text('demo_notice_not_sent'), findsOneWidget);
    expect(network.attempts, isEmpty);
    await _settleNotices(tester);
  });

  testWidgets('env detail today has no log and yesterday shows mists',
      (tester) async {
    final router = await _pumpDemo(tester, size: _wide);
    await _openEnvDetail(tester, router);

    ControlLogList log() =>
        tester.widget<ControlLogList>(find.byType(ControlLogList));
    await tester.ensureVisible(find.byType(ControlLogList));
    expect(log().entries, isEmpty);
    expect(find.text('env_detail_empty_log'), findsOneWidget);

    await tester.tap(find.byKey(DemoEnvDetailScreen.dayPrevKey));
    await tester.pumpAndSettle();
    final entries = log().entries;
    expect(entries, hasLength(2));
    expect(entries.every((e) => e.kind == MarkerKind.mist), isTrue);
    expect(_times(entries.map((e) => e.at)), [(8, 36), (20, 15)]);
    expect(
        entries
            .map((e) => DateTime(e.at.toLocal().year, e.at.toLocal().month,
                e.at.toLocal().day))
            .toSet(),
        {DateTime(2026, 12, 16)});

    // 뒤로가기로 홈에 돌아온다.
    await tester.tap(find.byKey(DemoEnvDetailScreen.closeKey));
    await tester.pumpAndSettle();
    expect(routerTopPath(router), '/demo');
  });

  testWidgets('env detail today chart ends at now', (tester) async {
    final router = await _pumpDemo(tester, size: _wide);
    await _openEnvDetail(tester, router);

    final chart = tester.widget<EnvDayChart>(find.byType(EnvDayChart)).data;
    const nowFraction = (15 * 60 + 10) / (24 * 60);
    expect(chart.tempPoints, isNotEmpty);
    expect(chart.humidPoints, isNotEmpty);
    // 마지막 점이 15:00 칸이고, 지금 뒤로는 점이 없다.
    expect(chart.tempPoints.last.x, closeTo(15 / 24, 1e-9));
    expect(chart.humidPoints.last.x, closeTo(15 / 24, 1e-9));
    expect(chart.tempPoints.every((p) => p.x <= nowFraction), isTrue);
    expect(chart.humidPoints.every((p) => p.x <= nowFraction), isTrue);
  });

  // 격리 실행 확인(계획서 Task 4 절차를 환경 상세 안까지) — tapEverythingInDemo는
  // 탭 안만 누르고 하위 화면은 pop한다.
  testWidgets('tap everything in env detail stays offline', (tester) async {
    final network = installNetworkAttemptLog();
    final router = await _pumpDemo(tester, size: _wide);
    await _openEnvDetail(tester, router);

    // 닫기(✕)는 화면을 떠나므로 마지막에 따로 누른다 — 버튼 안쪽 InkWell까지 뺀다.
    bool insideClose(Element e) {
      if (e.widget.key == DemoEnvDetailScreen.closeKey) return true;
      var inside = false;
      e.visitAncestorElements((a) {
        inside = a.widget.key == DemoEnvDetailScreen.closeKey;
        return !inside;
      });
      return inside;
    }

    Finder targets() => find.byElementPredicate((e) {
          final w = e.widget;
          return (w is InkWell ||
                  w is GestureDetector ||
                  w is ButtonStyleButton) &&
              !insideClose(e);
        });
    var taps = 0;
    for (final weekly in [false, true]) {
      await tester.tap(find.byKey(weekly
          ? DemoEnvDetailScreen.segmentWeeklyKey
          : DemoEnvDetailScreen.segmentDailyKey));
      await tester.pumpAndSettle();
      for (var i = 0;; i++) {
        final found = targets().evaluate().toList();
        if (i >= found.length) break;
        final target = find.byElementPredicate((e) => identical(e, found[i]));
        await tester.ensureVisible(target);
        await tester.pumpAndSettle();
        await tester.tap(target, warnIfMissed: false);
        taps++;
        await tester.pumpAndSettle();
        expect(routerTopPath(router), DemoEnvDetailScreen.path);
      }
    }
    expect(taps, greaterThan(4));
    expect(network.attempts, isEmpty);

    await tester.tap(find.byKey(DemoEnvDetailScreen.closeKey));
    await tester.pumpAndSettle();
    expect(routerTopPath(router), '/demo');
  });
}
