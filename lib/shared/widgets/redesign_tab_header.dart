import 'dart:math' as math;

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../../core/theme/glass_palette.dart';
import 'figma_icon.dart';
import 'viva_shadow.dart';

typedef TabHeaderChoice = ({String id, String label});

/// Figma 765:4232: fixed 44px header, 44px actions with a 12px gap.
class RedesignTabHeader extends StatelessWidget {
  const RedesignTabHeader(
      {super.key,
      required this.choices,
      required this.selectedId,
      required this.emptyLabel,
      required this.onSelected,
      this.pillKey,
      this.arrowKey,
      this.managementKey,
      this.accountKey,
      this.backKey,
      this.onManageTap,
      this.onAccountTap,
      this.onBack,
      this.title});
  final List<TabHeaderChoice> choices;
  final String? selectedId;
  final String emptyLabel;
  final ValueChanged<String> onSelected;
  final Key? pillKey, arrowKey, managementKey, accountKey, backKey;

  /// 주면 관리 메뉴(실제 라우트 4개) 대신 같은 모양 버튼이 이 콜백만 부른다.
  /// 둘러보기(데모)가 실제 화면으로 새지 않게 쓴다(2026-12-17). null이면
  /// 지금 그대로 팝업 메뉴.
  final VoidCallback? onManageTap;

  /// 주면 `/profile` push 대신 이 콜백을 부른다. null이면 지금 그대로.
  final VoidCallback? onAccountTap;

  /// 주면 왼쪽에 뒤로가기가 있고 이름 알약은 화면 가운데다(Figma 2526:19221).
  final VoidCallback? onBack;

  /// 주면 이름 알약 대신 화면 제목이 있다(카드 홈, Figma 2303:19441).
  final String? title;

  /// 관리 메뉴(경로, 문구 키) — 네트워크 관리는 2026-11-19 Figma 1913:7111.
  static const _menuItems = [
    ('/devices/add', 'redesign_device_add'),
    ('/devices/manage', 'redesign_device_manage'),
    ('/my-pets/manage', 'redesign_pet_manage'),
    ('/devices/network', 'network_manage_title'),
  ];

