import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import '../../../core/theme/glass_palette.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../shared/widgets/skeleton_loading.dart';
import '../domain/redesign_management.dart';
import 'device_management_controller.dart';
import 'widgets/management_widgets.dart';

class DeviceManagementScreen extends ConsumerWidget {
  const DeviceManagementScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(managementInventoryProvider);
    return Scaffold(
        body: SafeArea(
            child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Column(children: [
                  ManagementTopBar(
                      title: 'management_title'.tr(),
                      close: true,
                      onBack: () => context.pop()),
                  Expanded(
                      child: async.when(
                          loading: () =>
                              const SkeletonCard(lineCount: 4, height: 200),
                          error: (_, __) => Center(
                              child: TextButton(
                                  onPressed: () => ref
                                      .invalidate(managementInventoryProvider),
                                  child: Text('management_load_retry'.tr()))),
                          data: (inventory) => ListView(
                                  padding: const EdgeInsets.only(
                                      top: 16, bottom: 24),
                                  children: [
                                    ManagementLabel('management_groups'.tr()),
                                    const SizedBox(height: 12),
                                    if (inventory.groups.isEmpty)
                                      // Figma 990:11767 — 369x64 #F4F4F4 r12.
                                      Container(
                                          key:
                                              const Key('management_no_groups'),
                                          constraints: const BoxConstraints(
                                              minHeight: 64),
                                          alignment: Alignment.centerLeft,
                                          padding: const EdgeInsets.all(16),
                                          decoration: BoxDecoration(
                                              color: context.glass.overlay,
                                              borderRadius:
                                                  BorderRadius.circular(12)),
                                          child: Text(
                                              // 묶을 기기가 있으면 아래 [그룹
                                              // 추가]를 안내한다(982:3947).
                                              (inventory.canAddGroup
                                                      ? 'management_no_groups_add'
                                                      : 'management_no_groups')
                                                  .tr(),
                                              style: managementStyle(context,
                                                      color: context
                                                          .glass.textTertiary)
                                                  .copyWith(height: 28 / 16)))
                                    else
                                      for (final (index, group)
                                          in inventory.groups.indexed) ...[
                                        if (index > 0)
                                          const SizedBox(height: 8),
                                        ManagementGroupCard(
                                            group: group,
                                            members:
                                                inventory.members(group.id),
                                            onTap: () => context
                                                .push('/groups/${group.id}')),
                                      ],
                                    SizedBox(
                                        height:
                                            inventory.groups.isEmpty ? 32 : 36),
                                    ManagementLabel(
                                        'management_ungrouped'.tr()),
                                    const SizedBox(height: 12),
                                    // 허브는 대표 카메라 행 한 줄(짝 사육장 행은 숨김). 그룹 카드는
                                    // 종류 아이콘이라 전체 members를 그대로 쓴다.
                                    if (inventory.displayUngrouped.isEmpty)
                                      Container(
                                          constraints: const BoxConstraints(
                                              minHeight: 64),
                                          alignment: Alignment.centerLeft,
                                          padding: const EdgeInsets.all(16),
                                          decoration: BoxDecoration(
                                              color: context.glass.overlay,
                                              borderRadius:
                                                  BorderRadius.circular(12)),
                                          // Figma 990:11607 — 500/16 줄높이 28.
                                          child: Text(
                                              'management_no_items'.tr(),
                                              style: managementStyle(context,
                                                      color: context
                                                          .glass.textTertiary)
                                                  .copyWith(height: 28 / 16)))
                                    else
                                      Material(
                                        color: context.glass.overlay,
                                        borderRadius: BorderRadius.circular(12),
                                        clipBehavior: Clip.antiAlias,
                                        child: Column(children: [
                                          for (final item
                                              in inventory.displayUngrouped)
                                            ManagementItemRow(
                                                item: item,
                                                onTap: () => context.push(item
                                                            .key.kind ==
                                                        ManagementKind.pet
                                                    ? '/pets/${item.key.id}'
                                                    : '/devices/${item.key.kind.name}/${item.key.id}')),
                                        ]),
                                      ),
                                  ]))),
                  if (async.asData?.value case final inventory?) ...[
                    if (inventory.isEmpty)
                      ManagementButton(
                          key: const Key('management_add_device'),
                          label: 'management_add_device'.tr(),
                          red: true,
                          onPressed: () => context.push('/devices/add'))
                    else if (inventory.canAddGroup)
                      ManagementButton(
                          key: const Key('management_add_group'),
                          label: 'management_add_group'.tr(),
                          red: true,
                          onPressed: () => context.push('/groups/new')),
                    SizedBox(
                        height: (100 - MediaQuery.paddingOf(context).bottom)
                            .clamp(16, 100)),
                  ],
                ]))));
  }
}
