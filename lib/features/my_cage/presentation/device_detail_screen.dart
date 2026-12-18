import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../core/theme/glass_palette.dart';
import '../../../shared/widgets/app_tag.dart';
import '../../../shared/widgets/skeleton_loading.dart';
import '../../../shared/widgets/figma_icon.dart';
import '../domain/device_add_flow.dart';
import '../domain/pair_target_kind.dart';
import '../domain/redesign_management.dart';
import '../domain/sys_health.dart';
import 'device_add_flow_controller.dart';
import 'device_management_controller.dart';
import 'lcd_name_sync_providers.dart';
import 'group_editor_screen.dart';
import 'widgets/sys_health_widgets.dart';
import 'widgets/management_widgets.dart';

class DeviceDetailScreen extends ConsumerWidget {
  const DeviceDetailScreen(
      {super.key, required this.kind, required this.itemId});
  final ManagementKind kind;
  final String itemId;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final repo = ref.watch(redesignGroupRepositoryProvider);
    final lcdSync = ref.watch(lcdNameSyncProvider);
    return ref.watch(managementInventoryProvider).when(
        loading: () => const Scaffold(
            body: SafeArea(child: SkeletonCard(lineCount: 3, height: 200))),
        error: (_, __) => Scaffold(
            body: Center(
                child: TextButton(
                    onPressed: () =>
                        ref.invalidate(managementInventoryProvider),
                    child: Text('management_load_retry'.tr())))),
        data: (inventory) {
          final item = inventory.item(ManagementKey(kind: kind, id: itemId));
          if (repo == null || item == null || kind == ManagementKind.pet) {
            return Scaffold(
                body: Center(child: Text('management_item_missing'.tr())));
          }
          return ProviderScope(
              key: ValueKey((repo, lcdSync, kind, itemId)),
              overrides: [
                deviceEditorControllerProvider.overrideWith((ref) =>
                    DeviceEditorController(repo, item, lcdSync: lcdSync)),
              ],
              child: _DeviceDetailBody(item: item, inventory: inventory));
        });
  }
}

class _DeviceDetailBody extends ConsumerWidget {
  const _DeviceDetailBody({required this.item, required this.inventory});
  final ManagementItem item;
  final ManagementInventory inventory;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final draft = ref.watch(deviceEditorControllerProvider);
    final glass = context.glass;
    final dirty = draft.name != item.name;
    // Wi-Fi만 바꿀 수 있는 종류 — 사육장은 실기기 확인 결과에 따라 끈다.
    final wifiKind = switch (item.key.kind) {
      ManagementKind.camera => PairTargetKind.camera,
      ManagementKind.device when supportsWifiChange(PairTargetKind.device) =>
        PairTargetKind.device,
      _ => null,
    };
    // 기기가 보고한 이름(서버 wifi_ssid)이 우선, 없으면 이 폰이 마지막에 붙인
    // 이름 — 다른 폰에서 바꿨으면 옛 이름일 수 있다(펌웨어 보고 요청 2026-09-28).
    final reported = item.wifiName;
    final wifiName = reported != null && reported.isNotEmpty
        ? reported
        : wifiKind == null
            ? null
            : ref
                .watch(deviceWifiNameProvider((wifiKind, item.key.id)))
                .valueOrNull;
    // 오프라인이면 Figma 1913:7510 "추가하기" — 옛 이름을 알아도 지금 연결된
    // 네트워크가 아니다. 그 외엔 이름, 모르면 '--'.
    final wifiValue =
        item.isOnline == false ? 'network_manage_add'.tr() : wifiName ?? '--';
    // 재시작·Wi-Fi 약함 대상 — 개체(pet)엔 없다.
    final SysTarget? sysTarget = switch (item.key.kind) {
      ManagementKind.camera => (PairTargetKind.camera, item.key.id),
      ManagementKind.device => (PairTargetKind.device, item.key.id),
      ManagementKind.pet => null,
    };
    Future<void> leave() async {
      if (draft.saving) return;
      if (!dirty ||
          await managementConfirm(context, 'management_discard'.tr())) {
        if (context.mounted) context.pop();
      }
    }

