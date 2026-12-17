// 둘러보기(데모) 카메라 탭·클립 반복 재생 — 계획서
// docs/superpowers/plans/2026-12-17-demo-browse.md Task 6.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:vivanaut/core/router/router_top_path.dart';
import 'package:vivanaut/features/demo/domain/demo_media.dart';
import 'package:vivanaut/features/demo/presentation/demo_clip_player_screen.dart';
import 'package:vivanaut/features/demo/presentation/demo_shell.dart';
import 'package:vivanaut/features/demo/presentation/widgets/demo_live_loop.dart';
import 'package:video_player/video_player.dart';

import 'support/tap_all.dart';

/// 데모를 띄우고 카메라 탭(독 1번)으로 간다.
Future<GoRouter> _pumpCameraTab(WidgetTester tester) async {
  final router = buildDemoTestRouter(initialLocation: '/demo');
  await pumpDemoApp(tester, router);
  await tapDemoDock(tester, 1);
  return router;
}

const _modal = Key('viva_modal_surface');
const _modalCancel = Key('viva_modal_cancel');

void main() {
  testWidgets('lists bundled clips', (tester) async {
    await _pumpCameraTab(tester);
    expect(DemoMedia.clips, isNotEmpty, reason: '번들 영상이 1개 이상 있다');
    for (var i = 0; i < DemoMedia.clips.length; i++) {
      await tester.ensureVisible(find.byKey(DemoCameraTab.clipKey(i)));
      expect(find.byKey(DemoCameraTab.clipKey(i)), findsOneWidget);
    }
    expect(find.byKey(DemoCameraTab.clipKey(DemoMedia.clips.length)),
        findsNothing);
    expect(find.byKey(DemoCameraTab.emptyKey), findsNothing);
    // 라이브 자리는 홈과 같은 반복 영상(위젯 테스트엔 비디오 플랫폼이 없어 폴백).
    expect(find.byType(DemoLiveLoop), findsOneWidget);
  });

  testWidgets('zero clips shows empty state', (tester) async {
    final router = GoRouter(
      initialLocation: '/t',
      routes: [
        GoRoute(
            path: '/t',
            builder: (_, __) => const DemoCameraTab(clips: [])),
      ],
    );
    await pumpDemoApp(tester, router);
    expect(find.byKey(DemoCameraTab.emptyKey), findsOneWidget);
    expect(find.byKey(DemoCameraTab.clipKey(0)), findsNothing);
    // 빈 목록이어도 라이브·입구 카드는 그대로다(카메라는 있고 영상만 없는 상태).
    expect(find.byKey(DemoCameraTab.highlightCardKey), findsOneWidget);
  });

  testWidgets('clip tap opens /demo/clip/0', (tester) async {
    final network = installNetworkAttemptLog();
    final router = await _pumpCameraTab(tester);
    await tester.ensureVisible(find.byKey(DemoCameraTab.clipKey(0)));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(DemoCameraTab.clipKey(0)));
    await tester.pumpAndSettle();

    expect(routerTopPath(router), '/demo/clip/0');
    expect(find.byType(DemoClipPlayerScreen), findsOneWidget);
    // 위젯 테스트엔 비디오 플랫폼이 없어 initialize()가 실패한다 → 썸네일 폴백.
    expect(find.byKey(DemoClipPlayerScreen.fallbackKey), findsOneWidget);
    expect(find.byType(VideoPlayer), findsNothing);
    expect(network.attempts, isEmpty);

    // 닫기(뒤로)로 카메라 탭에 돌아온다.
    await tester.tap(find.byKey(DemoClipPlayerScreen.closeKey));
    await tester.pumpAndSettle();
    expect(routerTopPath(router), '/demo');
    expect(tester.widget<DemoShell>(find.byType(DemoShell)), isNotNull);
  });

  testWidgets('clip player with out-of-range index falls back',
      (tester) async {
    final router = buildDemoTestRouter(initialLocation: '/demo/clip/99');
    await pumpDemoApp(tester, router);
    expect(find.byType(DemoClipPlayerScreen), findsOneWidget);
    expect(find.byKey(DemoClipPlayerScreen.fallbackKey), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('highlight card opens signup modal', (tester) async {
    final router = await _pumpCameraTab(tester);
    for (final key in [
      DemoCameraTab.highlightCardKey,
      DemoCameraTab.bookmarkCardKey,
    ]) {
      await tester.tap(find.byKey(key));
      await tester.pumpAndSettle();
      expect(find.byKey(_modal), findsOneWidget, reason: '$key');
      expect(routerTopPath(router), '/demo',
          reason: '실제 하이라이트·북마크 화면(/crecam/...)으로 가지 않는다');
      await tester.tap(find.byKey(_modalCancel));
      await tester.pumpAndSettle();
    }
  });

  testWidgets('tap everything stays in demo and opens clip', (tester) async {
    final network = installNetworkAttemptLog();
    final router = buildDemoTestRouter(initialLocation: '/demo');
    await pumpDemoApp(tester, router);

    final report = await tapEverythingInDemo(tester, router);

    expect(network.attempts, isEmpty, reason: '데모는 서버를 부르지 않는다');
    expect(report.visited.where((p) => !p.startsWith('/demo')), isEmpty,
        reason: '${report.visited}');
    expect(report.visited, contains('/demo/clip/0'),
        reason: '카메라 탭의 클립 칸도 눌렸다');
    expect(routerTopPath(router), '/demo');
  });
}
