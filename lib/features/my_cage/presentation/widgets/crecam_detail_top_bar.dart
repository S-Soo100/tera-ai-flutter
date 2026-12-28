import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/theme/glass_palette.dart';
import '../../../../shared/widgets/figma_icon.dart';
import '../../../../core/theme/viva_line.dart';

/// 북마크·하이라이트 상세·플레이어 공용 상단바 (Figma 668:717/600/743) —
/// 높이 44, 마진 12, 좌 back 44×44, 중앙 [title](16 **Bold** textPrimary —
/// Figma 668:670) 또는 [titleWidget], 우 calendar 44×44([onCalendarTap]이
/// null이면 없음).
///
/// 플레이어의 자체 _topBar 복제는 2026-09-04 정리로 여기로 수렴 — back
/// 아이콘 크기(24 vs 20)가 화면마다 표류하고 있었다.
///
/// 상단부 배경은 [CrecamDetailHeaderArea]가 감싼다 — Figma Rectangle 113:
/// status bar까지 `surfaceHeader`(#FAFBFD)로 덮고 하단에 outline 헤어라인
/// (2026-09-07 Figma 정밀 대조에서 누락 발견, 색은 2026-10-20 #FAFAFA로 정정).
class CrecamDetailTopBar extends StatelessWidget {
  const CrecamDetailTopBar({
    super.key,
    this.title,
    this.titleWidget,
    this.onCalendarTap,
    this.closeButton = false,
    this.leadingKey,
    this.trailing,
    this.onBack,
    this.showBack = true,
  }) : assert(title == null || titleWidget == null, 'title과 titleWidget은 하나만');

  final String? title;
  final bool closeButton;
  final Key? leadingKey;
  final Widget? trailing;

  /// 뒤로 버튼 동작을 바꾼다(영상 선택 모드의 이탈 확인). null이면 pop.
  final VoidCallback? onBack;

  /// false면 왼쪽 뒤로 버튼을 그리지 않는다(카메라 탭 선택 모드).
  final bool showBack;

  /// 중앙에 텍스트 한 줄 대신 얹을 위젯(플레이어의 날짜+시각 2줄 등).
  final Widget? titleWidget;

  /// null이면 우측 calendar 버튼을 그리지 않는다.
  final VoidCallback? onCalendarTap;

  /// 테스트용 — calendar 버튼 식별.
  static const calendarButtonKey = Key('crecam_detail_calendar');

  @override
  Widget build(BuildContext context) {
    final glass = context.glass;
    return SizedBox(
      height: 44,
      // Figma 668:717 — back·calendar 버튼은 화면 끝이 아니라 마진 12 안에 선다.
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: Stack(
          children: [
            if (showBack)
              Align(
                alignment: Alignment.centerLeft,
                child: SizedBox(
                  width: 44,
                  height: 44,
                  child: IconButton(
                    key: leadingKey,
                    padding: EdgeInsets.zero,
                    icon: FigmaIcon.tinted(
                        closeButton
                            ? FigmaIcons.close
                            : FigmaIcons.arrowPrevious,
                        size: 24,
                        color: glass.textPrimary),
                    tooltip: closeButton
                        ? MaterialLocalizations.of(context).closeButtonTooltip
                        : MaterialLocalizations.of(context).backButtonTooltip,
                    onPressed: onBack ?? () => context.pop(),
                  ),
                ),
              ),
            Center(
              child: titleWidget ??
                  Text(
                    title ?? '',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: 'Pretendard',
                      fontSize: 16,
                      // Figma 668:670 — Bold + #1E1E1E(textPrimary).
                      fontWeight: FontWeight.w700,
                      letterSpacing: 16 * -0.02,
                      height: 1.193359375,
                      color: glass.textPrimary,
                    ),
                  ),
            ),
            // Figma 1497:11044 — 달력 왼쪽, 선택 버튼 오른쪽 한 줄.
            if (trailing != null || onCalendarTap != null)
              Align(
                alignment: Alignment.centerRight,
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  if (onCalendarTap != null)
                    SizedBox(
                      width: 44,
                      height: 44,
                      child: IconButton(
                        key: calendarButtonKey,
                        padding: EdgeInsets.zero,
                        // Figma 945:4296 calendar_month 20, #3C3C3C(Labels/Secondary).
                        icon: FigmaIcon.tinted(FigmaIcons.calendarMonth,
                            size: 20, color: glass.textSecondary),
                        tooltip: 'crecam_home_period'.tr(),
                        onPressed: onCalendarTap,
                      ),
                    ),
                  // Figma 1493:9218 — 달력 x289(44) → 4 → 선택 x337.
                  if (onCalendarTap != null && trailing != null)
                    const SizedBox(width: 4),
                  if (trailing != null) trailing!,
                ]),
              ),
          ],
        ),
      ),
    );
  }
}

