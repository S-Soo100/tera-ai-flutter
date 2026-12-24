import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/glass_palette.dart';
import '../../../shared/widgets/figma_icon.dart';
import '../../../shared/widgets/glass_dock.dart';
import '../../../shared/widgets/glass_tab_shell.dart';
import '../../my_cage/presentation/widgets/clip_grid.dart';
import '../domain/demo_media.dart';
import 'demo_clip_collection_screen.dart';
import 'demo_clip_player_screen.dart';
import 'demo_shell.dart';
import 'widgets/demo_live_loop.dart';

/// 둘러보기 카메라 탭 — 실제 카메라 탭(`CrecamScreen`, Figma 668:427)과 같은
/// 세로 단일 스크롤 순서: 헤더 → 라이브(반복 영상) → 입구 카드 2개(하이라이트·
/// 북마크, 누르면 데모 [DemoClipCollectionScreen]) → 3열 클립 그리드([ClipGrid]).
///
/// 실제 화면은 provider·Repository를 읽어 쓸 수 없어 틀만 복제한다(계획서
/// Task 6). 촬영 시각은 북마크 머리에만 쓰고, 카메라 탭 그리드는 시간
/// 머리줄(오후 N시·날짜) 없이 최신순이다. 기간 설정·영상 선택 버튼은 두지
/// 않는다.
class DemoCameraTab extends StatelessWidget {
  /// 그리는 클립은 늘 [DemoMedia.clips]다 — 칸이 여는 `/demo/clip/:index`도
  /// 같은 목록을 읽으므로 다른 목록을 받지 않는다. 비면 실제 앱의 빈 목록
  /// 문구([DemoEmptyClips]).
  const DemoCameraTab({super.key});

  static const highlightCardKey = Key('demo_camera_entry_highlights');
  static const bookmarkCardKey = Key('demo_camera_entry_bookmarks');
  static const emptyKey = Key('demo_camera_empty');

  /// [index]번째 클립 칸.
  static Key clipKey(int index) => ValueKey('demo_camera_clip_$index');

  /// 실제 카메라 탭과 같은 마진·간격(Figma 668:427 실측).
  static const double _margin = 12;
  static const double _gap = 12;
  static const double _sectionGap = 16;

