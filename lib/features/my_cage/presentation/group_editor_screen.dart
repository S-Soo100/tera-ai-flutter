import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../core/theme/glass_palette.dart';
import '../../../shared/widgets/figma_icon.dart';
import '../../../shared/widgets/skeleton_loading.dart';
import '../domain/redesign_management.dart';
import 'device_management_controller.dart';
import 'lcd_name_sync_providers.dart';
import 'widgets/management_widgets.dart';

class GroupEditorScreen extends ConsumerWidget {
  const GroupEditorScreen(
      {super.key,
      this.groupId,
      this.initialMember,
      this.selectMembers = false});
  final bool selectMembers;
  final String? groupId;

  /// Only used after the device membership selector confirmed any move.
  final ManagementKey? initialMember;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final repo = ref.watch(redesignGroupRepositoryProvider);
    final lcdSync = ref.watch(lcdNameSyncProvider);
    final async = ref.watch(managementInventoryProvider);
    return async.when(
        loading: () => const Scaffold(
            body: SafeArea(child: SkeletonCard(lineCount: 3, height: 200))),
        error: (_, __) => Scaffold(
            body: Center(
                child: TextButton(
                    onPressed: () =>
                        ref.invalidate(managementInventoryProvider),
                    child: Text('management_load_retry'.tr())))),
        data: (inventory) {
          if (repo == null ||
              (groupId != null && inventory.group(groupId) == null)) {
            return Scaffold(
                body: Center(child: Text('management_item_missing'.tr())));
          }
          var draft = groupId == null
              ? GroupEditDraft(
                  useDefaultName: true,
                  name: nextManagementName('management_default_group'.tr(),
                      inventory.groups.map((g) => g.name)))
              : GroupEditDraft.existing(inventory.group(groupId)!, inventory);
          final member =
              initialMember == null ? null : inventory.item(initialMember!);
          if (member != null && !draft.members.contains(member.key)) {
            draft = draft.select(member, inventory);
          }
          if (selectMembers) draft = draft.copy(step: GroupEditorStep.members);
          final initial = draft;
          return ProviderScope(
              key: ValueKey((repo, lcdSync, groupId, initialMember)),
              overrides: [
                groupEditorControllerProvider.overrideWith((ref) =>
                    GroupEditorController(repo, initial, lcdSync: lcdSync)),
              ],
              child: _GroupEditorBody(inventory: inventory, initial: initial));
        });
  }
}

class _GroupEditorBody extends ConsumerWidget {
  const _GroupEditorBody({required this.inventory, required this.initial});
  final ManagementInventory inventory;
  final GroupEditDraft initial;

  /// 구성원 단계에서 행이 놓일 칸. 허브는 대표 카메라 행이 "사육장" 칸에 선다.
  ManagementKind _column(ManagementItem item) =>
      item.key.kind == ManagementKind.camera && item.isPairedHub
          ? ManagementKind.device
          : item.key.kind;

  /// 검토 단계에서 숨기는 허브 사육장 키(대표 카메라 행이 한 줄로 보인다).
  bool _isHubDevice(ManagementKey key) =>
      key.kind == ManagementKind.device &&
      (inventory.item(key)?.isPairedHub ?? false);

  /// 서버가 "그룹에 같은 종류 자리가 찼다"고 거절한 실패 키.
  static const _slotTakenKeys = {
    'management_slot_taken_device',
    'management_slot_taken_camera',
    'management_slot_taken',
  };