/// 상세 상단부 래퍼 — Figma Rectangle 113(668:656/718/744): status bar까지
/// [GlassPalette.appBar](#FAFAFA) 배경 + 하단 outline 헤어라인. [child]는 보통
/// [CrecamDetailTopBar]. 화면 쪽은 이걸 SafeArea **밖**에 두고 본문만
/// SafeArea(top: false)로 감싼다 — 안 그러면 status bar 영역이 흰 바닥으로
/// 남아 Figma의 106pt 헤더 면이 44pt로 쪼그라든다.
class CrecamDetailHeaderArea extends StatelessWidget {
  const CrecamDetailHeaderArea({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final glass = context.glass;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: Theme.of(context).brightness == Brightness.dark
          ? SystemUiOverlayStyle.light
          : SystemUiOverlayStyle.dark,
      child: Container(
        decoration: BoxDecoration(color: glass.appBar),

        // Figma 668:717 — 헤더 106(62+44) 안에 하단선을 그린다(높이 미추가,

        // 2026-09-16 P14: 북마크 날짜 y130·플레이어 영상 y190 정합).

        foregroundDecoration: BoxDecoration(
          // 0.5pt — Figma 945:4287·1084:7291·1689:5774 3배 PNG 실측(1.5px).
          border: Border(
              bottom: BorderSide(color: glass.outline, width: kVivaHairline)),
        ),
        child: SafeArea(bottom: false, child: child),
      ),
    );
  }
}

/// 날짜 필터 활성 중일 때 상단바 아래 한 줄 칩 — "2026. 8. 31 ✕".
/// 탭하면 필터 해제([onClear]).
class CrecamDateFilterChip extends StatelessWidget {
  const CrecamDateFilterChip({
    super.key,
    required this.day,
    required this.onClear,
  });

  final DateTime day;
  final VoidCallback onClear;

  /// 테스트용 — 필터 칩 식별.
  static const chipKey = Key('crecam_detail_filter_chip');

  @override
  Widget build(BuildContext context) {
    final glass = context.glass;
    return Align(
      alignment: Alignment.centerLeft,
      child: Material(
        color: glass.surfaceTint,
        borderRadius: BorderRadius.circular(8),
        child: InkWell(
          key: chipKey,
          borderRadius: BorderRadius.circular(8),
          onTap: onClear,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  DateFormat('yyyy. M. d').format(day),
                  style: TextStyle(
                    fontFamily: 'Pretendard',
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 14 * -0.02,
                    color: glass.textSecondary,
                  ),
                ),
                const SizedBox(width: 6),
                Icon(Icons.close, size: 16, color: glass.textSecondary),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 상세 화면 공용 날짜 선택 — 선택 시 자정 정규화 값을 돌려준다(취소 = null).
Future<DateTime?> showCrecamDayPicker(
    BuildContext context, DateTime? current) async {
  final now = DateTime.now();
  final initial = current == null || current.isAfter(now) ? now : current;
  final picked = await showDatePicker(
    context: context,
    initialDate: initial,
    firstDate: DateTime(2024, 1, 1),
    lastDate: now,
  );
  if (picked == null) return null;
  return DateTime(picked.year, picked.month, picked.day);
}
