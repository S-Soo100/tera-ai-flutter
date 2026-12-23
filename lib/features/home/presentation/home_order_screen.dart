import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/glass_palette.dart';
import '../../my_cage/domain/redesign_management.dart';
import '../../my_cage/presentation/widgets/management_widgets.dart';
import '../domain/home_card.dart';
import 'home_card_providers.dart';

/// 카드 순서 변경(`/home/order`, Figma 2303:18329).
///
/// 줄을 놓을 때마다 저장한다 — [확인]·뒤로가기·시스템 뒤로 어느 쪽으로 나가도 같은
/// 결과다. 옮기지 않으면 저장하지 않아 기본 순서(등록순)가 유지된다.
class HomeOrderScreen extends ConsumerWidget {
  const HomeOrderScreen({super.key});

  static const confirmKey = Key('home_order_confirm');
  static Key rowKey(String id) => ValueKey('home_order_row_$id');
  static Key handleKey(String id) => ValueKey('home_order_handle_$id');

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final glass = context.glass;
    final bottom = MediaQuery.paddingOf(context).bottom;
    final cards = ref.watch(homeCardsProvider).valueOrNull ?? const [];

    void move(int from, int to) {
      final ids = [for (final c in cards) c.id];
      final id = ids.removeAt(from);
      ids.insert(to > from ? to - 1 : to, id);
      ref.read(homeCardOrderProvider.notifier).save(ids);
    }

    return Scaffold(
      backgroundColor: glass.wallpaper,
      body: Stack(children: [
        SafeArea(
          bottom: false,
          child: Column(children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: ManagementTopBar(
                  title: 'home_order_title'.tr(),
                  onBack: () => Navigator.of(context).maybePop()),
            ),
            Expanded(
              child: ReorderableListView.builder(
                // 아래는 떠 있는 [확인](56, 세이프 66 위) + 16.
                padding: EdgeInsets.fromLTRB(12, 12, 12, bottom + 66 + 56 + 16),
                buildDefaultDragHandles: false,
                itemCount: cards.length,
                onReorder: move,
                proxyDecorator: (child, _, __) => Material(
                    elevation: 4,
                    color: glass.surfaceTint,
                    borderRadius: BorderRadius.circular(12),
                    child: child),
                itemBuilder: (_, i) => _Row(
                    key: rowKey(cards[i].id),
                    card: cards[i],
                    index: i,
                    last: i == cards.length - 1),
              ),
            ),
          ]),
        ),
        Positioned(
          left: 12,
          right: 12,
          bottom: bottom + 66,
          child: ManagementButton(
              key: confirmKey,
              label: 'common_confirm'.tr(),
              onPressed: () => Navigator.of(context).maybePop()),
        ),
      ]),
    );
  }
}

/// 한 줄 — 64(사이 선 1 포함), 묶음의 바깥 모서리만 r12.
class _Row extends StatelessWidget {
  const _Row(
      {super.key, required this.card, required this.index, required this.last});

  final HomeCard card;
  final int index;
  final bool last;

  @override
  Widget build(BuildContext context) {
    final glass = context.glass;
    const radius = Radius.circular(12);
    return DecoratedBox(
      decoration: BoxDecoration(
          color: glass.surfaceTint,
          borderRadius: BorderRadius.vertical(
              top: index == 0 ? radius : Radius.zero,
              bottom: last ? radius : Radius.zero)),
      child: Container(
        constraints: const BoxConstraints(minHeight: 64),
        decoration: last
            ? null
            : BoxDecoration(
                border: Border(bottom: BorderSide(color: glass.border))),
        padding: const EdgeInsets.only(left: 16),
        child: Row(children: [
          switch (card.kind) {
            HomeCardKind.integrated => const ManagementItemIcon.hub(),
            HomeCardKind.cageOnly =>
              const ManagementItemIcon(ManagementKind.device),
            HomeCardKind.camOnly =>
              const ManagementItemIcon(ManagementKind.camera),
          },
          const SizedBox(width: 12),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(card.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style:
                          managementStyle(context, weight: FontWeight.w600)),
                  const SizedBox(height: 4),
                  Text(
                      switch (card.kind) {
                        HomeCardKind.integrated => 'home_card_kind_integrated',
                        HomeCardKind.cageOnly => 'home_card_kind_cage_only',
                        HomeCardKind.camOnly => 'home_card_kind_cam_only',
                      }
                          .tr(),
                      style: managementStyle(context,
                          size: 14, color: glass.textTertiary)),
                ],
              ),
            ),
          ),
          ReorderableDragStartListener(
            key: HomeOrderScreen.handleKey(card.id),
            index: index,
            child: ColoredBox(
              // 투명한 자리도 잡히게.
              color: Colors.transparent,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
                child: Icon(Icons.drag_handle_rounded,
                    size: 32, color: glass.deviceOff),
              ),
            ),
          ),
        ]),
      ),
    );
  }
}