    Future<void> finish(Future<bool> Function() action) async {
      if (await action() && context.mounted) {
        ref.read(managementMutationCompletedProvider)();
        context.pop();
      }
    }

    Future<void> groups() async {
      final chosen = await Navigator.of(context).push<String>(MaterialPageRoute(
        builder: (_) => ProviderScope(overrides: [
          _selectedDeviceGroupProvider.overrideWith((ref) => item.groupId),
        ], child: _DeviceGroupSettings(item: item, inventory: inventory)),
      ));
      if (chosen == null || !context.mounted) return;
      if (chosen == _removeGroupAction) {
        if (item.groupId != null &&
            await managementConfirm(context, 'management_remove_confirm'.tr(),
                action: 'management_remove'.tr()) &&
            context.mounted) {
          await finish(() => ref
              .read(deviceEditorControllerProvider.notifier)
              .removeFromGroup(item.groupId!));
        }
        return;
      }
      if (chosen == item.groupId) return;
      final target = chosen == 'new' ? null : inventory.group(chosen);
      if (item.groupId != null) {
        final accepted = await managementConfirm(
            context,
            managementMoveMessage(
              item: item.name,
              sourceGroup: inventory.group(item.groupId)?.name ??
                  'management_group'.tr(),
              targetGroup: target?.name,
            ),
            action: 'management_move'.tr());
        if (!accepted || !context.mounted) return;
      }
      await Navigator.of(context).push<void>(MaterialPageRoute(
          builder: (_) =>
              GroupEditorScreen(groupId: target?.id, initialMember: item.key)));
    }