  /// 자리가 찬 그룹에 넣으려던 기기 — 원래 이 그룹이 아니던 사육장·카메라
  /// 키. 허브면 대표 카메라 키, 아니면 첫 키. 없으면 null(빈 새 그룹).
  ManagementKey? _newGroupItem(GroupEditDraft draft) {
    final incoming = draft.members
        .where((key) =>
            (key.kind == ManagementKind.device ||
                key.kind == ManagementKind.camera) &&
            draft.expectedGroups[key] != draft.groupId)
        .toList();
    for (final key in incoming) {
      final partner = inventory.pairOf(key);
      if (partner == null) continue;
      return key.kind == ManagementKind.camera ? key : partner.key;
    }
    return incoming.firstOrNull;
  }
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final draft = ref.watch(groupEditorControllerProvider);
    final dirty = draft.name != initial.name ||
        draft.members.length != initial.members.length ||
        !draft.members.containsAll(initial.members);
    Future<void> leave() async {
      if (draft.saving) return;
      if (draft.step == GroupEditorStep.members) {
        ref.read(groupEditorControllerProvider.notifier).step(
            initial.groupId == null
                ? GroupEditorStep.name
                : GroupEditorStep.review);
        return;
      }
      if (!dirty ||
          await managementConfirm(context, 'management_discard'.tr())) {
        if (context.mounted) context.pop();
      }
    }

    // 허브 대표 행은 두 키 중 하나라도 들어 있으면 선택된 것으로 본다.
    bool isSelected(ManagementItem item) =>
        draft.members.contains(item.key) ||
        draft.members.contains(inventory.pairOf(item.key)?.key);
    final hubSelected = inventory.displayItems.any((i) =>
        i.key.kind == ManagementKind.camera && i.isPairedHub && isSelected(i));

    Future<void> select(ManagementItem item) async {
      final controller = ref.read(groupEditorControllerProvider.notifier);
      if (!isSelected(item) &&
          draft.requiresMoveConfirmation(item, inventory)) {
        // 원래 그룹 이름은 대표 행 기준, 대표 행이 미지정이면 허브 짝 기준.
        final sourceGroupId =
            item.groupId ?? inventory.pairOf(item.key)?.groupId;
        final confirmed = await managementConfirm(
            context,
            managementMoveMessage(
              item: item.name,
              sourceGroup: inventory.group(sourceGroupId)?.name ??
                  'management_group'.tr(),
              targetGroup: draft.name,
            ),
            action: 'management_move'.tr());
        if (!confirmed || !context.mounted) return;
      }
      controller.select(item, inventory);
    }

    Future<void> finish() async {
      // Let PopScope observe the committed state before leaving a dirty editor.
      await WidgetsBinding.instance.endOfFrame;
      if (!context.mounted) return;
      final refresh = ref.read(managementMutationCompletedProvider);
      context.pop();
      refresh();
    }

    Future<void> deleteGroup() async {
      if (draft.saving) return;
      final confirmed = await managementConfirm(
          context, 'management_delete_group_confirm'.tr(),
          action: 'management_delete'.tr());
      if (!confirmed || !context.mounted) return;
      if (await ref
          .read(groupEditorControllerProvider.notifier)
          .deleteGroup()) {
        await finish();
      }
    }

    Future<void> action() async {
      final controller = ref.read(groupEditorControllerProvider.notifier);
      switch (draft.step) {
        case GroupEditorStep.name:
          if (controller.validateName(inventory)) {
            controller.step(GroupEditorStep.members);
          }
        case GroupEditorStep.members:
          if (draft.members.isNotEmpty) controller.step(GroupEditorStep.review);
        case GroupEditorStep.review:
          if (await controller.save(inventory) && context.mounted) {
            await finish();
          }
      }
    }

