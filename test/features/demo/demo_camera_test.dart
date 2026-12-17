// 둘러보기(데모) 카메라 탭·클립 반복 재생 — 계획서
// docs/superpowers/plans/2026-12-17-demo-browse.md Task 6.
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:vivanaut/core/router/router_top_path.dart';
import 'package:vivanaut/features/demo/domain/demo_media.dart';
import 'package:vivanaut/features/demo/presentation/demo_clip_collection_screen.dart';
import 'package:vivanaut/features/demo/presentation/demo_clip_player_screen.dart';
import 'package:vivanaut/features/demo/presentation/demo_shell.dart';
import 'package:vivanaut/features/demo/presentation/widgets/demo_live_loop.dart';
import 'package:vivanaut/shared/domain/am_pm_time.dart';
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
        GoRoute(path: '/t', builder: (_, __) => const DemoCameraTab(clips: [])),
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

  testWidgets('clip player with out-of-range index falls back', (tester) async {
    final router = buildDemoTestRouter(initialLocation: '/demo/clip/99');
    await pumpDemoApp(tester, router);
    expect(find.byType(DemoClipPlayerScreen), findsOneWidget);
    expect(find.byKey(DemoClipPlayerScreen.fallbackKey), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  // 계획서 2026-12-17-demo-clips Task 2 — 입구 카드는 가입 모달 대신 데모
  // 하이라이트·북마크 화면을 연다.
  testWidgets('entry cards open demo collections', (tester) async {
    final router = await _pumpCameraTab(tester);
    expect(
        find.descendant(
            of: find.byKey(DemoCameraTab.highlightCardKey),
            matching: find.text('crecam_highlights_new'.tr())),
        findsOneWidget);
    expect(
        find.descendant(
            of: find.byKey(DemoCameraTab.bookmarkCardKey),
            matching: find.text('crecam_update_unknown'.tr())),
        findsOneWidget);

    // 하이라이트 — 3열 4칸.
    await tester.tap(find.byKey(DemoCameraTab.highlightCardKey));
    await tester.pumpAndSettle();
    expect(routerTopPath(router), '/demo/highlights');
    expect(find.byKey(_modal), findsNothing, reason: '가입 모달을 띄우지 않는다');
    for (var i = 0; i < 4; i++) {
      expect(find.byKey(DemoClipCollectionScreen.cellKey(i)), findsOneWidget,
          reason: 'highlight cell $i');
    }
    expect(find.byKey(DemoClipCollectionScreen.cellKey(4)), findsNothing);
    await tester.tap(find.byKey(DemoClipCollectionScreen.backKey));
    await tester.pumpAndSettle();
    expect(routerTopPath(router), '/demo');

    // 북마크 — 카드 3장, 첫 카드 머리는 원본에 찍힌 촬영 시각.
    await tester.tap(find.byKey(DemoCameraTab.bookmarkCardKey));
    await tester.pumpAndSettle();
    expect(routerTopPath(router), '/demo/bookmarks');
    expect(find.byKey(_modal), findsNothing, reason: '가입 모달을 띄우지 않는다');
    for (var i = 0; i < 3; i++) {
      await tester
          .ensureVisible(find.byKey(DemoClipCollectionScreen.cellKey(i)));
      await tester.pumpAndSettle();
      expect(find.byKey(DemoClipCollectionScreen.cellKey(i)), findsOneWidget,
          reason: 'bookmark card $i');
    }
    expect(find.byKey(DemoClipCollectionScreen.cellKey(3)), findsNothing);
    await tester.ensureVisible(find.byKey(DemoClipCollectionScreen.cellKey(0)));
    await tester.pumpAndSettle();
    expect(
        find.descendant(
            of: find.byKey(DemoClipCollectionScreen.cellKey(0)),
            matching: find.text(
                '2026. 09. 30 · ${formatAmPmTime(DateTime(2026, 9, 30, 19, 35))}')),
        findsOneWidget);
    await tester.tap(find.byKey(DemoClipCollectionScreen.backKey));
    await tester.pumpAndSettle();
    expect(routerTopPath(router), '/demo');
  });

  // 칸 순번 ↔ 재생 순번(계획서 Review Focus 1·2). 기대 경로는 계획서 표를
  // 글자 그대로 옮긴 것이다 — 매핑 목록을 다시 읽어 비교하면 표와 어긋나도
  // 통과하므로 쓰지 않는다. 모든 칸을 실제로 누르고(빗맞으면 경로 단언 실패),
  // 서버 요청이 없는지 본다.
  testWidgets('collection cells open mapped clips', (tester) async {
    final network = installNetworkAttemptLog();
    final router = await _pumpCameraTab(tester);
    const cases = [
      (
        DemoCameraTab.highlightCardKey,
        DemoCollection.highlights,
        ['/demo/clip/0', '/demo/clip/2', '/demo/clip/3', '/demo/clip/8'],
      ),
      (
        DemoCameraTab.bookmarkCardKey,
        DemoCollection.bookmarks,
        ['/demo/clip/4', '/demo/clip/5', '/demo/clip/6'],
      ),
    ];
    for (final (entry, kind, expected) in cases) {
      final path = DemoClipCollectionScreen.pathFor(kind);
      await tester.ensureVisible(find.byKey(entry));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(entry));
      await tester.pumpAndSettle();
      expect(routerTopPath(router), path);

      for (var p = 0; p < expected.length; p++) {
        final cell = find.byKey(DemoClipCollectionScreen.cellKey(p));
        await tester.ensureVisible(cell);
        await tester.pumpAndSettle();
        await tester.tap(cell);
        await tester.pumpAndSettle();
        expect(routerTopPath(router), expected[p], reason: '$kind 칸 $p');
        expect(find.byType(DemoClipPlayerScreen), findsOneWidget);

        await tester.tap(find.byKey(DemoClipPlayerScreen.closeKey));
        await tester.pumpAndSettle();
        expect(routerTopPath(router), path, reason: '닫으면 $kind 화면으로');
      }
      expect(find.byKey(DemoClipCollectionScreen.cellKey(expected.length)),
          findsNothing);

      await tester.tap(find.byKey(DemoClipCollectionScreen.backKey));
      await tester.pumpAndSettle();
      expect(routerTopPath(router), '/demo');
    }
    expect(network.attempts, isEmpty, reason: '데모는 서버를 부르지 않는다');
  });

  testWidgets('grid shows nine clips and the last opens /demo/clip/8',
      (tester) async {
    final router = await _pumpCameraTab(tester);
    for (var i = 0; i < 9; i++) {
      await tester.ensureVisible(find.byKey(DemoCameraTab.clipKey(i)));
      expect(find.byKey(DemoCameraTab.clipKey(i)), findsOneWidget);
    }
    expect(find.byKey(DemoCameraTab.clipKey(9)), findsNothing);

    await tester.ensureVisible(find.byKey(DemoCameraTab.clipKey(8)));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(DemoCameraTab.clipKey(8)));
    await tester.pumpAndSettle();
    expect(routerTopPath(router), '/demo/clip/8');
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