    // 키보드가 열리면 완료만 키보드 위 12에 두고 기기 삭제는 숨긴다(입력 중
    // 오조작 방지, 그룹 편집과 같은 규칙).
    final keyboard = MediaQuery.viewInsetsOf(context).bottom > 0;
    return PopScope(
        canPop: !dirty && !draft.saving,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) leave();
        },
        child: Scaffold(
            body: SafeArea(
                child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: Column(children: [
                      ManagementTopBar(
                          title: 'management_device'.tr(), onBack: leave),
                      Expanded(
                          child: ListView(
                              padding:
                                  const EdgeInsets.only(top: 16, bottom: 24),
                              children: [
                            // Wi-Fi 약함 배너(카메라·사육장 요청서 2026-09-28 §3).
                            if (sysTarget != null)
                              WeakWifiBannerView(target: sysTarget),
                            ManagementLabel('management_device_name'.tr()),
                            const SizedBox(height: 12),
                            ManagementNameField(
                                initialName: draft.name,
                                enabled: !draft.saving,
                                errorKey: draft.nameErrorKey,
                                onChanged: (value) => ref
                                    .read(
                                        deviceEditorControllerProvider.notifier)
                                    .renameDraft(value)),
                            const SizedBox(height: 44),
                            Padding(
                                padding:
                                    const EdgeInsets.symmetric(horizontal: 12),
                                child: Column(children: [
                                  Row(children: [
                                    // 허브는 허브모듈 아이콘 + '허브모듈' 태그(기기 관리 행과 같다).
                                    item.isPairedHub
                                        ? const ManagementItemIcon.hub()
                                        : ManagementItemIcon(item.key.kind),
                                    const SizedBox(width: 12),
                                    Text('management_device_info'.tr(),
                                        style: managementStyle(context,
                                            weight: FontWeight.w600)),
                                    if (item.isPairedHub) ...[
                                      const SizedBox(width: 6),
                                      AppTag(
                                          key: const Key(
                                              'management_detail_hub_tag'),
                                          label: 'management_kind_hub'.tr(),
                                          color: glass.bodySecondary),
                                    ],
                                    const SizedBox(width: 12),
                                    Expanded(
                                        // Figma 990:6405 — 값은 #1E1E1E.
                                        child: Text(item.hardwareId ?? '--',
                                            textAlign: TextAlign.right,
                                            maxLines: 2,
                                            overflow: TextOverflow.ellipsis,
                                            style: managementStyle(context,
                                                weight: FontWeight.w600,
                                                color: glass.textPrimary)))
                                  ]),
                                  const SizedBox(height: 24),
                                  Row(children: [
                                    ManagementSymbolBadge(
                                        'redesign_v2/power_settings_new'),
                                    const SizedBox(width: 12),
                                    Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text('management_power'.tr(),
                                              style: managementStyle(context,
                                                  weight: FontWeight.w600,
                                                  color: glass.textPrimary)),
                                          const SizedBox(height: 4),
                                          Text('management_power_on_label'.tr(),
                                              style: managementStyle(context,
                                                  size: 14,
                                                  color: glass.textTertiary)),
                                        ]),
                                    const Spacer(),
                                    Container(
                                        height: 40,
                                        decoration: BoxDecoration(
                                            color: glass.overlay,
                                            borderRadius:
                                                BorderRadius.circular(12)),
                                        child: Row(children: [
                                          for (final on in [true, false])
                                            InkWell(
                                                key: Key(on
                                                    ? 'management_power_on'
                                                    : 'management_power_off'),
                                                onTap:
                                                    () {}, // Explicit product contract: ON fixed, no command.
                                                child: Container(
                                                    width: 56,
                                                    alignment: Alignment.center,
                                                    decoration: BoxDecoration(
                                                        border: on
                                                            ? Border(
                                                                right: BorderSide(
                                                                    color: glass
                                                                        .border))
                                                            : null),
                                                    child: Text(
                                                        (on
                                                                ? 'management_on'
                                                                : 'management_off')
                                                            .tr(),
                                                        style: managementStyle(
                                                            context))))
                                        ])),
                                  ]),
                                  const SizedBox(height: 24),
                                  Row(children: [
                                    ManagementSymbolBadge(
                                        'redesign_v2/workspaces'),
                                    const SizedBox(width: 12),
                                    Expanded(
                                        child: Text(
                                            inventory
                                                    .group(item.groupId)
                                                    ?.name ??
                                                'management_ungrouped'.tr(),
                                            maxLines: 2,
                                            overflow: TextOverflow.ellipsis,
                                            style: managementStyle(context,
                                                weight: FontWeight.w600))),
                                    TextButton(
                                        style: TextButton.styleFrom(
                                            padding: EdgeInsets.zero,
                                            minimumSize: const Size(0, 36),
                                            tapTargetSize: MaterialTapTargetSize
                                                .shrinkWrap),
                                        onPressed: draft.saving ? null : groups,
                                        child: Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              Text(
                                                  'management_group_setting'
                                                      .tr(),
                                                  style: managementStyle(
                                                      context,
                                                      weight: FontWeight.w600,
                                                      color:
                                                          glass.textPrimary)),
                                              const SizedBox(width: 4),
                                              FigmaIcon.tinted(
                                                  FigmaIcons.arrowNext,
                                                  size: 18,
                                                  color: glass.textSecondary),
                                            ])),
                                  ]),
                                  // 연결된 네트워크(2026-11-19, Figma 1913:7413·
                                  // 7510) — 공유기를 바꿔도 지우지 않고 같은 기기로
                                  // 다시 붙인다. 누르면 이 기기를 미리 체크한
                                  // 네트워크 관리. 오른쪽은 서버 wifi_ssid → 이
                                  // 폰이 붙인 이름 → 오프라인이면 '추가하기' → '--'.
                                  if (wifiKind != null) ...[
                                    const SizedBox(height: 24),
                                    InkWell(
                                        key: const Key('device_wifi_change'),
                                        // 이름을 고치는 중이어도 연다 — 이 화면은
                                        // 아래에 남아 돌아오면 이어서 저장한다.
                                        onTap: draft.saving
                                            ? null
                                            : () => context.push(
                                                '/devices/network',
                                                extra: item.key.id),
                                        child: Row(children: [
                                          ManagementSymbolBadge(
                                              'redesign_v2/wifi'),
                                          const SizedBox(width: 12),
                                          Text('network_manage_connected'.tr(),
                                              style: managementStyle(context,
                                                  weight: FontWeight.w600)),
                                          const SizedBox(width: 12),
                                          Expanded(
                                              child: Text(wifiValue,
                                                  key: const Key(
                                                      'device_wifi_name'),
                                                  textAlign: TextAlign.right,
                                                  maxLines: 1,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style: managementStyle(
                                                      context,
                                                      weight:
                                                          FontWeight.w600))),
                                          const SizedBox(width: 4),
                                          FigmaIcon.tinted(FigmaIcons.arrowNext,
                                              size: 18,
                                              color: glass.textSecondary),
                                        ])),
                                  ],
                                  // 기기 재시작(카메라·사육장 요청서 2026-09-28
                                  // §2) — 켜져 있고 신 펌웨어일 때만 보인다.
                                  if (sysTarget != null)
                                    RebootRow(target: sysTarget),
                                ])),
                            if (draft.errorKey != null)
                              Padding(
                                  padding: const EdgeInsets.all(12),
                                  child: Text(draft.errorKey!.tr(),
                                      key: const Key('management_save_error'),
                                      style: managementStyle(context,
                                          size: 14, color: glass.navSelected))),
                          ])),
                      ManagementButton(
                          label: (draft.saving
                                  ? 'management_saving'
                                  : 'management_done')
                              .tr(),
                          onPressed: draft.saving
                              ? null
                              : () => finish(() => ref
                                  .read(deviceEditorControllerProvider.notifier)
                                  .save(inventory))),
                      if (!keyboard)
                        SizedBox(
                            width: double.infinity,
                            height: 56,
                            child: TextButton(
                                onPressed: draft.saving
                                    ? null
                                    : () async {
                                        if (await managementConfirm(
                                                context,
                                                (item.isPairedHub
                                                        // 허브는 카메라·사육장이 함께 해제된다(서버).
                                                        ? 'management_delete_confirm_hub'
                                                        : wifiKind == null
                                                            ? 'management_delete_confirm'
                                                            : 'management_delete_confirm_wifi')
                                                    .tr(),
                                                action:
                                                    'management_delete'.tr()) &&
                                            context.mounted) {
                                          await finish(() => ref
                                              .read(
                                                  deviceEditorControllerProvider
                                                      .notifier)
                                              .unlink());
                                        }
                                      },
                                child: Text('management_delete_device'.tr(),
                                    style: managementStyle(context,
                                            size: 18,
                                            weight: FontWeight.w600,
                                            color: glass.navSelected)
                                        .copyWith(height: 28 / 18)))),
                      SizedBox(height: keyboard ? 12 : 10),
                    ])))));
  }
}

