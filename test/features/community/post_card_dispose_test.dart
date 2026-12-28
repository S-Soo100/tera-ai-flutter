import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:visibility_detector/visibility_detector.dart';
import 'package:vivanaut/core/theme/app_theme.dart';
import 'package:vivanaut/features/community/domain/community_post.dart';
import 'package:vivanaut/features/community/presentation/community_providers.dart';
import 'package:vivanaut/features/community/presentation/widgets/post_card.dart';

CommunityPost _post(String id) => CommunityPost(
    id: id, authorId: 'a', videoPath: 'v/$id.mp4', createdAt: DateTime(2026));

Widget _app(ProviderContainer container, List<String> ids) =>
    UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
            theme: AppTheme.light,
            home: Scaffold(
                body: ListView(children: [
              for (final id in ids)
                PostCard(
                    key: ValueKey(id),
                    post: _post(id),
                    onPlay: () {},
                    onToggleLike: () {},
                    onOpenComments: () {},
                    isMine: false)
            ]))));

void main() {
  // 재생 상태는 테스트가 직접 정한다 — 화면 비율 감지가 끼어들지 않게 늦춘다.
  setUp(() => VisibilityDetectorController.instance.updateInterval =
      const Duration(hours: 1));

  testWidgets('카드가 사라질 때 오류 없이 자기 재생 상태를 비운다', (tester) async {
    final c = ProviderContainer();
    addTearDown(c.dispose);
    await tester.pumpWidget(_app(c, ['p1']));
    c.read(activeAutoplayPostIdProvider.notifier).state = 'p1';
    await tester.pumpWidget(_app(c, []));
    expect(tester.takeException(), isNull);
    await tester.pump();
    expect(c.read(activeAutoplayPostIdProvider), isNull);
    VisibilityDetectorController.instance.notifyNow();
  });

  testWidgets('다른 카드가 재생 중이면 그대로 둔다', (tester) async {
    final c = ProviderContainer();
    addTearDown(c.dispose);
    await tester.pumpWidget(_app(c, ['p1']));
    c.read(activeAutoplayPostIdProvider.notifier).state = 'other';
    await tester.pumpWidget(_app(c, []));
    expect(tester.takeException(), isNull);
    await tester.pump();
    expect(c.read(activeAutoplayPostIdProvider), 'other');
    VisibilityDetectorController.instance.notifyNow();
  });
}
