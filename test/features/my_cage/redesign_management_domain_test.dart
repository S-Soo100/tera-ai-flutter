import 'package:flutter_test/flutter_test.dart';
import 'package:vivanaut/features/my_cage/domain/redesign_management.dart';

ManagementItem item(String id, ManagementKind kind,
        {String? group, String? name, String? paired}) =>
    ManagementItem(
        key: ManagementKey(kind: kind, id: id),
        name: name ?? id,
        groupId: group,
        pairedId: paired);
void main() {
  test(
      'name limit counts graphemes including emoji and spaces, not UTF16 units',
      () {
    expect(validateManagementName('👨‍👩‍👧‍👦' * 10, const []), isNull);
    expect(
        validateManagementName('가' * 11, const []), 'management_name_length');
    expect(validateManagementName(' 카메라 1 ', ['카메라 1']),
        'management_name_duplicate');
    expect(validateManagementName('   ', const []), 'management_name_required');
  });
  test(
      'new defaults start at one, skip collisions without renaming existing names',
      () {
    expect(nextManagementName('사육장', []), '사육장 1');
    expect(nextManagementName('카메라', ['카메라', '카메라 1', '카메라 3']), '카메라 2');
    expect(nextManagementName('사육 환경', ['사육 환경 1']), '사육 환경 2');
  });
  test(
      'ungrouped items order cage camera pet and add group uses total composition',
      () {
    final items = [
      item('p', ManagementKind.pet),
      item('c', ManagementKind.camera),
      item('d', ManagementKind.device)
    ];
    final inventory = ManagementInventory(groups: const [], items: items);
    expect(inventory.ungrouped.map((i) => i.key.id), ['d', 'c', 'p']);
    expect(inventory.canAddGroup, isTrue);
    expect(
        ManagementInventory(
            groups: [const ManagementGroup(id: 'g', name: 'saved')],
            items: [item('p', ManagementKind.pet, group: 'g')]).canAddGroup,
        isFalse);
    expect(
        ManagementInventory(groups: [
          const ManagementGroup(id: 'g', name: 'saved')
        ], items: [
          item('p', ManagementKind.pet, group: 'g'),
          item('c', ManagementKind.camera, group: 'g')
        ]).canAddGroup,
        isTrue);
  });
  test('one item alone is valid and replacing same kind never permits two', () {
    final inventory = ManagementInventory(groups: const [], items: [
      item('a', ManagementKind.camera),
      item('b', ManagementKind.camera),
    ]);
    var draft = GroupEditDraft(name: 'one');
    draft = draft.select(item('a', ManagementKind.camera), inventory);
    expect(draft.members.length, 1);
    draft = draft.select(item('b', ManagementKind.camera), inventory);
    expect(draft.members.single.id, 'b');
    draft = draft.select(item('b', ManagementKind.camera), inventory);
    expect(draft.members, isEmpty);
  });
  test(
      'moving group uses original membership for compare and swap, not display name',
      () {
    final member = item('p', ManagementKind.pet, group: 'old');
    final inventory = ManagementInventory(groups: const [], items: [member]);
    final draft = GroupEditDraft(name: 'new').select(member, inventory);
    expect(draft.expectedGroups[member.key], 'old');
    expect(draft.requiresMoveConfirmation(member, inventory), isTrue);
  });
  group('hub pair display', () {
    const d1 = ManagementKey(kind: ManagementKind.device, id: 'd1');
    const c1 = ManagementKey(kind: ManagementKind.camera, id: 'c1');
    test('pairOf finds partner both ways and hub device is hidden from display',
        () {
      final inventory = ManagementInventory(groups: const [], items: [
        item('d1', ManagementKind.device, paired: 'c1'),
        item('c1', ManagementKind.camera, paired: 'd1'),
        item('d2', ManagementKind.device),
        item('p', ManagementKind.pet),
      ]);
      expect(inventory.pairOf(c1)?.key, d1);
      expect(inventory.pairOf(d1)?.key, c1);
      expect(
          inventory
              .pairOf(const ManagementKey(kind: ManagementKind.device, id: 'd2')),
          isNull);
      expect(inventory.item(c1)!.isPairedHub, isTrue);
      expect(inventory.displayUngrouped.map((i) => i.key.id), ['d2', 'c1', 'p']);
      expect(inventory.displayItems.map((i) => i.key.id),
          isNot(contains('d1')));
      // 원본 목록은 그대로다.
      expect(inventory.ungrouped.map((i) => i.key.id), ['d1', 'd2', 'c1', 'p']);
    });
    test('split pair keeps camera in its group display and device in raw members',
        () {
      final inventory = ManagementInventory(groups: const [
        ManagementGroup(id: 'g1', name: 'one'),
        ManagementGroup(id: 'g2', name: 'two'),
      ], items: [
        item('d1', ManagementKind.device, group: 'g1', paired: 'c1'),
        item('c1', ManagementKind.camera, group: 'g2', paired: 'd1'),
      ]);
      expect(inventory.displayMembers('g2').map((i) => i.key), [c1]);
      expect(inventory.displayMembers('g1'), isEmpty);
      expect(inventory.members('g1').map((i) => i.key), [d1]);
    });
    test('hub-only group with nothing ungrouped cannot add a group', () {
      final inventory = ManagementInventory(groups: const [
        ManagementGroup(id: 'g', name: 'hub')
      ], items: [
        item('d1', ManagementKind.device, group: 'g', paired: 'c1'),
        item('c1', ManagementKind.camera, group: 'g', paired: 'd1'),
      ]);
      expect(inventory.members('g').length, 2);
      expect(inventory.canAddGroup, isFalse);
    });
    test('deviceNames excluding a hub row also drops its partner', () {
      final inventory = ManagementInventory(groups: const [], items: [
        item('d1', ManagementKind.device, name: 'hub d', paired: 'c1'),
        item('c1', ManagementKind.camera, name: 'hub c', paired: 'd1'),
        item('c2', ManagementKind.camera, name: 'cam'),
        item('p', ManagementKind.pet, name: 'pet'),
      ]);
      expect(inventory.deviceNames(excluding: c1), ['cam']);
      expect(inventory.deviceNames(excluding: d1), ['cam']);
      expect(
          inventory.deviceNames(
              excluding:
                  const ManagementKey(kind: ManagementKind.camera, id: 'c2')),
          ['hub d', 'hub c']);
      expect(inventory.deviceNames(), ['hub d', 'hub c', 'cam']);
    });
  });
  group('hub pair group edit', () {
    const d1 = ManagementKey(kind: ManagementKind.device, id: 'd1');
    const c1 = ManagementKey(kind: ManagementKind.camera, id: 'c1');
    const d2 = ManagementKey(kind: ManagementKind.device, id: 'd2');
    const c2 = ManagementKey(kind: ManagementKind.camera, id: 'c2');
    const p = ManagementKey(kind: ManagementKind.pet, id: 'p');
    ManagementInventory inventoryOf(
            {String? hubDevice, String? hubCamera, String? nano}) =>
        ManagementInventory(groups: const [
          ManagementGroup(id: 'g', name: 'g'),
          ManagementGroup(id: 'g2', name: 'g2'),
        ], items: [
          item('d1', ManagementKind.device, group: hubDevice, paired: 'c1'),
          item('d2', ManagementKind.device, group: nano),
          item('c1', ManagementKind.camera, group: hubCamera, paired: 'd1'),
          item('c2', ManagementKind.camera, group: nano),
          item('p', ManagementKind.pet, group: nano),
        ]);

    test('select hub adds both keys', () {
      final inventory = inventoryOf();
      final draft =
          GroupEditDraft(name: 'new').select(inventory.item(c1)!, inventory);
      expect(draft.members, {d1, c1});
      expect(draft.expectedGroups, {d1: null, c1: null});
      // 사육장 행으로 눌러도 같다.
      final viaDevice =
          GroupEditDraft(name: 'new').select(inventory.item(d1)!, inventory);
      expect(viaDevice.members, {d1, c1});
    });

    test('select hub replaces nano device and camera', () {
      final inventory = inventoryOf(nano: 'g');
      final draft = GroupEditDraft.existing(inventory.group('g')!, inventory)
          .select(inventory.item(c1)!, inventory);
      expect(draft.members, {d1, c1, p});
      expect(draft.expectedGroups[d1], isNull);
      expect(draft.expectedGroups[c1], isNull);
      // 비교 기준은 원래 구성 그대로 남는다.
      expect(draft.expectedGroups[d2], 'g');
      expect(draft.expectedGroups[c2], 'g');
    });

    test('select nano device replaces hub', () {
      final inventory = inventoryOf(hubDevice: 'g', hubCamera: 'g');
      final draft = GroupEditDraft.existing(inventory.group('g')!, inventory)
          .select(inventory.item(d2)!, inventory);
      expect(draft.members, {d2});
      // 일반 카메라를 골라도 허브 짝이 함께 빠진다.
      final viaCamera =
          GroupEditDraft.existing(inventory.group('g')!, inventory)
              .select(inventory.item(c2)!, inventory);
      expect(viaCamera.members, {c2});
    });

    test('half selected hub tap removes both', () {
      final inventory = inventoryOf();
      final onlyDevice = GroupEditDraft(name: 'new', members: {d1});
      expect(
          onlyDevice.select(inventory.item(c1)!, inventory).members, isEmpty);
      final onlyCamera = GroupEditDraft(name: 'new', members: {c1, p});
      expect(onlyCamera.select(inventory.item(c1)!, inventory).members, {p});
    });

    test('existing supplements missing partner', () {
      final inventory = inventoryOf(hubCamera: 'g');
      final draft = GroupEditDraft.existing(inventory.group('g')!, inventory);
      expect(draft.members, {c1, d1});
      expect(draft.expectedGroups.containsKey(d1), isTrue);
      expect(draft.expectedGroups[d1], isNull);
      expect(draft.expectedGroups[c1], 'g');
    });

    // 리뷰(2026-12-03): 다른 그룹에 있는 짝은 끌어오지 않는다 — 그대로
    // 저장만 해도 짝이 확인 없이 옮겨졌다.
    test('existing leaves partner in other group alone', () {
      final inventory = inventoryOf(hubCamera: 'g', hubDevice: 'g2');
      final draft = GroupEditDraft.existing(inventory.group('g')!, inventory);
      expect(draft.members, {c1});
      expect(draft.expectedGroups.containsKey(d1), isFalse);
    });

    test('move confirmation when partner in other group', () {
      final inventory = inventoryOf(hubDevice: 'g2');
      final draft = GroupEditDraft(groupId: 'g', name: 'g');
      expect(draft.requiresMoveConfirmation(inventory.item(c1)!, inventory),
          isTrue);
      expect(
          draft.requiresMoveConfirmation(
              inventoryOf().item(c1)!, inventoryOf()),
          isFalse);
      final same = inventoryOf(hubDevice: 'g', hubCamera: 'g');
      expect(draft.requiresMoveConfirmation(same.item(c1)!, same), isFalse);
    });
  });
  group('lcd name owner', () {
    const d1 = ManagementKey(kind: ManagementKind.device, id: 'd1');
    const c1 = ManagementKey(kind: ManagementKind.camera, id: 'c1');
    const d2 = ManagementKey(kind: ManagementKind.device, id: 'd2');
    const c2 = ManagementKey(kind: ManagementKind.camera, id: 'c2');
    const p = ManagementKey(kind: ManagementKind.pet, id: 'p');
    // 허브는 카메라 행 c1 과 사육장 행 d1 이 서로를 pairedId 로 가리킨다.
    ManagementInventory inventoryOf(
            {String? hub, String? nanoDevice, String? nanoCamera}) =>
        ManagementInventory(groups: const [
          ManagementGroup(id: 'g', name: '1번 사육장'),
          ManagementGroup(id: 'g2', name: '2번 사육장'),
        ], items: [
          item('d1', ManagementKind.device,
              group: hub, name: '허브', paired: 'c1'),
          item('c1', ManagementKind.camera,
              group: hub, name: '허브', paired: 'd1'),
          item('d2', ManagementKind.device, group: nanoDevice, name: '나노'),
          item('c2', ManagementKind.camera, group: nanoCamera, name: '카메라'),
          item('p', ManagementKind.pet, group: nanoDevice, name: '게코'),
        ]);

    test('hub group member resolves device row', () {
      final inventory = inventoryOf(hub: 'g');
      expect(lcdDeviceOf(inventory.members('g').map((i) => i.key)), 'd1');
      // 허브 카메라 행은 짝 사육장 행을, 사육장 행은 자기 id를 LCD 대상으로 준다.
      expect(lcdDeviceForItem(inventory.item(c1)!), 'd1');
      expect(lcdDeviceForItem(inventory.item(d1)!), 'd1');
      expect(lcdDeviceForItem(inventory.item(d2)!), 'd2');
      expect(lcdDeviceForItem(inventory.item(c2)!), isNull);
      expect(lcdDeviceForItem(inventory.item(p)!), isNull);
      expect(lcdNameOwnerOf(inventory, 'd1'), const GroupOwner('g'));
    });

    test('camera-only group has no lcd device', () {
      final inventory = inventoryOf(nanoCamera: 'g');
      expect(lcdDeviceOf(inventory.members('g').map((i) => i.key)), isNull);
      expect(lcdDeviceOf(const [c2, p]), isNull);
      expect(lcdDeviceOf(const []), isNull);
    });

    test('grouped device owner is group', () {
      final inventory = inventoryOf(nanoDevice: 'g2');
      const owner = GroupOwner('g2');
      expect(lcdNameOwnerOf(inventory, 'd2'), owner);
      expect(ownerName(inventory, owner), '2번 사육장');
      // 그룹 밖 사육장은 자기 행이 주인이다.
      final ungrouped = inventoryOf();
      expect(lcdNameOwnerOf(ungrouped, 'd2'), const ItemOwner(d2));
      expect(ownerName(ungrouped, const ItemOwner(d2)), '나노');
      // 인벤토리에 없는 행·그룹은 모른다.
      expect(lcdNameOwnerOf(inventory, 'missing'), isNull);
      expect(ownerName(inventory, const GroupOwner('missing')), isNull);
    });

    test('ungrouped hub owner is camera row', () {
      final inventory = inventoryOf();
      const owner = ItemOwner(c1);
      expect(lcdNameOwnerOf(inventory, 'd1'), owner);
      expect(ownerName(inventory, owner), '허브');
    });

    test('owner encode decode round trip', () {
      const owners = <LcdNameOwner>[
        GroupOwner('g'),
        ItemOwner(d1),
        ItemOwner(c1),
      ];
      expect(owners.map((o) => o.encode()),
          ['group:g', 'device:d1', 'camera:c1']);
      for (final owner in owners) {
        expect(LcdNameOwner.decode(owner.encode()), owner);
      }
      expect(const GroupOwner('g').hashCode, const GroupOwner('g').hashCode);
      expect(const GroupOwner('g') == const GroupOwner('g2'), isFalse);
      expect(const ItemOwner(d1) == const ItemOwner(d2), isFalse);
      // id 안의 ':'는 그대로 둔다.
      expect(LcdNameOwner.decode('group:a:b'), const GroupOwner('a:b'));
      expect(LcdNameOwner.decode('pet:p'), isNull);
      expect(LcdNameOwner.decode('unknown:x'), isNull);
      expect(LcdNameOwner.decode('group:'), isNull);
      expect(LcdNameOwner.decode('group'), isNull);
      expect(LcdNameOwner.decode(''), isNull);
    });

    test('adding device to existing group changes lcd', () {
      final inventory = inventoryOf(nanoCamera: 'g');
      final draft = GroupEditDraft.existing(inventory.group('g')!, inventory)
          .select(inventory.item(d2)!, inventory);
      expect(lcdNameChanges(draft, inventory), isTrue);
      // 허브 합류도 사육장 행이 새로 들어온다.
      final viaHub = GroupEditDraft.existing(inventory.group('g')!, inventory)
          .select(inventory.item(c1)!, inventory);
      expect(lcdNameChanges(viaHub, inventory), isTrue);
      // 새 그룹은 사육장 키가 있으면 바뀐다.
      final created = GroupEditDraft(name: '새 그룹')
          .select(inventory.item(d2)!, inventory);
      expect(lcdNameChanges(created, inventory), isTrue);
    });

    test('adding camera only does not change lcd', () {
      final inventory = inventoryOf(nanoDevice: 'g');
      final draft = GroupEditDraft.existing(inventory.group('g')!, inventory)
          .select(inventory.item(c2)!, inventory);
      expect(draft.members.contains(c2), isTrue);
      expect(lcdNameChanges(draft, inventory), isFalse);
      // 사육장 키가 없으면 이름을 바꿔도, 새 그룹이어도 바뀌지 않는다.
      final cameraOnly = inventoryOf(nanoCamera: 'g');
      final renamed =
          GroupEditDraft.existing(cameraOnly.group('g')!, cameraOnly)
              .copy(name: '새 이름');
      expect(lcdNameChanges(renamed, cameraOnly), isFalse);
      final created = GroupEditDraft(name: '새 그룹')
          .select(cameraOnly.item(c2)!, cameraOnly);
      expect(lcdNameChanges(created, cameraOnly), isFalse);
    });

    test('unchanged group does not change lcd', () {
      final inventory = inventoryOf(nanoDevice: 'g');
      final draft = GroupEditDraft.existing(inventory.group('g')!, inventory);
      expect(lcdNameChanges(draft, inventory), isFalse);
      // 앞뒤 공백만 다르면 같은 이름이다.
      expect(lcdNameChanges(draft.copy(name: ' 1번 사육장 '), inventory),
          isFalse);
      // 이름을 바꾸면 바뀐다.
      expect(lcdNameChanges(draft.copy(name: '누구네 집'), inventory), isTrue);
    });
  });
}
