// 둘러보기(데모) 커뮤니티 — 계획서 docs/superpowers/plans/2026-12-17-demo-browse.md
// Task 8. 예시 글은 부록 A 4개(사용자 승인), 사진이 없는 글은 글만 보인다.
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:vivanaut/core/router/router_top_path.dart';
import 'package:vivanaut/features/demo/domain/demo_media.dart';
import 'package:vivanaut/features/demo/domain/demo_posts.dart';
import 'package:vivanaut/features/demo/presentation/demo_shell.dart';
import 'package:vivanaut/features/demo/presentation/widgets/demo_post_card.dart';

import 'support/tap_all.dart';

const _modal = Key('viva_modal_surface');
const _modalCancel = Key('viva_modal_cancel');

/// 부록 A 원문(작성자, 본문) — ko.json 키가 이 문구를 그대로 담아야 한다.
const _appendixA = <(String, String)>[
  ('크레맘', '분무하고 나니까 바로 물방울 핥으러 나왔어요'),
  ('게코일기', '밤 10시쯤부터 활발해지는 게 영상으로 보이니 신기하네요'),
  ('초보집사', '저녁에 분무하면 습도가 올랐다가 아침까지 천천히 내려가요. 이 정도면 괜찮을까요?'),
  ('볏도마뱀집', '새 사육장 세팅 끝! 낮에는 25도 안팎으로 맞춰 뒀어요'),
];

/// 데모를 띄우고 커뮤니티 탭(독 3번)으로 간다.
Future<GoRouter> _pumpCommunityTab(WidgetTester tester) async {
  final router = buildDemoTestRouter(initialLocation: '/demo');
  await pumpDemoApp(tester, router);
  await tapDemoDock(tester, 3);
  return router;
}

Finder _scrollable() => find
    .descendant(
        of: find.byType(DemoCommunityTab), matching: find.byType(Scrollable))
    .first;

Future<void> _showPost(WidgetTester tester, int index) async {
  await tester.scrollUntilVisible(find.byKey(DemoPostCard.cardKey(index)), 120,
      scrollable: _scrollable());
  await tester.pumpAndSettle();
}

Finder _inPost(int index, Finder matching) => find.descendant(
    of: find.byKey(DemoPostCard.cardKey(index)), matching: matching);

void main() {
  test('demo posts are appendix A', () {
    expect(kDemoPosts, hasLength(_appendixA.length));
    for (final post in kDemoPosts) {
      expect(post.likeCount, inInclusiveRange(2, 12));
      expect(post.commentCount, inInclusiveRange(2, 12));
    }
    // 사진 자리: 1·2·4번 글만 사진(부록 A), 3번은 글만.
    expect([for (final p in kDemoPosts) p.photoSlot], [0, 1, null, 2]);
  });

  testWidgets('shows four demo posts', (tester) async {
    await _pumpCommunityTab(tester);
    expect(find.text('community_title'.tr()), findsOneWidget);
    for (var i = 0; i < _appendixA.length; i++) {
      await _showPost(tester, i);
      final (author, body) = _appendixA[i];
      expect(_inPost(i, find.text(author)), findsOneWidget, reason: '글 $i 작성자');
      expect(_inPost(i, find.text(body)), findsOneWidget, reason: '글 $i 본문');
      expect(_inPost(i, find.text('${kDemoPosts[i].likeCount}')),
          findsOneWidget);
      // 번들 사진이 없으면 글만 — 사진 칸을 그리지 않는다.
      expect(DemoMedia.postPhotos, isEmpty);
      expect(_inPost(i, find.byKey(DemoPostCard.photoKey)), findsNothing);
    }
  });

  testWidgets('posts with photo slots show bundled photos', (tester) async {
    final thumb = DemoMedia.clips.first.thumb;
    final router = GoRouter(
      initialLocation: '/t',
      routes: [
        GoRoute(
            path: '/t',
            builder: (_, __) =>
                DemoCommunityTab(photos: [thumb, thumb, thumb])),
      ],
    );
    await pumpDemoApp(tester, router);
    for (var i = 0; i < kDemoPosts.length; i++) {
      await _showPost(tester, i);
      expect(_inPost(i, find.byKey(DemoPostCard.photoKey)),
          kDemoPosts[i].photoSlot == null ? findsNothing : findsOneWidget,
          reason: '글 $i');
    }
  });

  testWidgets('like toggles count locally', (tester) async {
    final network = installNetworkAttemptLog();
    await _pumpCommunityTab(tester);
    final base = kDemoPosts[0].likeCount;
    final like = find.byKey(DemoPostCard.likeKey(0));

    await tester.tap(like);
    await tester.pumpAndSettle();
    expect(find.descendant(of: like, matching: find.text('${base + 1}')),
        findsOneWidget);
    expect(find.descendant(of: like, matching: find.byIcon(Icons.favorite)),
        findsOneWidget);
    // 다른 글은 그대로.
    expect(
        find.descendant(
            of: find.byKey(DemoPostCard.likeKey(1)),
            matching: find.text('${kDemoPosts[1].likeCount}')),
        findsOneWidget);

    await tester.tap(like);
    await tester.pumpAndSettle();
    expect(find.descendant(of: like, matching: find.text('$base')),
        findsOneWidget);
    expect(
        find.descendant(of: like, matching: find.byIcon(Icons.favorite_border)),
        findsOneWidget);
    expect(find.byKey(_modal), findsNothing, reason: '좋아요는 모달 없이 화면에서만');
    expect(network.attempts, isEmpty);
  });

  testWidgets('compose opens signup modal', (tester) async {
    final network = installNetworkAttemptLog();
    final router = await _pumpCommunityTab(tester);
    // 글쓰기·댓글·⋯(신고·차단)·작성자·내 계정 — 모두 계정이 필요하다.
    for (final target in [
      find.byKey(DemoCommunityTab.composeKey),
      find.byKey(DemoPostCard.commentKey(0)),
      find.byKey(DemoPostCard.menuKey(0)),
      find.byKey(DemoPostCard.authorKey(0)),
      find.byKey(DemoCommunityTab.accountKey),
    ]) {
      await tester.tap(target);
      await tester.pumpAndSettle();
      expect(find.byKey(_modal), findsOneWidget, reason: '$target');
      expect(routerTopPath(router), '/demo');
      await tester.tap(find.byKey(_modalCancel));
      await tester.pumpAndSettle();
    }
    expect(network.attempts, isEmpty);
  });

  testWidgets('tap everything in community stays in demo', (tester) async {
    final network = installNetworkAttemptLog();
    final router = buildDemoTestRouter(initialLocation: '/demo');
    await pumpDemoApp(tester, router);

    final report = await tapEverythingInDemo(tester, router);

    expect(network.attempts, isEmpty, reason: '데모는 서버를 부르지 않는다');
    expect(report.visited.where((p) => !p.startsWith('/demo')), isEmpty,
        reason: '${report.visited}');
    expect(routerTopPath(router), '/demo');
  });
}
