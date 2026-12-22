import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart' show Characters;

enum ManagementKind { device, camera, pet }

@immutable
class ManagementKey {
  const ManagementKey({required this.kind, required this.id});
  final ManagementKind kind;
  final String id;
  @override
  bool operator ==(Object other) =>
      other is ManagementKey && kind == other.kind && id == other.id;
  @override
  int get hashCode => Object.hash(kind, id);
}

@immutable
class ManagementItem {
  const ManagementItem(
      {required this.key,
      required this.name,
      this.groupId,
      this.hardwareId,
      this.isOnline,
      this.subtitle,
      this.wifiName,
      this.pairedId});
  final ManagementKey key;

  /// 허브 짝 행 id. 허브는 카메라 행 1 + 사육장 행 1이고 `cameras.device_id`
  /// (uuid → devices.id)로 잇는다. 카메라 행이면 짝 사육장 id, 사육장 행이면
  /// 짝 카메라 id. 두 행이 모두 표시 대상일 때만 채운다.
  final String? pairedId;

  /// 허브 쌍의 한쪽인지. `Device.isHub`(히터·LCD 기능 판단)와는 다른 개념이다.
  bool get isPairedHub => pairedId != null;

  /// 기기가 보고한 연결 Wi-Fi 이름(서버 `wifi_ssid`) — 펌웨어 보고 전엔 null이고
  /// 기기 상세는 이 폰이 붙인 이름으로 대신한다(2026-09-28 요청).
  final String? wifiName;
  final String name;
  final String? groupId;
  final String? hardwareId;
  final bool? isOnline;
  final String? subtitle;
}

@immutable
class ManagementGroup {
  const ManagementGroup({required this.id, required this.name, this.number});
  final String id;
  final String name;

  /// Null until the server provides a stable creation ordinal. A list index
  /// is not a group number and is never persisted as one.
  final int? number;
}

@immutable
class ManagementInventory {
  ManagementInventory(
      {required List<ManagementGroup> groups,
      required List<ManagementItem> items})
      : groups = List.unmodifiable(groups),
        items = List.unmodifiable(items);
  final List<ManagementGroup> groups;
  final List<ManagementItem> items;
  bool get isEmpty => items.isEmpty && groups.isEmpty;
  List<ManagementItem> members(String groupId) =>
      items.where((i) => i.groupId == groupId).toList()
        ..sort((a, b) => a.key.kind.index.compareTo(b.key.kind.index));
  List<ManagementItem> get ungrouped =>
      items.where((i) => i.groupId == null).toList()
        ..sort((a, b) => a.key.kind.index.compareTo(b.key.kind.index));

  /// 화면 표시용 목록. 허브는 카메라 행이 대표하고 짝 사육장 행은 숨긴다.
  /// 저장·비교(expected members)는 원본 [items]/[members]를 쓴다.
  List<ManagementItem> get displayItems => items
      .where((i) => !(i.key.kind == ManagementKind.device && i.isPairedHub))
      .toList();
  List<ManagementItem> displayMembers(String groupId) =>
      displayItems.where((i) => i.groupId == groupId).toList()
        ..sort((a, b) => a.key.kind.index.compareTo(b.key.kind.index));
  List<ManagementItem> get displayUngrouped =>
      displayItems.where((i) => i.groupId == null).toList()
        ..sort((a, b) => a.key.kind.index.compareTo(b.key.kind.index));

  /// 허브 짝 행. 짝이 없으면 null.
  ManagementItem? pairOf(ManagementKey key) {
    final pairedId = item(key)?.pairedId;
    if (pairedId == null) return null;
    final ManagementKind? partnerKind = switch (key.kind) {
      ManagementKind.device => ManagementKind.camera,
      ManagementKind.camera => ManagementKind.device,
      ManagementKind.pet => null,
    };
    if (partnerKind == null) return null;
    return item(ManagementKey(kind: partnerKind, id: pairedId));
  }

  bool get canAddGroup =>
      displayUngrouped.isNotEmpty ||
      groups.any((g) => displayMembers(g.id).length >= 2);
  ManagementGroup? group(String? id) =>
      groups.where((g) => g.id == id).firstOrNull;
  ManagementItem? item(ManagementKey key) =>
      items.where((i) => i.key == key).firstOrNull;
  /// 이름 중복 검사 대상. [excluding]이 허브 행이면 짝 행 이름도 뺀다 — 허브
  /// 두 행은 같은 이름을 쓰고, 서버 트리거가 짝 이름을 함께 바꾼다.
  Iterable<String> deviceNames({ManagementKey? excluding}) {
    final partner = excluding == null ? null : pairOf(excluding)?.key;
    return items
        .where((i) =>
            i.key.kind != ManagementKind.pet &&
            i.key != excluding &&
            i.key != partner)
        .map((i) => i.name);
  }
}

/// Comparison contract: trim leading/trailing whitespace, otherwise exact
/// Unicode/case comparison, matching the existing pet form rule.
String? validateManagementName(String value, Iterable<String> existing) {
  final name = value.trim();
  if (name.isEmpty) return 'management_name_required';
  if (Characters(name).length > 10) return 'management_name_length';
  if (existing.any((other) => other.trim() == name)) {
    return 'management_name_duplicate';
  }
  return null;
}