  @override
  Widget build(BuildContext context) {
    final glass = context.glass;
    final selected = choices.any((c) => c.id == selectedId)
        ? selectedId
        : choices.firstOrNull?.id;
    final style = TextStyle(
        fontFamily: 'Pretendard',
        fontSize: 16,
        height: 1.193359375,
        fontWeight: FontWeight.w600,
        letterSpacing: -0.32,
        color: glass.textSecondary);
    return SizedBox(
        height: 44,
        child: Row(children: [
          if (onBack != null)
            SizedBox(
                key: backKey,
                width: 44,
                height: 44,
                child: IconButton(
                    padding: EdgeInsets.zero,
                    tooltip: 'management_back'.tr(),
                    onPressed: onBack,
                    icon: FigmaIcon.tinted(FigmaIcons.arrowPrevious,
                        color: glass.textSecondary, size: 24))),
          Expanded(
              child: _PillSlot(
                  centered: onBack != null,
                  child: title != null
                      ? _Title(title!)
                      : choices.isEmpty
                      ? const SizedBox.shrink()
                      : PopupMenuButton<String>(
                          tooltip:
                              choices.firstWhere((c) => c.id == selected).label,
                          offset: const Offset(0, 44),
                          // Figma 1107:10552 Drop shadow X0 Y0 blur20 spread0
                          // #919497 30% — Material elevation(아래로 치우친
                          // 그림자) 대신 테두리가 직접 그린다.
                          elevation: 0,
                          constraints:
                              const BoxConstraints.tightFor(width: 200),
                          menuPadding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 4),
                          color: glass.surfaceHeader,
                          surfaceTintColor: glass.surfaceHeader,
                          shape: VivaShadowRoundedBorder(
                              shadow: vivaFloatingShadow(glass),
                              borderRadius: BorderRadius.circular(12)),
                          onSelected: onSelected,
                          itemBuilder: (_) => [
                            for (var i = 0; i < choices.length; i++)
                              PopupMenuItem<String>(
                                  value: choices[i].id,
                                  height: 44,
                                  padding: EdgeInsets.zero,
                                  child: Container(
                                      constraints:
                                          const BoxConstraints(minHeight: 44),
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 12),
                                      decoration: BoxDecoration(
                                          border: i < choices.length - 1
                                              ? Border(
                                                  bottom: BorderSide(
                                                      color: glass.border))
                                              : null),
                                      child: Row(children: [
                                        Expanded(
                                            child: Text(choices[i].label,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: style.copyWith(
                                                    fontSize: 18,
                                                    color: choices[i].id ==
                                                            selected
                                                        ? glass.textPrimary
                                                        : glass.textSecondary,
                                                    letterSpacing: -.36,
                                                    height: 28 / 18,
                                                    fontWeight: choices[i].id ==
                                                            selected
                                                        ? FontWeight.w700
                                                        : FontWeight.w500))),
                                        if (choices[i].id == selected) ...[
                                          const SizedBox(width: 8),
                                          ConstrainedBox(
                                              constraints: const BoxConstraints(
                                                  maxWidth: 80),
                                              child: Text(
                                                  'redesign_selected'.tr(),
                                                  maxLines: 1,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style: style.copyWith(
                                                      fontSize: 18,
                                                      letterSpacing: -.36,
                                                      height: 28 / 18,
                                                      fontWeight:
                                                          FontWeight.w500,
                                                      color:
                                                          glass.navSelected))),
                                        ],
                                      ]))),
                          ],
                          child: Container(
                              key: pillKey,
                              height: 44,
                              padding:
                                  const EdgeInsets.symmetric(horizontal: 12),
                              decoration: BoxDecoration(
                                  color: glass.surfaceTint,
                                  borderRadius: BorderRadius.circular(12)),
                              child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Flexible(
                                        child: Text(
                                            choices
                                                .firstWhere(
                                                    (c) => c.id == selected)
                                                .label,
                                            style: style,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis)),
                                    const SizedBox(width: 4),
                                    FigmaIcon.tinted(FigmaIcons.dropdown,
                                        key: arrowKey,
                                        color: glass.textSecondary,
                                        size: 24),
                                  ])),
                        ))),
          if (onBack == null) const SizedBox(width: 12),
          SizedBox(
              key: managementKey,
              width: 44,
              height: 44,
              // PopupMenuButton의 icon 버튼과 같은 모양(44 원본 SVG, 패딩 0)
              // 으로 콜백만 부른다.
              child: onManageTap != null
                  ? IconButton(
                      padding: EdgeInsets.zero,
                      iconSize: 44,
                      tooltip: 'redesign_manage'.tr(),
                      onPressed: onManageTap,
                      icon: FigmaIcon.tinted(FigmaIcons.management,
                          color: glass.textSecondary, size: 44))
                  : PopupMenuButton<String>(
                  tooltip: 'redesign_manage'.tr(),
                  iconSize: 44,
                  offset: const Offset(0, 44),
                  padding: EdgeInsets.zero,
                  // 1056:3009 SelectList — 세트 드롭다운과 같은 그림자로 본다.
                  // 면·줄은 Figma 1063:7422 SelectList(흰 r12, 안쪽 8·4, 줄 44,
                  // 500/18/28 #3C3C3C, 줄 사이 선) — 전엔 기본 Material 메뉴였다
                  // (2026-10-20 시뮬레이터 대조).
                  elevation: 0,
                  color: glass.surfaceHeader,
                  surfaceTintColor: glass.surfaceHeader,
                  shape: VivaShadowRoundedBorder(
                      shadow: vivaFloatingShadow(glass),
                      borderRadius: BorderRadius.circular(12)),
                  menuPadding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  constraints: const BoxConstraints(minWidth: 149),
                  onSelected: (route) => context.push(route),
                  itemBuilder: (_) => [
                        for (final (i, (route, key)) in _menuItems.indexed)
                          PopupMenuItem(
                              value: route,
                              height: 44,
                              padding: EdgeInsets.zero,
                              child: Container(
                                  constraints:
                                      const BoxConstraints(minHeight: 44),
                                  alignment: Alignment.centerLeft,
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 12),
                                  // 줄 사이 선 — 마지막 줄만 없다.
                                  decoration: i == _menuItems.length - 1
                                      ? null
                                      : BoxDecoration(
                                          border: Border(
                                              bottom: BorderSide(
                                                  color: glass.border))),
                                  child: Text(key.tr(),
                                      maxLines: 1,
                                      softWrap: false,
                                      style: style.copyWith(
                                          fontSize: 18,
                                          letterSpacing: -.36,
                                          height: 28 / 18,
                                          fontWeight: FontWeight.w500,
                                          color: glass.textSecondary)))),
                      ],
                  icon: FigmaIcon.tinted(FigmaIcons.management,
                      color: glass.textSecondary, size: 44))),
          SizedBox(width: onBack == null ? 12 : _CenteredPill.actionGap),
          SizedBox(
              key: accountKey,
              width: 44,
              height: 44,
              child: IconButton(
                  padding: EdgeInsets.zero,
                  tooltip: 'home_account'.tr(),
                  onPressed: onAccountTap ?? () => context.push('/profile'),
                  icon: FigmaIcon.tinted(FigmaIcons.person,
                      color: glass.textSecondary, size: 24))),
        ]));
  }
}

/// 화면 제목 24/600. 글자를 키우면 머리 높이(44)에 맞게만 줄인다.
class _Title extends StatelessWidget {
  const _Title(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(left: 8),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Semantics(
            header: true,
            child: Text(text,
                style: TextStyle(
                    fontFamily: 'Pretendard',
                    fontSize: 24,
                    height: 1.193359375,
                    fontWeight: FontWeight.w600,
                    letterSpacing: -.48,
                    color: context.glass.textPrimary)),
          ),
        ),
      );
}

/// 이름 알약의 자리 — 평소엔 왼쪽, 뒤로가기가 있으면 화면 가운데.
class _PillSlot extends StatelessWidget {
  const _PillSlot({required this.centered, required this.child});
  final bool centered;
  final Widget child;

  @override
  Widget build(BuildContext context) => centered
      ? CustomSingleChildLayout(
          delegate: const _CenteredPill(), child: child)
      : Align(alignment: Alignment.centerLeft, child: child);
}

/// 뒤로가기(44)와 오른쪽 버튼 둘(44+8+44) 사이의 칸에서 알약을 **화면** 가운데에
/// 둔다. 좁은 화면에서는 이름이 한두 글자로 줄지 않게 가운데를 조금 벗어난다.
class _CenteredPill extends SingleChildLayoutDelegate {
  const _CenteredPill();

  static const actionGap = 8.0;
  static const _maxWidth = 164.0;
  static const _left = 8.0;
  static const _right = 6.5;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) =>
      constraints.loosen().copyWith(
          maxWidth: math.min(
              _maxWidth, math.max(0, constraints.maxWidth - _left - _right)));

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    // 오른쪽 버튼 쪽이 뒤로가기보다 (44+8)만큼 넓다.
    final centered =
        (size.width + 44 + actionGap - childSize.width) / 2;
    return Offset(
        math.max(
            _left, math.min(centered, size.width - _right - childSize.width)),
        (size.height - childSize.height) / 2);
  }

  @override
  bool shouldRelayout(_CenteredPill oldDelegate) => false;
}
