import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_styles.dart';
import '../../../core/theme/glass_palette.dart';
import '../../../shared/widgets/glass_dock.dart';
import '../../../shared/widgets/glass_tab_header.dart';
import '../../../shared/widgets/glass_tab_shell.dart';
import '../domain/demo_media.dart';
import '../domain/demo_posts.dart';
import 'demo_home_tab.dart' show demoClockProvider;
import 'demo_notice.dart';
import 'demo_state.dart';
import 'widgets/demo_post_card.dart';

/// 둘러보기 커뮤니티 탭 — 실제 커뮤니티(`CommunityScreen`)와 같은 틀: 제목
/// 헤더(오른쪽 내 계정) → 글 목록 → 오른쪽 아래 글쓰기(+).
///
/// - 글은 번들 예시 4개([kDemoPosts], 계획서 부록 A)다. 서버 글·공지·새로고침은
///   없다(비로그인은 실제 글을 읽을 수 없다).
/// - 좋아요는 화면 속 상태([demoStateProvider])만 바꾼다.
/// - 글쓰기·댓글·⋯(신고·차단)·작성자 모아보기·내 계정은 계정이 필요해 가입
///   유도 모달을 연다. 문구는 공통 가입 유도 문구다(2026-12-17 사용자 결정).
class DemoCommunityTab extends ConsumerWidget {
  const DemoCommunityTab({super.key, this.photos = DemoMedia.postPhotos});

  /// 글 사진(번들 경로). 글의 [DemoPost.photoSlot] 자리가 없으면 그 글은 글만.
  final List<String> photos;

  static const composeKey = Key('demo_community_compose');
  static const accountKey = Key('demo_community_account');

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final glass = context.glass;
    final now = ref.watch(demoClockProvider)();
    final liked = ref.watch(demoStateProvider.select((s) => s.likedPosts));

    return GlassTabShell(
      child: Stack(children: [
        Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          GlassTabHeader(
            title: 'community_title'.tr(),
            actions: [
              DemoAvatar(
                key: accountKey,
                tooltip: 'home_account'.tr(),
                onPressed: () => showDemoSignupModal(context),
              ),
            ],
          ),
          Expanded(
            child: ListView(
              padding: glassDockListPadding(context),
              children: [
                for (var i = 0; i < kDemoPosts.length; i++)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(AppStyles.spacing16,
                        AppStyles.spacing12, AppStyles.spacing16, 0),
                    child: DemoPostCard(
                      index: i,
                      author: kDemoPosts[i].authorKey.tr(),
                      body: kDemoPosts[i].bodyKey.tr(),
                      createdAt: now.subtract(kDemoPosts[i].age),
                      now: now,
                      likeCount: kDemoPosts[i].likeCount,
                      commentCount: kDemoPosts[i].commentCount,
                      liked: liked.contains(i),
                      photo: kDemoPosts[i].photoFrom(photos),
                      onToggleLike: () =>
                          ref.read(demoStateProvider.notifier).toggleLike(i),
                      onSignup: () => showDemoSignupModal(context),
                    ),
                  ),
              ],
            ),
          ),
        ]),
        Positioned(
          right: 16,
          bottom: glassDockListPadding(context).bottom + 8,
          child: FloatingActionButton(
            key: composeKey,
            // 셸의 다른 탭에도 FAB가 생기면 Hero 태그가 겹친다 — 데모는 하나뿐이지만 막아 둔다.
            heroTag: null,
            backgroundColor: glass.activeTile,
            foregroundColor: glass.textOnActive,
            onPressed: () => showDemoSignupModal(context),
            child: const Icon(Icons.add),
          ),
        ),
      ]),
    );
  }
}