    final button = switch (draft.step) {
      GroupEditorStep.name => 'management_choose_members',
      GroupEditorStep.members => 'management_select',
      GroupEditorStep.review =>
        draft.groupId == null ? 'management_create_group' : 'management_done',
    };
    final floatingSelection = draft.step == GroupEditorStep.members;
    // 키보드가 열리면 버튼은 키보드 위 12, 그룹 삭제는 숨긴다(입력 중 오조작
    // 방지·로그인 가입 링크와 같은 규칙). 하단 100을 지키면 버튼이 키보드 위로
    // 떠 작은 폰에서 입력칸 자리를 먹었다(2026-11-08).
    final keyboard = MediaQuery.viewInsetsOf(context).bottom > 0;
    final showDelete = draft.groupId != null &&
        draft.step == GroupEditorStep.review &&
        !keyboard;
    final buttonBottom =
        (100 - MediaQuery.paddingOf(context).bottom).clamp(16.0, 100.0);
    final nextButton = ManagementButton(
        key: const Key('management_group_next'),
        label: (draft.saving ? 'management_saving' : button).tr(),
        onPressed: draft.saving ||
                (draft.step != GroupEditorStep.members &&
                    draft.nameErrorKey != null) ||
                (draft.step == GroupEditorStep.members && draft.members.isEmpty)
            ? null
            : action);
    return PopScope(
        canPop: draft.finished || (!dirty && !draft.saving),
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) leave();
        },
        child: Scaffold(
            body: SafeArea(
                child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: Column(children: [
                      ManagementTopBar(
                          title: 'management_group'.tr(), onBack: leave),
                      Expanded(
                          child: Stack(fit: StackFit.expand, children: [
                        ListView(
                            padding: EdgeInsets.only(
                                top: 16,
                                bottom: floatingSelection
                                    ? buttonBottom + 56 + 24
                                    : 24),
                            children: [
                              if (draft.step == GroupEditorStep.name) ...[
                                Padding(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 12),
                                    child: Text('management_name_heading'.tr(),
                                        style: managementStyle(context,
                                            size: 18,
                                            weight: FontWeight.w600))),
                                const SizedBox(height: 8),
                                Padding(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 12),
                                    child: Text('management_name_hint'.tr(),
                                        style: managementStyle(context,
                                            size: 14,
                                            color:
                                                context.glass.bodySecondary))),
                                const SizedBox(height: 16),
                              ] else if (draft.step ==
                                  GroupEditorStep.review) ...[
                                ManagementLabel('management_group_name'.tr()),
                                const SizedBox(height: 12),
                              ],
                              if (draft.step != GroupEditorStep.members)
                                ManagementNameField(
                                    initialName: draft.name,
                                    enabled: !draft.saving,
                                    errorBelowField: true,
                                    errorKey: draft.nameErrorKey ==
                                            'management_name_duplicate'
                                        ? 'management_group_name_duplicate'
                                        : draft.nameErrorKey,
                                    onChanged: (value) {
                                      final controller = ref.read(
                                          groupEditorControllerProvider
                                              .notifier);
                                      final revalidate =
                                          draft.nameErrorKey != null;
                                      controller.name(value);
                                      if (revalidate) {
                                        controller.validateName(inventory);
                                      }
                                    }),
                              if (draft.step == GroupEditorStep.members) ...[
                                Padding(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 12),
                                    child: Text(draft.name,
                                        style: managementStyle(context,
                                            size: 18,
                                            weight: FontWeight.w600))),
                                const SizedBox(height: 8),
                                Padding(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 12),
                                    child: Text('management_member_hint'.tr(),
                                        style: managementStyle(context,
                                            size: 14,
                                            color:
                                                context.glass.bodySecondary))),
                                const SizedBox(height: 24),
                                for (final kind in ManagementKind.values) ...[
                                  ManagementLabel(
                                      'management_kind_${kind.name}'.tr()),
                                  const SizedBox(height: 12),
                                  if (kind == ManagementKind.camera &&
                                      hubSelected)
                                    Padding(
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: 12),
                                        child: Text(
                                            'management_hub_includes_camera'
                                                .tr(),
                                            style: managementStyle(context,
                                                size: 14,
                                                color: context
                                                    .glass.bodySecondary)))
                                  else
                                    Material(
                                      color: context.glass.overlay,
                                      borderRadius: BorderRadius.circular(12),
                                      clipBehavior: Clip.antiAlias,
                                      child: Column(children: [
                                        for (final item in inventory
                                            .displayItems
                                            .where((i) => _column(i) == kind))
                                          ManagementItemRow(
                                              item: item,
                                              groupName: inventory
                                                  .group(item.groupId)
                                                  ?.name,
                                              selected: isSelected(item),
                                              onTap: draft.saving
                                                  ? null
                                                  : () => select(item)),
                                      ]),
                                    ),
                                  const SizedBox(height: 24),
                                ],
                              ],
                              if (draft.step == GroupEditorStep.review) ...[
                                const SizedBox(height: 44),
                                ManagementLabel('management_members'.tr()),
                                const SizedBox(height: 12),
                                Material(
                                  color: context.glass.overlay,
                                  borderRadius: BorderRadius.circular(12),
                                  clipBehavior: Clip.antiAlias,
                                  child: Column(children: [
                                    for (final kind in ManagementKind.values)
                                      for (final key in draft.members.where(
                                          (m) =>
                                              m.kind == kind &&
                                              !_isHubDevice(m)))
                                        if (inventory.item(key)
                                            case final item?)
                                          ManagementItemRow(
                                            item: item,
                                            showArrow: initial.groupId != null,
                                            onTap: initial.groupId == null ||
                                                    draft.saving
                                                ? null
                                                : () => context.push(item
                                                            .key.kind ==
                                                        ManagementKind.pet
                                                    ? '/pets/${item.key.id}/edit'
                                                    : '/devices/${item.key.kind.name}/${item.key.id}'),
                                          ),
                                  ]),
                                ),
                                const SizedBox(height: 8),
                                Container(
                                    height: 52,
                                    decoration: BoxDecoration(
                                        color: context.glass.overlay,
                                        borderRadius:
                                            BorderRadius.circular(12)),
                                    child: TextButton(
                                        style: TextButton.styleFrom(
                                            padding: const EdgeInsets.symmetric(
                                                horizontal: 16)),
                                        onPressed: draft.saving
                                            ? null
                                            : () => ref
                                                .read(
                                                    groupEditorControllerProvider
                                                        .notifier)
                                                .step(GroupEditorStep.members),
                                        child: Row(children: [
                                          FigmaIcon.tinted(FigmaIcons.add,
                                              size: 24,
                                              color: context.glass.navSelected),
                                          const SizedBox(width: 4),
                                          Text('management_add_change'.tr(),
                                              style: managementStyle(context,
                                                      weight: FontWeight.w600,
                                                      color: context
                                                          .glass.navSelected)
                                                  .copyWith(height: 28 / 16))
                                        ]))),
                              ],
                              if (draft.errorKey != null)
                                Padding(
                                    padding: const EdgeInsets.all(12),
                                    child: Text(draft.errorKey!.tr(),
                                        key: const Key('management_save_error'),
                                        style: managementStyle(context,
                                            size: 14,
                                            color: context.glass.navSelected))),
                              if (_slotTakenKeys.contains(draft.errorKey))
                                Align(
                                    alignment: Alignment.centerLeft,
                                    child: TextButton(
                                        key: const Key(
                                            'management_new_group_with_item'),
                                        onPressed: draft.saving
                                            ? null
                                            : () => context.pushReplacement(
                                                '/groups/new',
                                                extra: _newGroupItem(draft)),
                                        child: Text(
                                            'management_new_group_with_item'
                                                .tr(),
                                            style: managementStyle(context,
                                                weight: FontWeight.w600,
                                                color: context
                                                    .glass.navSelected)))),
                            ]),
                        if (floatingSelection)
                          Positioned(
                              left: 0,
                              right: 0,
                              bottom: buttonBottom,
                              child: nextButton),
                      ])),
                      if (!floatingSelection) nextButton,
                      if (showDelete)
                        SizedBox(
                            height: 56,
                            child: TextButton(
                                key: const Key('management_delete_group'),
                                onPressed: draft.saving ? null : deleteGroup,
                                child: Text('management_delete_group'.tr(),
                                    style: managementStyle(context,
                                            size: 18,
                                            weight: FontWeight.w600,
                                            color: context.glass.navSelected)
                                        .copyWith(height: 28 / 18)))),
                      if (!floatingSelection)
                        SizedBox(
                            height: keyboard
                                ? 12
                                : showDelete
                                    ? 10
                                    : (100 -
                                            MediaQuery.paddingOf(context)
                                                .bottom)
                                        .clamp(16, 100)),
                    ])))));
  }
}