String nextManagementName(String prefix, Iterable<String> existing) {
  final names = existing.map((n) => n.trim()).toSet();
  for (var number = 1;; number++) {
    final name = '$prefix $number';
    if (Characters(name).length > 10) {
      throw StateError('No numbered name within ten graphemes');
    }
    if (!names.contains(name)) return name;
  }
}

enum GroupEditorStep { name, members, review }

@immutable
class GroupEditDraft {
  GroupEditDraft(
      {this.groupId,
      required this.name,
      Set<ManagementKey> members = const {},
      Map<ManagementKey, String?> expectedGroups = const {},
      this.step = GroupEditorStep.name,
      this.saving = false,
      this.errorKey,
      this.nameErrorKey,
      this.savedGroupId,
      this.finished = false,
      this.useDefaultName = false})
      : members = Set.unmodifiable(members),
        expectedGroups = Map.unmodifiable(expectedGroups);

  /// 그룹의 원래 구성으로 draft를 연다. 허브 짝 한쪽만 그룹에 있고 짝이
  /// 그룹 밖이면(반쪽 상태) 빠진 짝을 보충해 두 키를 함께 저장하게 한다(비교
  /// 기준은 그룹 없음). 짝이 다른 그룹에 있으면 보충하지 않는다 — 그대로
  /// 저장만 해도 짝이 확인 없이 옮겨지기 때문이다(2026-12-03 리뷰). 그때
  /// 합치려면 사용자가 허브를 다시 골라 이동 확인을 거친다.
  factory GroupEditDraft.existing(
      ManagementGroup group, ManagementInventory inventory) {
    final current = inventory.members(group.id);
    final expected = <ManagementKey, String?>{
      for (final item in current) item.key: item.groupId
    };
    for (final item in current) {
      final partner = inventory.pairOf(item.key);
      if (partner != null &&
          partner.groupId == null &&
          !expected.containsKey(partner.key)) {
        expected[partner.key] = partner.groupId;
      }
    }
    return GroupEditDraft(
        groupId: group.id,
        name: group.name,
        members: expected.keys.toSet(),
        expectedGroups: expected,
        step: GroupEditorStep.review);
  }
  final String? groupId;
  final String name;
  final Set<ManagementKey> members;
  final Map<ManagementKey, String?> expectedGroups;
  final GroupEditorStep step;
  final bool saving;
  final String? errorKey;
  final String? nameErrorKey;
  final String? savedGroupId;
  final bool finished;
  final bool useDefaultName;

  /// 대표 행이나 허브 짝 중 하나라도 다른 그룹에 있으면 이동 확인이 필요하다.
  bool requiresMoveConfirmation(
      ManagementItem item, ManagementInventory inventory) {
    bool elsewhere(ManagementItem? i) =>
        i != null && i.groupId != null && i.groupId != groupId;
    return elsewhere(item) || elsewhere(inventory.pairOf(item.key));
  }

  /// 허브(카메라 행 + 사육장 행)는 두 키를 한 덩어리로 넣고 뺀다. 일반 행은
  /// 같은 종류를 바꿔치기하고, 그때 빠지는 키가 허브 짝이면 짝도 함께 뺀다.
  GroupEditDraft select(ManagementItem item, ManagementInventory inventory) {
    final next = {...members};
    final partner = inventory.pairOf(item.key);
    void removeWithPartner(bool Function(ManagementKey) test) {
      final removed = next.where(test).toList();
      for (final key in removed) {
        next.remove(key);
        final removedPartner = inventory.pairOf(key);
        if (removedPartner != null) next.remove(removedPartner.key);
      }
    }

    if (partner != null) {
      final pair = {item.key, partner.key};
      if (pair.any(next.contains)) {
        next.removeAll(pair);
      } else {
        removeWithPartner((m) =>
            m.kind == ManagementKind.device || m.kind == ManagementKind.camera);
        next.addAll(pair);
      }
      return copy(members: next, expectedGroups: {
        ...expectedGroups,
        item.key: item.groupId,
        partner.key: partner.groupId,
      });
    }
    final already = next.remove(item.key);
    if (!already) {
      removeWithPartner((m) => m.kind == item.key.kind);
      next.add(item.key);
    }
    return copy(
        members: next,
        expectedGroups: {...expectedGroups, item.key: item.groupId});
  }

  GroupEditDraft copy(
          {String? name,
          Set<ManagementKey>? members,
          Map<ManagementKey, String?>? expectedGroups,
          GroupEditorStep? step,
          bool? saving,
          String? errorKey,
          String? nameErrorKey,
          String? savedGroupId,
          bool? finished,
          bool? useDefaultName}) =>
      GroupEditDraft(
          groupId: groupId,
          name: name ?? this.name,
          members: members ?? this.members,
          expectedGroups: expectedGroups ?? this.expectedGroups,
          step: step ?? this.step,
          saving: saving ?? this.saving,
          errorKey: errorKey,
          nameErrorKey: nameErrorKey,
          savedGroupId: savedGroupId ?? this.savedGroupId,
          finished: finished ?? this.finished,
          useDefaultName: useDefaultName ?? this.useDefaultName);
}

