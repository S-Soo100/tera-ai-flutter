import 'package:flutter/material.dart';

import '../../../../core/theme/app_styles.dart';
import '../../../../core/theme/glass_palette.dart';
import '../../../../shared/domain/time_ago.dart';
import '../../../../shared/widgets/glass_card.dart';

/// 둘러보기 커뮤니티 글 카드 — 실제 `PostCard`(작성자 / 썸네일 / 캡션 /
/// 좋아요·댓글) 모양 복제.
///
/// 실제 카드는 자동 재생 썸네일(`_AutoplayThumb`)이 provider와 Supabase 서명
/// URL을 읽어 데모에서 쓸 수 없다. 데모 글의 썸네일은 번들 정지 사진이고,
/// 사진이 없으면 썸네일 칸 없이 글만 보인다. 영상이 아니라 재생 표시·길이
/// 배지도 없다.
class DemoPostCard extends StatelessWidget {
  const DemoPostCard({
    super.key,
    required this.index,
    required this.author,
    required this.body,
    required this.createdAt,
    required this.now,
    required this.likeCount,
    required this.commentCount,
    required this.liked,
    required this.onToggleLike,
    required this.onSignup,
    this.photo,
  });

  /// 예시 글 순번(키·좋아요 상태).
  final int index;
  final String author;
  final String body;
  final DateTime createdAt;
  final DateTime now;

  /// 내 좋아요를 뺀 수 — 눌렀으면 +1 해서 보인다.
  final int likeCount;
  final int commentCount;
  final bool liked;
  final VoidCallback onToggleLike;

  /// 계정이 필요한 동작(댓글·⋯ 신고/차단·작성자 모아보기).
  final VoidCallback onSignup;

  /// 번들 사진 경로. null이면 글만.
  final String? photo;

  static Key cardKey(int index) => ValueKey('demo_post_$index');
  static Key likeKey(int index) => ValueKey('demo_post_like_$index');
  static Key commentKey(int index) => ValueKey('demo_post_comment_$index');
  static Key menuKey(int index) => ValueKey('demo_post_menu_$index');
  static Key authorKey(int index) => ValueKey('demo_post_author_$index');
  static const photoKey = Key('demo_post_photo');

  @override
  Widget build(BuildContext context) {
    final glass = context.glass;
    final path = photo;
    return GlassCard(
      key: cardKey(index),
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 3, 8, 3),
            child: Row(children: [
              DemoAvatar(
                tooltip: author,
                displayName: author,
                onPressed: onSignup,
              ),
              const SizedBox(width: 1),
              Expanded(
                child: GestureDetector(
                  key: authorKey(index),
                  onTap: onSignup,
                  behavior: HitTestBehavior.opaque,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(author,
                          style: glass.tileTitle.copyWith(fontSize: 12.5)),
                      Text(timeAgo(createdAt, now: now),
                          style: glass.tileStatus.copyWith(fontSize: 10.5)),
                    ],
                  ),
                ),
              ),
              // 실제 카드의 ⋯(신고·차단) — 계정이 필요해 가입 유도.
              IconButton(
                key: menuKey(index),
                icon: Icon(Icons.more_horiz, color: glass.textTertiary),
                onPressed: onSignup,
              ),
            ]),
          ),
          if (path != null)
            AspectRatio(
              aspectRatio: 16 / 10,
              child: Image.asset(
                path,
                key: photoKey,
                fit: BoxFit.cover,
                errorBuilder: (_, __, ___) => ColoredBox(
                  color: glass.overlayFaint,
                  child: Icon(Icons.image_not_supported_outlined,
                      color: glass.textTertiary, size: 32),
                ),
              ),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
            child: Text(body,
                style: glass.tileStatus
                    .copyWith(fontSize: 12, color: glass.textPrimary)),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 6, 12, 11),
            child: Row(children: [
              _ActionChip(
                key: likeKey(index),
                icon: liked ? Icons.favorite : Icons.favorite_border,
                color: liked ? glass.signalAlert : glass.textSecondary,
                label: '${likeCount + (liked ? 1 : 0)}',
                onTap: onToggleLike,
              ),
              const SizedBox(width: 16),
              _ActionChip(
                key: commentKey(index),
                icon: Icons.chat_bubble_outline,
                color: glass.textSecondary,
                label: '$commentCount',
                onTap: onSignup,
              ),
            ]),
          ),
        ],
      ),
    );
  }
}

/// 실제 `AccountAvatar` 모양 복제(그림 28, 눌리는 면적 48, 사진이 없으면
/// 이름 첫 글자, 이름도 없으면 사람 아이콘). 실제 위젯은 네트워크 사진
/// 패키지(cached_network_image)에 닿아 데모에서 쓰지 않는다.
class DemoAvatar extends StatelessWidget {
  const DemoAvatar({
    super.key,
    required this.tooltip,
    required this.onPressed,
    this.displayName,
  });

  final String tooltip;
  final VoidCallback onPressed;
  final String? displayName;

  static const double _size = 28;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final name = displayName?.trim() ?? '';
    final initial = name.isEmpty ? null : name.characters.first.toUpperCase();
    return Tooltip(
      message: tooltip,
      child: InkResponse(
        onTap: onPressed,
        radius: 24,
        child: Padding(
          padding: const EdgeInsets.all(AppStyles.spacing8),
          child: SizedBox(
            width: _size,
            height: _size,
            child: ClipOval(
              child: ColoredBox(
                color: scheme.surfaceContainerHighest,
                child: initial == null
                    ? Icon(Icons.person,
                        size: 18, color: scheme.onSurfaceVariant)
                    : Center(
                        child: Text(
                          initial,
                          style: TextStyle(
                            fontFamily: 'Pretendard',
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            height: 1,
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 실제 `_ActionChip`(아이콘 17 + 간격 5 + 숫자 11.5 SemiBold) 복제.
class _ActionChip extends StatelessWidget {
  const _ActionChip({
    super.key,
    required this.icon,
    required this.color,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final Color color;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final glass = context.glass;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 2),
        child: Row(children: [
          Icon(icon, size: 17, color: color),
          const SizedBox(width: 5),
          Text(label,
              style: glass.tileStatus.copyWith(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  fontFeatures: const [FontFeature.tabularFigures()])),
        ]),
      ),
    );
  }
}
