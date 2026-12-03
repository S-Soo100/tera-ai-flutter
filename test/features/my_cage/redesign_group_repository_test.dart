import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:vivanaut/core/network/terra_rest_client.dart';
import 'package:vivanaut/features/my_cage/data/redesign_group_repository.dart';
import 'package:vivanaut/features/my_cage/domain/redesign_management.dart';

void main() {
  test('group deletion uses one atomic RPC and rejects missing server support',
      () async {
    var calls = 0;
    final repo = RedesignGroupRepository(
        loadRows: (_) async => [],
        rpc: (name, params) async {
          calls++;
          expect(name, 'redesign_delete_group_v1');
          expect(params, {'p_group_id': 'g', 'p_request_id': 'request'});
          return {'group_id': 'g', 'deleted': true};
        });
    await repo.deleteGroup('g', requestId: 'request');
    expect(calls, 1);
    final unavailable = RedesignGroupRepository(
        loadRows: (_) async => [],
        rpc: (_, __) async {
          throw const PostgrestException(
              message: 'missing function', code: 'PGRST202');
        });
    await expectLater(
        unavailable.deleteGroup('g', requestId: 'request'),
        throwsA(isA<ManagementFailure>()
            .having((e) => e.key, 'key', 'management_server_unsupported')));
  });
  test(
      'inventory preserves existing names, standalone pets and actual identifiers',
      () async {
    final repo = RedesignGroupRepository(
        loadRows: (table) async => switch (table) {
              'enclosures' => [
                  {'id': 'g', 'name': 'old name longer than ten'}
                ],
              'devices' => [
                  {
                    'id': 'd',
                    'name': '사육장',
                    'device_id': 'terra-iot-real',
                    'enclosure_id': 'g',
                    'is_online': false
                  }
                ],
              'cameras' => [
                  {
                    'id': 'c',
                    'name': '카메라',
                    'camera_id': 'p4-real',
                    'enclosure_id': null,
                    'is_online': true
                  }
                ],
              'pets' => [
                  {
                    'id': 'p',
                    'name': 'pet',
                    'morph': 'old morph',
                    'enclosure_id': null
                  }
                ],
              _ => [],
            },
        rpc: (_, __) async => null);
    final inventory = await repo.load();
    expect(inventory.groups.single.name, 'old name longer than ten');
    expect(inventory.groups.single.number, isNull);
    expect(inventory.ungrouped.map((i) => i.key.kind),
        [ManagementKind.camera, ManagementKind.pet]);
    expect(inventory.items.first.hardwareId, 'terra-iot-real');
  });
  test(
      'inventory excludes tombstoned pets but preserves legacy rows without the column',
      () async {
    final repo = RedesignGroupRepository(
        loadRows: (table) async => table == 'pets'
            ? [
                {'id': 'legacy', 'name': 'Legacy'},
                {'id': 'active', 'name': 'Active', 'deleted_at': null},
                {
                  'id': 'deleted',
                  'name': 'Deleted',
                  'deleted_at': '2026-09-15T01:00:00Z'
                },
              ]
            : [],
        rpc: (_, __) async => null);
    expect((await repo.load()).items.map((item) => item.key.id),
        ['legacy', 'active']);
  });
  test('save serializes IDs and prior groups through one atomic RPC', () async {
    var calls = 0;
    final repo = RedesignGroupRepository(
        loadRows: (_) async => [],
        rpc: (name, params) async {
          calls++;
          expect(name, 'redesign_save_group_v1');
          expect(params['p_camera_id'], 'cam');
          expect(params['p_device_id'], isNull);
          expect(params['p_expected_members'], [
            {'kind': 'camera', 'id': 'cam', 'group_id': 'old'}
          ]);
          return {'group_id': 'new'};
        });
    final draft = GroupEditDraft(name: '사육 환경 1').select(
        const ManagementItem(
            key: ManagementKey(kind: ManagementKind.camera, id: 'cam'),
            name: 'camera',
            groupId: 'old'),
        ManagementInventory(groups: const [], items: const []));
    expect(await repo.saveGroup(draft, requestId: 'request'), 'new');
    expect(calls, 1);
  });
  test('default-name intent is allocated atomically by the server', () async {
    final repo = RedesignGroupRepository(
        loadRows: (_) async => [],
        rpc: (name, params) async {
          expect(params['p_name'], isNull);
          return {'group_id': 'new'};
        });
    final draft = GroupEditDraft(name: 'preview 1', useDefaultName: true)
        .select(
            const ManagementItem(
                key: ManagementKey(kind: ManagementKind.camera, id: 'cam'),
                name: 'camera'),
            ManagementInventory(groups: const [], items: const []));
    expect(await repo.saveGroup(draft, requestId: 'request'), 'new');
  });
  test('empty mutation response cannot be reported as rename success',
      () async {
    final repo = RedesignGroupRepository(
        loadRows: (_) async => [], rpc: (_, __) async => null);
    expect(
        repo.rename(
            const ManagementKey(kind: ManagementKind.camera, id: 'c'), 'name'),
        throwsA(isA<ManagementFailure>()));
  });
  test(
      'unlink without a REST path is unsupported, never falls back to RPC, delete or update',
      () async {
    var calls = 0;
    final repo = RedesignGroupRepository(
        loadRows: (_) async => [],
        rpc: (_, __) async {
          calls++;
          throw const PostgrestException(message: 'missing', code: 'PGRST202');
        });
    expect(
        repo.unlink(const ManagementKey(kind: ManagementKind.camera, id: 'c'),
            requestId: 'r'),
        throwsA(isA<ManagementFailure>()
            .having((e) => e.key, 'key', 'management_server_unsupported')));
    await Future<void>.delayed(Duration.zero);
    expect(calls, 0);
  });
  test('unlink calls the soft-unlink REST path once and maps server errors',
      () async {
    final calls = <String>[];
    final repo = RedesignGroupRepository(
        loadRows: (_) async => [],
        rpc: (_, __) async => throw StateError('no rpc'),
        unlink: (kind, id, requestId) async =>
            calls.add('${kind.name}/$id/$requestId'));
    await repo.unlink(const ManagementKey(kind: ManagementKind.camera, id: 'c'),
        requestId: 'r');
    expect(calls, ['camera/c/r']);
    Future<void> failing(int status) async =>
        throw TerraRestException(status, 'x');
    for (final (status, key) in [
      // 해제는 2026-09-16 배포 — 404는 이미 지웠거나 남의 기기다.
      (404, 'management_not_found'),
      (405, 'management_server_unsupported'),
      (401, 'management_auth_changed'),
      (500, 'management_save_failed'),
    ]) {
      final failingRepo = RedesignGroupRepository(
          loadRows: (_) async => [],
          rpc: (_, __) async => null,
          unlink: (_, __, ___) => failing(status));
      await expectLater(
          failingRepo.unlink(
              const ManagementKey(kind: ManagementKind.device, id: 'd'),
              requestId: 'r'),
          throwsA(isA<ManagementFailure>().having((e) => e.key, 'key', key)),
          reason: '$status');
    }
  });
  test('inventory hides soft-unlinked devices and cameras', () async {
    final repo = RedesignGroupRepository(
        loadRows: (table) async => switch (table) {
              'enclosures' => [],
              'devices' => [
                  {'id': 'd-live', 'name': '사육장 1', 'device_id': 'terra-1'},
                  {
                    'id': 'd-gone',
                    'name': '사육장 2',
                    'device_id': 'terra-2',
                    'unlinked_at': '2026-09-16T00:00:00Z'
                  },
                ],
              'cameras' => [
                  {
                    'id': 'c-gone',
                    'name': '카메라 1',
                    'camera_id': 'p4cam-1',
                    'unlinked_at': '2026-09-16T00:00:00Z'
                  },
                ],
              _ => <Map<String, Object?>>[],
            },
        rpc: (_, __) async => null);
    final inventory = await repo.load();
    expect(inventory.items.map((i) => i.key.id), ['d-live']);
  });

  // 2026-11-10 서버 계약: 다른 계정이 가져간 보드의 옛 카메라 행(superseded_at).
  test('inventory hides cameras superseded by another account', () async {
    final repo = RedesignGroupRepository(
        loadRows: (table) async => switch (table) {
              'enclosures' => [],
              'devices' => [
                  {'id': 'd-live', 'name': '사육장 1', 'device_id': 'terra-1'},
                ],
              'cameras' => [
                  {'id': 'c-live', 'name': '카메라 1', 'camera_id': 'p4cam-1'},
                  {
                    'id': 'c-taken',
                    'name': '카메라 2',
                    'camera_id': 'p4cam-2',
                    'superseded_at': '2026-11-10T03:40:00Z'
                  },
                ],
              _ => <Map<String, Object?>>[],
            },
        rpc: (_, __) async => null);
    final inventory = await repo.load();
    expect(inventory.items.map((i) => i.key.id), ['d-live', 'c-live']);
  });

  // 2026-09-22: 서버가 40001을 내면 PostgREST가 무한 재시도해 응답이 안 온다.
  // 앱은 기다리지 않고 '확인 필요'로 끝낸다(같은 request_id 재시도는 안전).
  test('RPC가 응답하지 않으면 시간 제한 후 저장 확인 필요 실패로 끝낸다', () async {
    final repo = RedesignGroupRepository(
        loadRows: (_) async => [],
        rpc: (_, __) => Completer<Object?>().future,
        rpcTimeout: const Duration(milliseconds: 20));
    await expectLater(
        repo.saveGroup(
            GroupEditDraft(name: 'n', members: {
              const ManagementKey(kind: ManagementKind.device, id: 'd')
            }, expectedGroups: {
              const ManagementKey(kind: ManagementKind.device, id: 'd'): null
            }),
            requestId: 'r'),
        throwsA(isA<ManagementFailure>()
            .having((e) => e.key, 'key', 'management_save_timeout')));
  });

  test('구성 변경 PT409(신)·40001(구)은 같은 멤버 변경 실패로 읽는다', () async {
    for (final code in ['PT409', '40001']) {
      final repo = RedesignGroupRepository(
          loadRows: (_) async => [],
          rpc: (_, __) async =>
              throw PostgrestException(message: 'group changed', code: code));
      await expectLater(
          repo.deleteGroup('g', requestId: 'r'),
          throwsA(isA<ManagementFailure>()
              .having((e) => e.key, 'key', 'management_members_changed')));
    }
  });

  group('group_slot_taken', () {
    Future<void> expectKey(PostgrestException error, String key) async {
      final repo = RedesignGroupRepository(
          loadRows: (_) async => [], rpc: (_, __) async => throw error);
      await expectLater(
          repo.saveGroup(
              GroupEditDraft(groupId: 'g', name: 'n', members: {
                const ManagementKey(kind: ManagementKind.camera, id: 'c')
              }, expectedGroups: {
                const ManagementKey(kind: ManagementKind.camera, id: 'c'): null
              }),
              requestId: 'r'),
          throwsA(isA<ManagementFailure>().having((e) => e.key, 'key', key)));
    }

    test('kind=camera는 카메라 자리 안내', () async {
      await expectKey(
          const PostgrestException(
              message: 'group_slot_taken',
              code: 'PT409',
              details: 'kind=camera occupied_by=8f3c'),
          'management_slot_taken_camera');
    });
    test('kind=device는 사육장 자리 안내', () async {
      await expectKey(
          const PostgrestException(
              message: 'group_slot_taken',
              code: 'PT409',
              details: 'kind=device occupied_by=8f3c'),
          'management_slot_taken_device');
    });
    test('details가 없거나 종류를 못 읽으면 공용 안내', () async {
      await expectKey(
          const PostgrestException(message: 'group_slot_taken', code: 'PT409'),
          'management_slot_taken');
      await expectKey(
          const PostgrestException(
              message: 'group_slot_taken', code: 'PT409', details: 'kind=pet'),
          'management_slot_taken');
    });
    test('다른 PT409는 기존 구성 변경 안내 유지', () async {
      await expectKey(
          const PostgrestException(
              message: 'group changed',
              code: 'PT409',
              details: 'kind=camera'),
          'management_members_changed');
    });
  });

  // 허브 = 카메라 행 1 + 사육장 행 1. cameras.device_id(uuid)가 devices.id를
  // 가리킨다. devices 행의 device_id는 하드웨어 문자열이라 짝 판단에 쓰지 않는다.
  group('hub pair from cameras.device_id', () {
    RedesignGroupRepository repo(
            List<Map<String, Object?>> devices,
            List<Map<String, Object?>> cameras) =>
        RedesignGroupRepository(
            loadRows: (table) async => switch (table) {
                  'devices' => devices,
                  'cameras' => cameras,
                  _ => <Map<String, Object?>>[],
                },
            rpc: (_, __) async => null);
    const d1 = ManagementKey(kind: ManagementKind.device, id: 'd1');
    const c1 = ManagementKey(kind: ManagementKind.camera, id: 'c1');

    test('camera pointing at a visible device pairs both ways', () async {
      final inventory = await repo([
        {'id': 'd1', 'name': '허브 1', 'device_id': 'terra-hub-1'},
        {'id': 'd2', 'name': '사육장 2', 'device_id': 'terra-2'},
      ], [
        {'id': 'c1', 'name': '허브 1', 'camera_id': 'p4-1', 'device_id': 'd1'},
        {'id': 'c2', 'name': '카메라 2', 'camera_id': 'p4-2'},
      ]).load();
      expect(inventory.item(c1)!.pairedId, 'd1');
      expect(inventory.item(d1)!.pairedId, 'c1');
      expect(inventory.item(d1)!.hardwareId, 'terra-hub-1');
      expect(
          inventory
              .item(const ManagementKey(kind: ManagementKind.device, id: 'd2'))!
              .pairedId,
          isNull);
      expect(
          inventory
              .item(const ManagementKey(kind: ManagementKind.camera, id: 'c2'))!
              .pairedId,
          isNull);
      expect(inventory.displayUngrouped.map((i) => i.key.id),
          ['d2', 'c1', 'c2']);
    });
    test('unlinked partner device leaves the camera unpaired', () async {
      final inventory = await repo([
        {
          'id': 'd1',
          'name': '허브 1',
          'device_id': 'terra-hub-1',
          'unlinked_at': '2026-11-30T00:00:00Z'
        },
      ], [
        {'id': 'c1', 'name': '허브 1', 'camera_id': 'p4-1', 'device_id': 'd1'},
      ]).load();
      expect(inventory.item(c1)!.pairedId, isNull);
      expect(inventory.pairOf(c1), isNull);
    });
    test('hidden camera does not claim the device', () async {
      final inventory = await repo([
        {'id': 'd1', 'name': '허브 1', 'device_id': 'terra-hub-1'},
      ], [
        {
          'id': 'c1',
          'name': '허브 1',
          'camera_id': 'p4-1',
          'device_id': 'd1',
          'superseded_at': '2026-11-10T03:40:00Z'
        },
      ]).load();
      expect(inventory.item(d1)!.pairedId, isNull);
    });
    test('two cameras pointing at the same device pair neither', () async {
      final inventory = await repo([
        {'id': 'd1', 'name': '허브 1', 'device_id': 'terra-hub-1'},
      ], [
        {'id': 'c1', 'name': '카메라 1', 'camera_id': 'p4-1', 'device_id': 'd1'},
        {'id': 'c2', 'name': '카메라 2', 'camera_id': 'p4-2', 'device_id': 'd1'},
      ]).load();
      expect(inventory.items.where((i) => i.isPairedHub), isEmpty);
      expect(inventory.displayItems.length, 3);
    });
  });
}