/// LCD 문구가 따라야 할 이름의 주인. 그룹 안 사육장은 그룹 이름, 그룹 밖은
/// 홈에 보이는 항목 이름(허브면 카메라 행)이다(`EnclosureSet.homeLabel`).
/// 대기열에는 문구가 아니라 주인만 적고, 보낼 때 최신 이름을 읽는다.
@immutable
sealed class LcdNameOwner {
  const LcdNameOwner();

  /// `'group:<id>'` / `'device:<id>'` / `'camera:<id>'`.
  String encode();

  /// 모르는 접두사·빈 id면 null. id 안의 `:`는 그대로 둔다.
  static LcdNameOwner? decode(String value) {
    final colon = value.indexOf(':');
    if (colon <= 0) return null;
    final prefix = value.substring(0, colon);
    final id = value.substring(colon + 1);
    if (id.isEmpty) return null;
    return switch (prefix) {
      'group' => GroupOwner(id),
      'device' =>
        ItemOwner(ManagementKey(kind: ManagementKind.device, id: id)),
      'camera' =>
        ItemOwner(ManagementKey(kind: ManagementKind.camera, id: id)),
      _ => null,
    };
  }
}

final class GroupOwner extends LcdNameOwner {
  const GroupOwner(this.groupId);
  final String groupId;
  @override
  String encode() => 'group:$groupId';
  @override
  bool operator ==(Object other) =>
      other is GroupOwner && groupId == other.groupId;
  @override
  int get hashCode => Object.hash(GroupOwner, groupId);
}

/// [key]는 device·camera만 쓴다. [lcdNameOwnerOf]는 pet 키를 만들지 않고,
/// pet 키를 encode하면 `'pet:<id>'`가 되어 [LcdNameOwner.decode]가 null을 준다.
final class ItemOwner extends LcdNameOwner {
  const ItemOwner(this.key);
  final ManagementKey key;
  @override
  String encode() => '${key.kind.name}:${key.id}';
  @override
  bool operator ==(Object other) => other is ItemOwner && key == other.key;
  @override
  int get hashCode => Object.hash(ItemOwner, key);
}

/// 구성원 중 사육장 행 id(그룹당 최대 1대). 없으면 null.
String? lcdDeviceOf(Iterable<ManagementKey> members) => members
    .where((k) => k.kind == ManagementKind.device)
    .map((k) => k.id)
    .firstOrNull;

/// 이 항목의 이름을 바꿀 때 LCD를 맞출 사육장 행 id. 허브 카메라 행은 짝
/// 사육장 행이다(카메라 행 id로 `/lcd`를 부르면 404).
String? lcdDeviceForItem(ManagementItem item) => switch (item.key.kind) {
      ManagementKind.device => item.key.id,
      ManagementKind.camera when item.isPairedHub => item.pairedId,
      _ => null,
    };

/// 사육장 행 [deviceRowId]의 LCD가 따라야 할 이름 주인. 행이 없거나 그 행의
/// 그룹을 인벤토리에서 찾지 못하면 null(모름).
LcdNameOwner? lcdNameOwnerOf(ManagementInventory inv, String deviceRowId) {
  final key = ManagementKey(kind: ManagementKind.device, id: deviceRowId);
  final row = inv.item(key);
  if (row == null) return null;
  final groupId = row.groupId;
  if (groupId != null) {
    return inv.group(groupId) == null ? null : GroupOwner(groupId);
  }
  final camera = inv.pairOf(key);
  return ItemOwner(camera?.key ?? key);
}

/// 주인의 현재 이름. 인벤토리에 없으면 null.
String? ownerName(ManagementInventory inv, LcdNameOwner owner) =>
    switch (owner) {
      GroupOwner(:final groupId) => inv.group(groupId)?.name,
      ItemOwner(:final key) => inv.item(key)?.name,
    };

/// 그룹 저장이 LCD 문구를 바꾸는지. 사육장 키가 없으면 항상 false.
/// 새 그룹은 사육장 키가 있으면 true. 기존 그룹은 이름이 바뀌었거나(trim
/// 비교) 사육장 키가 새로 들어오면 true. 카메라·도마뱀만 바뀌면 false.
bool lcdNameChanges(GroupEditDraft draft, ManagementInventory inventory) {
  final devices =
      draft.members.where((k) => k.kind == ManagementKind.device).toList();
  if (devices.isEmpty) return false;
  final groupId = draft.groupId;
  if (groupId == null) return true;
  final original = inventory.group(groupId)?.name;
  final renamed = original == null || original.trim() != draft.name.trim();
  if (renamed) return true;
  return devices.any((k) => inventory.item(k)?.groupId != groupId);
}

@immutable
class DeviceEditDraft {
  const DeviceEditDraft(
      {required this.name,
      this.saving = false,
      this.errorKey,
      this.nameErrorKey,
      this.finished = false});
  final String name;
  final bool saving;
  final String? errorKey;
  final String? nameErrorKey;
  final bool finished;
}