  @override
  Widget build(BuildContext context) {
    return GlassTabShell(
      child: Column(
        children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(_margin, 0, _margin, _gap),
            child: DemoTabHeader(),
          ),
          Expanded(
            child: SingleChildScrollView(
              padding: EdgeInsets.only(
                bottom: glassDockListPadding(context).bottom,
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: _margin),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const ClipRRect(
                      borderRadius: BorderRadius.all(Radius.circular(12)),
                      child: DemoLiveLoop(),
                    ),
                    const SizedBox(height: _sectionGap),
                    const _DemoEntryCards(),
                    const SizedBox(height: _sectionGap),
                    if (DemoMedia.clips.isEmpty)
                      const DemoEmptyClips()
                    else
                      ClipGrid<int>(
                        items: [
                          for (var i = 0; i < DemoMedia.clips.length; i++) i
                        ],
                        cellBuilder: (i) => DemoClipThumbCell(
                          key: clipKey(i),
                          thumb: DemoMedia.clips[i].thumb,
                          onTap: () =>
                              context.push(DemoClipPlayerScreen.pathFor(i)),
                        ),
                      ),
                    const SizedBox(height: _gap),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 실제 입구 카드 두 장(하이라이트·북마크). 누르면 데모 하이라이트·북마크
/// 화면([DemoClipCollectionScreen])을 연다.
///
/// 부제(계획서 2026-12-17-demo-clips 선택지 5A): 하이라이트는 '새 하이라이트'
/// (실제는 안 본 묶음이 있을 때만 뜨지만 데모는 늘 뜬다), 북마크는 '업데이트
/// 정보 없음' — 실제 부제는 북마크한 시각 기준인데 데모엔 그 시각이 없어
/// 지어내지 않는다.
class _DemoEntryCards extends StatelessWidget {
  const _DemoEntryCards();

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: _DemoEntryCard(
            key: DemoCameraTab.highlightCardKey,
            iconAsset: FigmaIcons.cardsStar,
            title: 'crecam_home_highlights'.tr(),
            subtitle: 'crecam_highlights_new'.tr(),
            onTap: () => context.push(
                DemoClipCollectionScreen.pathFor(DemoCollection.highlights)),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: _DemoEntryCard(
            key: DemoCameraTab.bookmarkCardKey,
            iconAsset: FigmaIcons.bookmarkCheck,
            title: 'crecam_home_bookmarks'.tr(),
            subtitle: 'crecam_update_unknown'.tr(),
            onTap: () => context.push(
                DemoClipCollectionScreen.pathFor(DemoCollection.bookmarks)),
          ),
        ),
      ],
    );
  }
}

/// 실제 `_EntryCard`(Figma 945:4171/4179: 최소 높이 72, 40px 진회색 원 아이콘,
/// 아이콘→글 간격 8, 제목 16 SemiBold, 부제 14 Medium) 모양 복제.
class _DemoEntryCard extends StatelessWidget {
  const _DemoEntryCard({
    super.key,
    required this.iconAsset,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final String iconAsset;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final glass = context.glass;
    return Material(
      color: glass.surfaceTint,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 72),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: glass.textSecondary,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Center(
                    child: FigmaIcon.tinted(iconAsset,
                        size: 24, color: glass.deviceGlyph),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: 'Pretendard',
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                          letterSpacing: 16 * -0.02,
                          height: 1.193359375,
                          color: glass.textSecondary,
                        ),
                      ),
                      const SizedBox(height: 4),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Text(
                          subtitle,
                          maxLines: 1,
                          style: TextStyle(
                            fontFamily: 'Pretendard',
                            fontSize: 14,
                            fontWeight: FontWeight.w500,
                            letterSpacing: 14 * -0.02,
                            height: 1.193359375,
                            color: glass.textTertiary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 클립 칸 — 번들 썸네일. 읽지 못하면 실제 `ClipThumbFallback`과 같은 면 +
/// 가운데 아이콘. 카메라 탭과 데모 하이라이트 그리드가 같이 쓴다.
class DemoClipThumbCell extends StatelessWidget {
  const DemoClipThumbCell(
      {super.key, required this.thumb, required this.onTap});

  final String thumb;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Image.asset(
        thumb,
        fit: BoxFit.cover,
        errorBuilder: (_, __, ___) => const DemoClipThumbFallback(),
      ),
    );
  }
}

/// 썸네일 없음·실패 폴백 — 실제 `ClipThumbFallback`(카메라 탭 칸:
/// `overlayFaint` 면 + 가운데 videocam 20) 모양.
class DemoClipThumbFallback extends StatelessWidget {
  const DemoClipThumbFallback({super.key});

  @override
  Widget build(BuildContext context) {
    final glass = context.glass;
    return ColoredBox(
      color: glass.overlayFaint,
      child: Center(
        child:
            Icon(Icons.videocam_rounded, size: 20, color: glass.textTertiary),
      ),
    );
  }
}

/// 실제 카메라 탭의 빈 목록(카메라는 있고 영상이 없을 때) — 위아래 32 여백의
/// 가운데 단문.
class DemoEmptyClips extends StatelessWidget {
  const DemoEmptyClips({super.key});

  @override
  Widget build(BuildContext context) {
    return Padding(
      key: DemoCameraTab.emptyKey,
      padding: const EdgeInsets.symmetric(vertical: 32),
      child: Center(
        child: Text(
          'crecam_home_empty_all'.tr(),
          textAlign: TextAlign.center,
          style: TextStyle(color: context.glass.textTertiary),
        ),
      ),
    );
  }
}
