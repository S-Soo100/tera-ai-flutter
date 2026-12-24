import 'package:flutter/material.dart';

import '../../../../core/theme/glass_palette.dart';
import '../../../../shared/widgets/figma_icon.dart';
import 'control_loading_overlay.dart';

/// 제어 타일 한 칸 — 좌 40×40 radius 20 아이콘 원 + 이름 16 SemiBold +
/// 상태 14 Medium(켜짐 textSecondary / 꺼짐 textTertiary), 패딩 16.
///
/// 순수 시각 위젯이다 — provider·명령 모듈(`cage_control_actions`)을 import
/// 하지 않는다. 실제 홈 `CageControlGrid`와 둘러보기(데모)가 함께 쓴다
/// (2026-12-17). 누름 동작은 호출부가 [onTap]으로 정한다.
class CageDeviceTile extends StatelessWidget {
  const CageDeviceTile({
    super.key,
    required this.name,
    required this.status,
    required this.glyph,
    required this.active,
    this.loading = false,
    this.dimmed = false,
    required this.tileColor,
    required this.iconCircleColor,
    this.gaugeFraction,
    this.gaugeColor,
    this.onTap,
  });

  /// 확인 대기 shimmer 키 — `CageControlGrid.loadingKey`가 이 값을 가리킨다.
  static const loadingKey = Key('cage_control_loading');

  final String name;
  final String status;

  /// 원 안 글리프 — Figma 원본 SVG([FigmaIcon.tinted]) 또는 Material 근사.
  /// 색은 호출부가 `deviceGlyph`로 칠해 넘긴다.
  final Widget glyph;
  final bool active;

  /// 기기 확인 대기 중 — 타일 위에 shimmer를 흘린다.
  final bool loading;

  /// 다른 제어 확인 대기로 잠김 — 흐리게 그린다.
  final bool dimmed;
  final Color tileColor;
  final Color iconCircleColor;

  /// LED 밝기 게이지(0~1). null이면 게이지 없음.
  final double? gaugeFraction;
  final Color? gaugeColor;

  /// null이면 비활성(오프라인 등) — 탭 무반응.
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final glass = context.glass;
    final tile = ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: Stack(
        fit: StackFit.expand,
        children: [
          ColoredBox(color: tileColor),
          if (gaugeFraction != null && gaugeColor != null)
            FractionallySizedBox(
              alignment: Alignment.centerLeft,
              widthFactor: gaugeFraction!.clamp(0.0, 1.0),
              child: ColoredBox(color: gaugeColor!),
            ),
          Material(
            color: Colors.transparent,
            child: InkWell(
              onTap: onTap,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Row(
                  children: [
                    Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        color: glyph is FigmaIcon &&
                                (glyph as FigmaIcon).color == null
                            ? Colors.transparent
                            : iconCircleColor,
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Center(child: glyph),
                    ),
                    // Figma 668:872 실측 8 (아이콘끝 247 → 텍스트 255).
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            name,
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
                          // Figma 668:876 실측 4 (이름끝 2732 → 상태 2736).
                          const SizedBox(height: 4),
                          // 좁은 폰(약 384dp)에선 "켜짐 · 9m 46s 뒤 꺼짐"이
                          // 칸보다 길다 — "…"로 자르면 남은 시간이 사라지니
                          // 넘칠 때만 줄여 한 줄에 담는다(글자 크기는 Figma
                          // 그대로, 2026-11-05 QA).
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.centerLeft,
                            child: Text(
                              status,
                              maxLines: 1,
                              style: TextStyle(
                                fontFamily: 'Pretendard',
                                fontSize: 14,
                                fontWeight: FontWeight.w500,
                                letterSpacing: 14 * -0.02,
                                height: 1.193359375,
                                color: active
                                    ? glass.textSecondary
                                    : glass.textTertiary,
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
          if (loading)
            ControlLoadingOverlay(
                key: loadingKey, borderRadius: BorderRadius.circular(12)),
        ],
      ),
    );
    return dimmed ? Opacity(opacity: 0.5, child: tile) : tile;
  }
}
