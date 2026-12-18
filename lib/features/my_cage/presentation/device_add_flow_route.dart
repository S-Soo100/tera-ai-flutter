import 'dart:async';

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';
import '../../auth/presentation/auth_providers.dart';
import '../data/redesign_group_repository.dart';
import '../domain/device_add_flow.dart';
import '../domain/pair_target_kind.dart';
import '../domain/redesign_management.dart';
import 'device_add_flow_controller.dart';
import 'device_add_flow_screen.dart';
import 'device_management_controller.dart';
import 'lcd_name_sync_providers.dart';

/// Scope keeps one idempotency key throughout a physical pairing session.
class DeviceAddFlowRoute extends ConsumerWidget {
  const DeviceAddFlowRoute(
      {super.key,
      this.initialKind,
      this.onProvisioned,
      this.flowKey,
      this.wifiTarget,
      this.networkManage})
      : assert(wifiTarget == null || networkManage == null);
  final PairTargetKind? initialKind;

  /// [Wi-Fi 바꾸기]로 열었으면 그 기기 — 등록 없이 Wi-Fi만 보낸다(2026-09-28).
  final WifiChangeTarget? wifiTarget;

  /// 네트워크 관리로 열었으면 그 요청 — 근처의 이 계정 기기 여러 대에 등록 없이
  /// Wi-Fi만 보낸다(2026-11-19).
  final NetworkManageRequest? networkManage;
  final VoidCallback? onProvisioned;