const _removeGroupAction = '__remove_group__';
final _selectedDeviceGroupProvider =
    StateProvider.autoDispose<String?>((ref) => null);

/// Membership controls live on the Figma group-settings page, not the device page.
class _DeviceGroupSettings extends ConsumerWidget {
  const _DeviceGroupSettings({required this.item, required this.inventory});
  final ManagementItem item;
  final ManagementInventory inventory;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final selected = ref.watch(_selectedDeviceGroupProvider);
    final glass = context.glass;
    // 허브 짝이 다 든 그룹 — 사육장·카메라 자리 대신 허브모듈 아이콘 하나
    // (그룹 카드와 같다, 2026-12-03).
    final hubGroups = {
      for (final group in inventory.groups)
        if (managementHoldsHubPair(inventory.members(group.id))) group.id
    };
    return Scaffold(
        body: SafeArea(
            child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Column(children: [
        ManagementTopBar(
            title: 'management_group_setting'.tr(),
            onBack: () => Navigator.pop(context)),
        Expanded(
            child: ListView(padding: const EdgeInsets.only(top: 16), children: [
          Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Row(children: [
                item.isPairedHub
                    ? const ManagementItemIcon.hub()
                    : ManagementItemIcon(item.key.kind),
                const SizedBox(width: 12),
                Expanded(
                    child: Row(children: [
                  Flexible(
                      child: Text(item.name,
                          style: managementStyle(context,
                              weight: FontWeight.w600))),
                  if (item.isPairedHub) ...[
                    const SizedBox(width: 6),
                    AppTag(
                        label: 'management_kind_hub'.tr(),
                        color: glass.bodySecondary),
                  ],
                ])),
                const SizedBox(width: 12),
                Expanded(
                    child: Text(item.hardwareId ?? '--',
                        textAlign: TextAlign.right,
                        style: managementStyle(context,
                            color: glass.textPrimary, weight: FontWeight.w600),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis)),
              ])),
          const SizedBox(height: 28),
          for (final group in inventory.groups)
            Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Material(
                  color: glass.overlay,
                  borderRadius: BorderRadius.circular(12),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(12),
                    onTap: () => ref
                        .read(_selectedDeviceGroupProvider.notifier)
                        .state = group.id,
                    child: Padding(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 16, vertical: 12),
                        child: Row(children: [
                          Expanded(
                              child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                Text(
                                    group.number == null
                                        ? 'management_group'.tr()
                                        : 'management_group_number'.tr(
                                            namedArgs: {
                                                'number': '${group.number}'
                                              }),
                                    style: managementStyle(context,
                                        color: glass.textTertiary)),
                                const SizedBox(height: 16),
                                Text(group.name,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: managementStyle(context,
                                        weight: FontWeight.w600)),
                              ])),
                          if (hubGroups.contains(group.id)) ...[
                            const SizedBox(width: 8),
                            const ManagementItemIcon.hub(),
                          ],
                          for (final kind in ManagementKind.values)
                            if (kind == ManagementKind.pet ||
                                !hubGroups.contains(group.id)) ...[
                              const SizedBox(width: 8),
                              ManagementItemIcon(kind,
                                  backgroundColor: inventory
                                          .members(group.id)
                                          .any((item) => item.key.kind == kind)
                                      ? glass.textSecondary
                                      : glass.textTertiary),
                            ],
                          const SizedBox(width: 8),
                          FigmaIcon.tinted(
                              selected == group.id
                                  ? 'redesign_v2/check_box_300'
                                  : 'redesign_v2/check_box_outline_blank_400',
                              size: 24,
                              color: selected == group.id
                                  ? glass.navSelected
                                  : glass.deviceOff),
                        ])),
                  ),
                )),
          Material(
              color: glass.overlay,
              borderRadius: BorderRadius.circular(12),
              child: InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: () => Navigator.pop(context, 'new'),
                  child: SizedBox(
                      height: 52,
                      child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 16),
                          child: Row(children: [
                            FigmaIcon.tinted(FigmaIcons.add,
                                size: 24, color: glass.navSelected),
                            const SizedBox(width: 4),
                            Text('management_add_group'.tr(),
                                style: managementStyle(context,
                                        weight: FontWeight.w600,
                                        color: glass.navSelected)
                                    .copyWith(height: 28 / 16)),
                          ]))))),
        ])),
        ManagementButton(
            label: 'management_done'.tr(),
            onPressed: selected == null
                ? null
                : () => Navigator.pop(context, selected)),
        if (item.groupId != null)
          SizedBox(
              width: double.infinity,
              height: 56,
              child: TextButton(
                onPressed: () => Navigator.pop(context, _removeGroupAction),
                child: Text('management_remove_group'.tr(),
                    style: managementStyle(context,
                            size: 18,
                            color: glass.navSelected,
                            weight: FontWeight.w600)
                        .copyWith(height: 28 / 18)),
              )),
        const SizedBox(height: 10),
      ]),
    )));
  }
}
