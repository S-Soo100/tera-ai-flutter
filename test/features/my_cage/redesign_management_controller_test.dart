import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:vivanaut/features/my_cage/data/redesign_group_repository.dart';
import 'package:vivanaut/features/my_cage/domain/redesign_management.dart';
import 'package:vivanaut/features/my_cage/presentation/device_management_controller.dart';

import '../../helpers/fake_lcd_name_sync.dart';

void main() {
  test('delete failure preserves members and retries the same atomic request',
      () async {
    final requests = <String>[];
    final controller = GroupEditorController(
        RedesignGroupRepository(
            loadRows: (_) async => [],
            rpc: (name, params) async {
              expect(name, 'redesign_delete_group_v1');
              requests.add(params['p_request_id']! as String);
              if (requests.length == 1) {
                throw const ManagementFailure('management_server_unsupported');
              }
              return {'group_id': 'g', 'deleted': true};
            }),
        GroupEditDraft(
            groupId: 'g',
            name: 'saved',
            members: {
              const ManagementKey(kind: ManagementKind.camera, id: 'c'),
              const ManagementKey(kind: ManagementKind.pet, id: 'p'),
            },
            step: GroupEditorStep.review),
        lcdSync: FakeLcdNameSync());
    addTearDown(controller.dispose);
    expect(await controller.deleteGroup(), false);
    expect(controller.state.members.length, 2);
    expect(controller.state.name, 'saved');
    expect(controller.state.finished, false);
    expect(controller.state.errorKey, 'management_server_unsupported');
    expect(await controller.deleteGroup(), true);
    expect(controller.state.finished, true);
    expect(requests[0], requests[1]);
    expect(await controller.deleteGroup(), false);
    expect(requests.length, 2);
  });

  test('failed group save preserves the name, selected items and review step',
      () async {
    final member = const ManagementItem(
        key: ManagementKey(kind: ManagementKind.camera, id: 'c'), name: 'Cam');
    final inventory = ManagementInventory(groups: [], items: [member]);
    final controller = GroupEditorController(
        RedesignGroupRepository(
            loadRows: (_) async => [],
            rpc: (_, __) async =>
                throw const ManagementFailure('management_server_unsupported')),
        GroupEditDraft(name: '환경')
            .select(member, inventory)
            .copy(step: GroupEditorStep.review),
        lcdSync: FakeLcdNameSync());
    addTearDown(controller.dispose);
    expect(await controller.save(inventory), isFalse);
    expect(controller.state.name, '환경');
    expect(controller.state.members.single.id, 'c');
    expect(controller.state.step, GroupEditorStep.review);
    expect(controller.state.errorKey, 'management_server_unsupported');
    expect(controller.state.saving, isFalse);
  });
  test('no member and duplicate device name never send a write', () async {
    var calls = 0;
    final repo = RedesignGroupRepository(
        loadRows: (_) async => [],
        rpc: (_, __) async {
          calls++;
          return null;
        });
    final inventory = ManagementInventory(groups: [], items: [
      const ManagementItem(
          key: ManagementKey(kind: ManagementKind.device, id: 'd'),
          name: 'taken'),
      const ManagementItem(
          key: ManagementKey(kind: ManagementKind.camera, id: 'c'),
          name: 'camera'),
    ]);
    final group = GroupEditorController(repo, GroupEditDraft(name: 'new'),
        lcdSync: FakeLcdNameSync());
    final device = DeviceEditorController(repo, inventory.items.last,
        lcdSync: FakeLcdNameSync());
    addTearDown(group.dispose);
    addTearDown(device.dispose);
    expect(await group.save(inventory), isFalse);
    device.renameDraft('taken');
    expect(await device.save(inventory), isFalse);
    expect(device.state.nameErrorKey, 'management_name_duplicate');
    expect(calls, 0);
  });
  group('hub pair save', () {
    final inventory = ManagementInventory(groups: const [
      ManagementGroup(id: 'g', name: '허브 그룹')
    ], items: const [
      ManagementItem(
          key: ManagementKey(kind: ManagementKind.device, id: 'd1'),
          name: '허브 1',
          groupId: 'g',
          pairedId: 'c1'),
      ManagementItem(
          key: ManagementKey(kind: ManagementKind.camera, id: 'c1'),
          name: '허브 1',
          groupId: 'g',
          pairedId: 'd1'),
      ManagementItem(
          key: ManagementKey(kind: ManagementKind.camera, id: 'c2'),
          name: '카메라 2'),
    ]);

    test('existing hub group resends both keys', () async {
      final calls = <Map<String, Object?>>[];
      final controller = GroupEditorController(
          RedesignGroupRepository(
              loadRows: (_) async => [],
              rpc: (name, params) async {
                expect(name, 'redesign_save_group_v1');
                calls.add(params);
                return {'group_id': 'g'};
              }),
          GroupEditDraft.existing(inventory.group('g')!, inventory),
          lcdSync: FakeLcdNameSync());
      addTearDown(controller.dispose);
      expect(await controller.save(inventory), isTrue);
      expect(calls, hasLength(1));
      expect(calls.single['p_device_id'], 'd1');
      expect(calls.single['p_camera_id'], 'c1');
      expect(calls.single['p_expected_members'], hasLength(2));
    });

    test('hub plus extra camera rejected locally', () async {
      var calls = 0;
      final controller = GroupEditorController(
          RedesignGroupRepository(
              loadRows: (_) async => [],
              rpc: (_, __) async {
                calls++;
                return {'group_id': 'g'};
              }),
          GroupEditDraft(groupId: 'g', name: '허브 그룹', members: {
            const ManagementKey(kind: ManagementKind.device, id: 'd1'),
            const ManagementKey(kind: ManagementKind.camera, id: 'c1'),
            const ManagementKey(kind: ManagementKind.camera, id: 'c2'),
          }),
          lcdSync: FakeLcdNameSync());
      addTearDown(controller.dispose);
      expect(await controller.save(inventory), isFalse);
      expect(controller.state.errorKey, 'management_one_per_kind');
      expect(calls, 0);
    });
  });
  group('hub device editor', () {
    // 허브 짝 이름이 서버 트리거 전이라 잠깐 달라진 상태(사육장 행 '허브 사육장').
    final inventory = ManagementInventory(groups: const [
      ManagementGroup(id: 'g', name: '허브 그룹')
    ], items: const [
      ManagementItem(
          key: ManagementKey(kind: ManagementKind.device, id: 'd1'),
          name: '허브 사육장',
          groupId: 'g',
          pairedId: 'c1'),
      ManagementItem(
          key: ManagementKey(kind: ManagementKind.camera, id: 'c1'),
          name: '허브 카메라',
          groupId: 'g',
          pairedId: 'd1'),
      ManagementItem(
          key: ManagementKey(kind: ManagementKind.camera, id: 'c2'),
          name: '카메라 2'),
    ]);
    ManagementItem item(ManagementKind kind, String id) =>
        inventory.item(ManagementKey(kind: kind, id: id))!;

    test('rename hub ignores partner name', () async {
      final calls = <(String, Map<String, Object?>)>[];
      final controller = DeviceEditorController(
          RedesignGroupRepository(
              loadRows: (_) async => [],
              rpc: (name, params) async {
                calls.add((name, params));
                return {'id': params['p_item_id']};
              }),
          item(ManagementKind.camera, 'c1'),
          lcdSync: FakeLcdNameSync());
      addTearDown(controller.dispose);
      controller.renameDraft('허브 사육장');
      expect(await controller.save(inventory), isTrue);
      expect(controller.state.nameErrorKey, isNull);
      expect(calls, hasLength(1));
      expect(calls.single.$1, 'redesign_rename_item_v1');
      expect(calls.single.$2['p_kind'], 'camera');
      expect(calls.single.$2['p_item_id'], 'c1');
    });

    test('plain camera still rejects another device name', () async {
      var calls = 0;
      final controller = DeviceEditorController(
          RedesignGroupRepository(
              loadRows: (_) async => [],
              rpc: (_, __) async {
                calls++;
                return null;
              }),
          item(ManagementKind.camera, 'c2'),
          lcdSync: FakeLcdNameSync());
      addTearDown(controller.dispose);
      controller.renameDraft('허브 사육장');
      expect(await controller.save(inventory), isFalse);
      expect(controller.state.nameErrorKey, 'management_name_duplicate');
      expect(calls, 0);
    });

    test('hub remove from group and unlink touch the camera row once',
        () async {
      final rpcCalls = <(String, Map<String, Object?>)>[];
      final unlinks = <(ManagementKind, String)>[];
      final controller = DeviceEditorController(
          RedesignGroupRepository(
              loadRows: (_) async => [],
              rpc: (name, params) async {
                rpcCalls.add((name, params));
                return {'removed': true};
              },
              unlink: (kind, id, _) async => unlinks.add((kind, id))),
          item(ManagementKind.camera, 'c1'),
          lcdSync: FakeLcdNameSync());
      addTearDown(controller.dispose);
      expect(await controller.removeFromGroup('g'), isTrue);
      expect(rpcCalls, hasLength(1));
      expect(rpcCalls.single.$1, 'redesign_remove_group_member_v1');
      expect(rpcCalls.single.$2['p_kind'], 'camera');
      expect(rpcCalls.single.$2['p_item_id'], 'c1');
      expect(await controller.unlink(), isTrue);
      expect(unlinks, [(ManagementKind.camera, 'c1')]);
    });
  });

  group('lcd name sync', () {
    const device = ManagementKey(kind: ManagementKind.device, id: 'd1');
    const camera = ManagementKey(kind: ManagementKind.camera, id: 'c1');

    RedesignGroupRepository saving(List<(String, Map<String, Object?>)> calls,
            {Object? result}) =>
        RedesignGroupRepository(
            loadRows: (_) async => [],
            rpc: (name, params) async {
              calls.add((name, params));
              return result;
            });

    test('group rename saves then queues', () async {
      final inventory = ManagementInventory(groups: const [
        ManagementGroup(id: 'g', name: '1번 사육장')
      ], items: const [
        ManagementItem(key: device, name: '사육 모듈', groupId: 'g'),
      ]);
      final calls = <(String, Map<String, Object?>)>[];
      final sync = FakeLcdNameSync();
      final controller = GroupEditorController(
          saving(calls, result: {'group_id': 'g'}),
          GroupEditDraft.existing(inventory.group('g')!, inventory),
          lcdSync: sync);
      addTearDown(controller.dispose);
      controller.name('누구네 집');
      expect(await controller.save(inventory), isTrue);
      expect(calls.single.$1, 'redesign_save_group_v1');
      expect(calls.single.$2['p_name'], '누구네 집');
      expect(sync.requests, [('d1', const GroupOwner('g'))]);
      expect(controller.state.savedGroupId, 'g');
      expect(controller.state.finished, isTrue);
    });

    test('hub group rename queues device row', () async {
      final inventory = ManagementInventory(groups: const [
        ManagementGroup(id: 'g', name: '허브 그룹')
      ], items: const [
        ManagementItem(
            key: device, name: '허브 1', groupId: 'g', pairedId: 'c1'),
        ManagementItem(
            key: camera, name: '허브 1', groupId: 'g', pairedId: 'd1'),
      ]);
      final calls = <(String, Map<String, Object?>)>[];
      final sync = FakeLcdNameSync();
      final controller = GroupEditorController(
          saving(calls, result: {'group_id': 'g'}),
          GroupEditDraft.existing(inventory.group('g')!, inventory),
          lcdSync: sync);
      addTearDown(controller.dispose);
      controller.name('새 허브');
      expect(await controller.save(inventory), isTrue);
      // 카메라 행 id(c1)로 /lcd를 부르면 404 — 사육장 행으로 보낸다.
      expect(sync.requests, [('d1', const GroupOwner('g'))]);
    });

    test('save failure does not queue', () async {
      final inventory = ManagementInventory(groups: const [
        ManagementGroup(id: 'g', name: '1번 사육장')
      ], items: const [
        ManagementItem(key: device, name: '사육 모듈', groupId: 'g'),
      ]);
      final sync = FakeLcdNameSync();
      final controller = GroupEditorController(
          RedesignGroupRepository(
              loadRows: (_) async => [],
              rpc: (_, __) async => throw const ManagementFailure(
                  'management_server_unsupported')),
          GroupEditDraft.existing(inventory.group('g')!, inventory),
          lcdSync: sync);
      addTearDown(controller.dispose);
      controller.name('누구네 집');
      expect(await controller.save(inventory), isFalse);
      expect(controller.state.errorKey, 'management_server_unsupported');
      expect(sync.requests, isEmpty);
    });

    test('group save still queues after the editor is gone', () async {
      final inventory = ManagementInventory(groups: const [
        ManagementGroup(id: 'g', name: '1번 사육장')
      ], items: const [
        ManagementItem(key: device, name: '사육 모듈', groupId: 'g'),
      ]);
      final reply = Completer<Object?>();
      final sync = FakeLcdNameSync();
      final controller = GroupEditorController(
          RedesignGroupRepository(
              loadRows: (_) async => [], rpc: (_, __) => reply.future),
          GroupEditDraft.existing(inventory.group('g')!, inventory),
          lcdSync: sync);
      controller.name('누구네 집');
      final saved = controller.save(inventory);
      controller.dispose();
      reply.complete({'group_id': 'g'});
      expect(await saved, isFalse);
      expect(sync.requests, [('d1', const GroupOwner('g'))]);
    });

    test('ungrouped hub rename queues paired device with camera owner',
        () async {
      final inventory = ManagementInventory(groups: const [], items: const [
        ManagementItem(key: device, name: '허브 1', pairedId: 'c1'),
        ManagementItem(key: camera, name: '허브 1', pairedId: 'd1'),
      ]);
      final calls = <(String, Map<String, Object?>)>[];
      final sync = FakeLcdNameSync();
      final controller = DeviceEditorController(
          saving(calls, result: {'id': 'c1'}), inventory.item(camera)!,
          lcdSync: sync);
      addTearDown(controller.dispose);
      // 이름이 그대로면 rename도 요청도 없다.
      expect(await controller.save(inventory), isTrue);
      expect(calls, isEmpty);
      expect(sync.requests, isEmpty);
      controller.renameDraft('거실 허브');
      expect(await controller.save(inventory), isTrue);
      expect(calls.single.$2['p_kind'], 'camera');
      expect(calls.single.$2['p_item_id'], 'c1');
      expect(sync.requests, [('d1', const ItemOwner(camera))]);
    });

    test('grouped device rename does not queue', () async {
      final inventory = ManagementInventory(groups: const [
        ManagementGroup(id: 'g', name: '1번 사육장')
      ], items: const [
        ManagementItem(key: device, name: '사육 모듈', groupId: 'g'),
      ]);
      final calls = <(String, Map<String, Object?>)>[];
      final sync = FakeLcdNameSync();
      final controller = DeviceEditorController(
          saving(calls, result: {'id': 'd1'}), inventory.item(device)!,
          lcdSync: sync);
      addTearDown(controller.dispose);
      controller.renameDraft('새 모듈');
      expect(await controller.save(inventory), isTrue);
      expect(calls, hasLength(1));
      expect(sync.requests, isEmpty);
    });

    test('new group without device does not queue', () async {
      final inventory = ManagementInventory(groups: const [], items: const [
        ManagementItem(key: camera, name: '카메라 1'),
      ]);
      final calls = <(String, Map<String, Object?>)>[];
      final sync = FakeLcdNameSync();
      final controller = GroupEditorController(
          saving(calls, result: {'group_id': 'new-g'}),
          GroupEditDraft(useDefaultName: true, name: '사육장 1')
              .select(inventory.item(camera)!, inventory),
          lcdSync: sync);
      addTearDown(controller.dispose);
      expect(await controller.save(inventory), isTrue);
      expect(calls.single.$2['p_name'], isNull);
      expect(sync.requests, isEmpty);
    });

    test('remove from group does not queue', () async {
      final inventory = ManagementInventory(groups: const [
        ManagementGroup(id: 'g', name: '1번 사육장')
      ], items: const [
        ManagementItem(key: device, name: '사육 모듈', groupId: 'g'),
      ]);
      final calls = <(String, Map<String, Object?>)>[];
      final sync = FakeLcdNameSync();
      final controller = DeviceEditorController(
          saving(calls, result: {'removed': true}), inventory.item(device)!,
          lcdSync: sync);
      addTearDown(controller.dispose);
      expect(await controller.removeFromGroup('g'), isTrue);
      expect(calls.single.$1, 'redesign_remove_group_member_v1');
      expect(sync.requests, isEmpty);
    });
  });
}