  /// 통합 테스트가 이 Route 안의 flow 컨트롤러를 찾을 때만 쓴다.
  @visibleForTesting
  final Object? flowKey;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final account = ref.watch(currentUserProvider.select((u) => u?.id));
    return ProviderScope(
        key: ValueKey(account),
        overrides: [
          deviceAddWifiTargetProvider.overrideWithValue(wifiTarget),
          deviceAddNetworkManageProvider.overrideWithValue(networkManage),
          deviceAddCompletedProvider.overrideWith(
              (ref) => ref.read(managementMutationCompletedProvider)),
          deviceAddAutoGroupProvider.overrideWith((ref) {
            // 서버 멱등 키는 저장할 구성마다 하나다 — 같은 구성을 다시 보낼
            // 때(다시 묶기·시간 초과 뒤 재시도)만 같은 키를 쓴다. 허브 묶기와
            // 두 기기 묶기가 한 키를 나눠 쓰면, 앞 요청이 서버에서 성공했을 때
            // 뒤 요청이 다른 구성인데도 앞 결과를 돌려받는다(2026-12-03 리뷰).
            final requestIds = <String, String>{};
            Future<String> save(
                RedesignGroupRepository repository, GroupEditDraft draft) {
              final members = [
                for (final key in draft.members) '${key.kind.name}:${key.id}'
              ]..sort();
              final requestId = requestIds.putIfAbsent(
                  '${draft.groupId}|${members.join(',')}',
                  () => const Uuid().v4());
              return repository.saveGroup(draft, requestId: requestId);
            }

            final repository = ref.watch(redesignGroupRepositoryProvider);
            final lcdSync = ref.watch(lcdNameSyncProvider);
            var alive = true;
            ref.onDispose(() => alive = false);
            return (owner, registeredIds) async {
              if (!alive ||
                  account == null ||
                  owner != account ||
                  repository == null) {
                throw const ManagementFailure('management_auth_changed');
              }
              final inventory = await repository.load();
              final (:groupId, :lcdDevice, :refresh) =
                  await _autoGroup(inventory, registeredIds, repository, save);
              // 묶기(저장)가 끝난 뒤에만 LCD를 그 그룹 이름에 맞춘다 — 기다리지
              // 않는다(2026-12-18 결정 4). 저장이 예외면 여기까지 오지 않는다.
              if (groupId != null && lcdDevice != null && alive) {
                unawaited(lcdSync.request(lcdDevice, GroupOwner(groupId)));
              }
              if (refresh && alive) {
                ref.read(managementMutationCompletedProvider)();
              }
              return groupId;
            };
          }),
          deviceAddSingleDeviceRegisteredProvider.overrideWith((ref) {
            final lcdSync = ref.watch(lcdNameSyncProvider);
            var alive = true;
            ref.onDispose(() => alive = false);
            // 사육장 하나만 등록 — 그룹 밖이라 LCD는 그 기기 이름을 따른다.
            return (owner, deviceId) {
              if (!alive || account == null || owner != account) return;
              unawaited(lcdSync.request(
                  deviceId,
                  ItemOwner(ManagementKey(
                      kind: ManagementKind.device, id: deviceId))));
            };
          }),
        ],
        child: DeviceAddFlowScreen(
            initialKind: wifiTarget?.kind ?? initialKind,
            wifiTarget: wifiTarget,
            networkManage: networkManage,
            onProvisioned: onProvisioned,
            flowKey: flowKey));
  }

  /// 새로 등록한 기기를 묶는다. 묶지 않으면 [groupId]가 null.
  /// - lcdDevice: LCD를 맞출 사육장 행 — 그 그룹에 든 사육장이다. 허브가 끼면
  ///   허브의 짝 사육장 행(카메라 행 id로 `/lcd`를 부르면 404, 함께 등록한
  ///   nano는 허브 그룹에 넣지 않는다), 아니면 새로 등록한 사육장.
  /// - refresh: 홈 갱신 신호를 보낼지 — 기존 동작 그대로(두 기기가 이미 같은
  ///   그룹이면 보내지 않는다).
  static Future<({String? groupId, String? lcdDevice, bool refresh})>
      _autoGroup(
          ManagementInventory inventory,
          Map<PairTargetKind, String> registeredIds,
          RedesignGroupRepository repository,
          Future<String> Function(RedesignGroupRepository, GroupEditDraft)
              save) async {
    final keys = {
      for (final entry in registeredIds.entries)
        ManagementKey(
            kind: entry.key == PairTargetKind.device
                ? ManagementKind.device
                : ManagementKind.camera,
            id: entry.value)
    };
    // 허브(짝이 있는 카메라)가 끼어 있으면 허브 두 행만 묶는다. 함께
    // 등록한 nano 사육장까지 넣으면 서버가 허브 사육장 행을 끌어와
    // 사육장 자리가 겹친다(group_slot_taken, 2026-12-03 리뷰).
    final hub = keys
        .where((key) =>
            key.kind == ManagementKind.camera && inventory.pairOf(key) != null)
        .firstOrNull;
    if (keys.length == 1 || hub != null) {
      final key = hub ?? keys.single;
      final groupId =
          await _groupHub(inventory, key, (draft) => save(repository, draft));
      final partner = inventory.pairOf(key)?.key;
      return (
        groupId: groupId,
        lcdDevice: partner != null && partner.kind == ManagementKind.device
            ? partner.id
            : null,
        refresh: groupId != null,
      );
    }
    if (keys.length != 2 || keys.any((key) => inventory.item(key) == null)) {
      throw const ManagementFailure('management_item_missing');
    }
    final lcdDevice = registeredIds[PairTargetKind.device];
    final groups = {for (final key in keys) inventory.item(key)!.groupId};
    if (groups.length == 1 && groups.single != null) {
      return (groupId: groups.single!, lcdDevice: lcdDevice, refresh: false);
    }
    if (groups.any((g) => g != null)) {
      throw const ManagementFailure('management_save_failed');
    }
    final groupId = await save(
        repository,
        GroupEditDraft(
            name: nextManagementName('management_default_group'.tr(),
                inventory.groups.map((g) => g.name)),
            members: keys,
            expectedGroups: {for (final key in keys) key: null},
            useDefaultName: true));
    return (groupId: groupId, lcdDevice: lcdDevice, refresh: true);
  }

  /// 허브(카메라 행 1 + 사육장 행 1, `cameras.device_id`로 이음)를 BLE로 등록하면
  /// 결과는 카메라 하나뿐이다. 짝 사육장 행을 찾아 두 행을 한 그룹에 둔다
  /// (2026-11-30). 묶지 않으면 null — 단독 카메라 결과 화면이 그대로 남는다.
  /// - 짝이 없다(구형 카메라, 또는 등록 직후 서버가 아직 짝을 안 이음): null.
  /// - 둘 다 그룹 밖: 새 그룹(서버 기본 이름).
  /// - 같은 그룹: 그 그룹.
  /// - 한쪽만 그룹: 그 그룹에 함께 넣는다(`existing`이 짝을 보충한다).
  /// - 서로 다른 그룹: 사용자가 정할 일이라 그대로 둔다(null).
  static Future<String?> _groupHub(ManagementInventory inventory,
      ManagementKey key, Future<String> Function(GroupEditDraft) save) async {
    if (key.kind != ManagementKind.camera) return null;
    final camera = inventory.item(key);
    final partner = inventory.pairOf(key);
    if (camera == null || partner == null) return null;
    final pair = {camera.key, partner.key};
    if (camera.groupId == partner.groupId) {
      if (camera.groupId case final groupId?) return groupId;
      return save(GroupEditDraft(
          name: nextManagementName('management_default_group'.tr(),
              inventory.groups.map((g) => g.name)),
          members: pair,
          expectedGroups: {
            camera.key: camera.groupId,
            partner.key: partner.groupId
          },
          useDefaultName: true));
    }
    if (camera.groupId != null && partner.groupId != null) return null;
    final group = inventory.group(camera.groupId ?? partner.groupId);
    if (group == null) return null;
    final draft = GroupEditDraft.existing(group, inventory);
    // 그 그룹에 다른 사육장·카메라가 이미 있으면(종류별 1대 규칙) 묶지 않는다.
    int count(ManagementKind kind) =>
        draft.members.where((m) => m.kind == kind).length;
    if (!draft.members.containsAll(pair) ||
        count(ManagementKind.device) != 1 ||
        count(ManagementKind.camera) != 1) {
      return null;
    }
    return save(draft);
  }
}
