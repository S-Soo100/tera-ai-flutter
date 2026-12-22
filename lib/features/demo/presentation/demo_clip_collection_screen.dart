import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/glass_palette.dart';
import '../../../shared/domain/am_pm_time.dart';
import '../../my_cage/presentation/widgets/clip_grid.dart';
import '../../my_cage/presentation/widgets/crecam_detail_top_bar.dart';
import '../domain/demo_media.dart';
import 'demo_camera_tab.dart';
import 'demo_clip_player_screen.dart';

/// 둘러보기 하이라이트·북마크 중 어느 목록인지.
enum DemoCollection { highlights, bookmarks }

/// 둘러보기 하이라이트(`/demo/highlights`)·북마크(`/demo/bookmarks`) 화면 —
/// 카메라 탭 입구 카드가 push한다(계획서
/// docs/superpowers/plans/2026-12-17-demo-clips.md Task 2).
///
/// 실제 `HighlightsScreen`·`BookmarksScreen`은 provider를 읽어 쓸 수 없어 틀만
/// 복제한다. 목록은 [DemoMedia.highlightIndexes]·[DemoMedia.bookmarkIndexes]
/// ([DemoMedia.clips] 순번)이고, 칸을 누르면 그 순번의 데모 플레이어
/// (`/demo/clip/:index`)를 연다.
///
/// - 하이라이트: 머리 없는 3열 [ClipGrid] 하나(선택지 4A — 실제 묶음 머리
///   "어젯밤"은 실제 촬영 날짜와 어긋난다).
/// - 북마크: 실제 북마크 카드 틀(머리 "yyyy. MM. dd · 오후 h:mm" + 8 + 높이
///   180 썸네일 r12). 머리 시각은 원본에 찍힌 촬영 시각이다(선택지 3A).
/// - 달력·선택 버튼은 두지 않는다. 뒤로는 기본 pop.
class DemoClipCollectionScreen extends StatelessWidget {
  const DemoClipCollectionScreen({super.key, required this.kind});

  final DemoCollection kind;

  /// [kind] 화면 경로(`buildDemoRoute()`의 하위 경로).
  static String pathFor(DemoCollection kind) => switch (kind) {
        DemoCollection.highlights => '/demo/highlights',
        DemoCollection.bookmarks => '/demo/bookmarks',
      };

  /// [position]번째 칸(하이라이트)·카드(북마크) — 목록 안 위치이지 클립 순번이
  /// 아니다.
  static Key cellKey(int position) =>
      ValueKey('demo_collection_cell_$position');

  static const backKey = Key('demo_collection_back');

  /// 실제 북마크·하이라이트 화면과 같은 좌우 마진.
  static const double _margin = 12;

  @override
  Widget build(BuildContext context) {
    final glass = context.glass;
    final (titleKey, indexes) = switch (kind) {
      DemoCollection.highlights => (
          'crecam_highlights_title',
          DemoMedia.highlightIndexes
        ),
      DemoCollection.bookmarks => (
          'crecam_bookmarks_title',
          DemoMedia.bookmarkIndexes
        ),
    };
    // 없는 영상(-1)·범위 밖 순번은 데이터 실수다 — 디버그에선 바로 멈추고,
    // 릴리스에선 그 칸만 빼고 그린다(표 무결성은 demo_fixture_test도 지킨다).
    assert(indexes.every((i) => i >= 0 && i < DemoMedia.clips.length),
        '$kind 목록에 DemoMedia.clips에 없는 영상이 있다: $indexes');
    final valid = [
      for (final i in indexes)
        if (i >= 0 && i < DemoMedia.clips.length) i
    ];
    void open(int clipIndex) =>
        context.push(DemoClipPlayerScreen.pathFor(clipIndex));

    return Scaffold(
      backgroundColor: glass.wallpaper,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          CrecamDetailHeaderArea(
            child: CrecamDetailTopBar(
              title: titleKey.tr(),
              leadingKey: backKey,
            ),
          ),
          Expanded(
            child: SafeArea(
              top: false,
              child: switch (kind) {
                DemoCollection.highlights =>
                  _HighlightGrid(indexes: valid, onOpen: open),
                DemoCollection.bookmarks =>
                  _BookmarkList(indexes: valid, onOpen: open),
              },
            ),
          ),
        ],
      ),
    );
  }
}

/// 하이라이트 본문 — 위·아래 24, 좌우 12의 3열 [ClipGrid].
class _HighlightGrid extends StatelessWidget {
  const _HighlightGrid({required this.indexes, required this.onOpen});

  final List<int> indexes;
  final void Function(int clipIndex) onOpen;

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(DemoClipCollectionScreen._margin, 24,
          DemoClipCollectionScreen._margin, 24),
      children: [
        ClipGrid<int>(
          items: [for (var p = 0; p < indexes.length; p++) p],
          cellBuilder: (p) => DemoClipThumbCell(
            key: DemoClipCollectionScreen.cellKey(p),
            thumb: DemoMedia.clips[indexes[p]].thumb,
            onTap: () => onOpen(indexes[p]),
          ),
        ),
      ],
    );
  }
}

/// 북마크 본문 — 실제 `BookmarksScreen` 목록과 같은 패딩(12,24,12,24)·간격 20.
class _BookmarkList extends StatelessWidget {
  const _BookmarkList({required this.indexes, required this.onOpen});

  final List<int> indexes;
  final void Function(int clipIndex) onOpen;

  @override
  Widget build(BuildContext context) {
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(DemoClipCollectionScreen._margin, 24,
          DemoClipCollectionScreen._margin, 24),
      itemCount: indexes.length,
      separatorBuilder: (_, __) => const SizedBox(height: 20),
      itemBuilder: (context, p) => _DemoBookmarkCard(
        key: DemoClipCollectionScreen.cellKey(p),
        clip: DemoMedia.clips[indexes[p]],
        onTap: () => onOpen(indexes[p]),
      ),
    );
  }
}

/// 북마크 카드 한 장 — 실제 `_BookmarkCard` 틀(머리 16 SemiBold textSecondary,
/// 8 갭, 높이 180 r12 썸네일). 카드 전체가 누름 영역.
class _DemoBookmarkCard extends StatelessWidget {
  const _DemoBookmarkCard({
    super.key,
    required this.clip,
    required this.onTap,
  });

  final DemoClip clip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final glass = context.glass;
    final shotAt = DemoMedia.shotTimeOf(clip);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // 촬영 시각 형식이 틀리면 머리 없이 썸네일만(데이터 실수로 화면이
          // 깨지지 않게). 형식은 demo_fixture_test가 지킨다.
          if (shotAt != null) ...[
            Text(
              formatClipStamp(shotAt),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontFamily: 'Pretendard',
                fontSize: 16,
                height: 19.09375 / 16, // 실제 카드와 같다(Figma 945:4351 Date h19).
                fontWeight: FontWeight.w600,
                letterSpacing: 16 * -0.02,
                color: glass.textSecondary,
              ),
            ),
            const SizedBox(height: 8),
          ],
          SizedBox(
            height: 180,
            child: ClipRRect(
              borderRadius: const BorderRadius.all(Radius.circular(12)),
              child: Image.asset(
                clip.thumb,
                fit: BoxFit.cover,
                errorBuilder: (_, __, ___) => const DemoClipThumbFallback(),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
