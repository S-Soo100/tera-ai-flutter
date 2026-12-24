import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/theme/glass_palette.dart';
import '../../../my_cage/presentation/management_colors.dart';
import '../../../my_cage/presentation/widgets/management_widgets.dart';
import '../home_card_providers.dart';

/// 카드 홈의 필터 칩(Figma 2303:19441 / 2377:9021). '전체'는 왼쪽에 남고 나머지가
/// 그 밑으로 지나간다. 여러 개를 고를 수 있고, 모두 풀면 전체다.
class HomeFilterChips extends ConsumerStatefulWidget {
  const HomeFilterChips({super.key, required this.onReorder});

  /// 이미 전체일 때 '전체'를 눌렀다.
  final VoidCallback onReorder;

  static const allKey = Key('home_filter_all');
  static const fadeKey = Key('home_filter_fade');
  static Key chipKey(String id) => ValueKey('home_filter_$id');

  @override
  ConsumerState<HomeFilterChips> createState() => _HomeFilterChipsState();
}

class _HomeFilterChipsState extends ConsumerState<HomeFilterChips> {
  static const _margin = 12.0;
  static const _gap = 8.0;

  /// '전체' 오른쪽으로 흐려지는 폭.
  static const _fade = 28.0;

  bool _scrolled = false;

  bool _onScroll(ScrollNotification n) {
    final scrolled = n.metrics.pixels > 0;
    if (scrolled != _scrolled) setState(() => _scrolled = scrolled);
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final cards = ref.watch(homeCardsProvider).valueOrNull ?? const [];
    final filter = ref.watch(homeFilterProvider);
    final all = filter.isEmpty;
    final background = context.glass.surfaceTint;
    return Stack(
      alignment: Alignment.centerLeft,
      children: [
        NotificationListener<ScrollNotification>(
          onNotification: _onScroll,
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: _margin),
            child: Row(children: [
              // 고정된 '전체'가 덮을 자리. 글자를 키워도 폭이 같다.
              ExcludeSemantics(
                child: IgnorePointer(
                  child: Opacity(
                      opacity: 0,
                      child: _Chip(
                          label: 'home_chip_all'.tr(),
                          selected: all,
                          icon: true)),
                ),
              ),
              for (final card in cards) ...[
                const SizedBox(width: _gap),
                _Chip(
                    key: HomeFilterChips.chipKey(card.id),
                    label: card.name,
                    selected: filter.contains(card.id),
                    onTap: () =>
                        ref.read(homeFilterProvider.notifier).toggle(card.id)),
              ],
            ]),
          ),
        ),
        if (_scrolled)
          Positioned.fill(
            child: IgnorePointer(
              child: Align(
                alignment: Alignment.centerLeft,
                child: DecoratedBox(
                  key: HomeFilterChips.fadeKey,
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                        colors: [background, background.withValues(alpha: 0)],
                        stops: const [.6, 1]),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.only(left: _margin, right: _fade),
                    child: ExcludeSemantics(
                      child: Opacity(
                          opacity: 0,
                          child: _Chip(
                              label: 'home_chip_all'.tr(),
                              selected: all,
                              icon: true)),
                    ),
                  ),
                ),
              ),
            ),
          ),
        Padding(
          padding: const EdgeInsets.only(left: _margin),
          child: _Chip(
            key: HomeFilterChips.allKey,
            label: 'home_chip_all'.tr(),
            semantics:
                (all ? 'home_chip_all_reorder' : 'home_chip_all_show').tr(),
            selected: all,
            icon: true,
            onTap: all
                ? widget.onReorder
                : () => ref.read(homeFilterProvider.notifier).showAll(),
          ),
        ),
      ],
    );
  }
}

class _Chip extends StatelessWidget {
  const _Chip({
    super.key,
    required this.label,
    required this.selected,
    this.semantics,
    this.icon = false,
    this.onTap,
  });

  final String label;
  final String? semantics;
  final bool selected;
  final bool icon;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final glass = context.glass;
    final foreground = selected
        ? ManagementColors.buttonForeground(context)
        : glass.textSecondary;
    return Semantics(
      button: true,
      selected: selected,
      child: Material(
        color: selected ? glass.textPrimary : glass.surfaceHeader,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 44),
            child: Padding(
              padding: EdgeInsets.fromLTRB(16, 0, icon ? 12 : 16, 0),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Text(label,
                    maxLines: 1,
                    semanticsLabel: semantics,
                    style: managementStyle(context,
                            weight:
                                selected ? FontWeight.w600 : FontWeight.w500,
                            color: foreground)
                        // Figma 2303:19522 — 안 고른 칩만 자간 -4%.
                        .copyWith(letterSpacing: selected ? -.32 : -.64)),
                if (icon) ...[
                  const SizedBox(width: 4),
                  Icon(Icons.swap_vert, size: 20, color: foreground),
                ],
              ]),
            ),
          ),
        ),
      ),
    );
  }
}
