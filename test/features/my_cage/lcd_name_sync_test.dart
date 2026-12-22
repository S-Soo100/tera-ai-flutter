import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:vivanaut/features/my_cage/data/lcd_name_sync.dart';
import 'package:vivanaut/features/my_cage/data/lcd_name_sync_store.dart';
import 'package:vivanaut/features/my_cage/data/lcd_text_store.dart';
import 'package:vivanaut/features/my_cage/domain/device.dart';
import 'package:vivanaut/features/my_cage/domain/lcd_screen_state.dart';
import 'package:vivanaut/features/my_cage/domain/lcd_text.dart';
import 'package:vivanaut/features/my_cage/domain/redesign_management.dart';

const _device = 'd1';
const _group = 'g1';
const _deviceKey = ManagementKey(kind: ManagementKind.device, id: _device);

/// 메모리 대기열. 계정 → (사육장 행 id → 항목).
class _MemStore implements LcdNameSyncStore {
  final Map<String, Map<String, LcdNameSyncEntry>> data = {};

  @override
  LcdNameSyncEntry? load(String account, String deviceRowId) =>
      data[account]?[deviceRowId];

  @override
  Future<void> save(
      String account, String deviceRowId, LcdNameSyncEntry entry) async {
    (data[account] ??= {})[deviceRowId] = entry;
  }

  @override
  Future<void> remove(String account, String deviceRowId) async {
    data[account]?.remove(deviceRowId);
  }

  @override
  Map<String, LcdNameSyncEntry> entries(String account) =>
      Map.of(data[account] ?? const {});

  @override
  Future<void> clearAll() async => data.clear();
}

ManagementInventory _inventory(
    {String? groupId = _group,
    bool groupExists = true,
    String groupName = '1번 사육장',
    String deviceName = '모듈1'}) {
  return ManagementInventory(groups: [
    if (groupExists && groupId != null)
      ManagementGroup(id: groupId, name: groupName),
  ], items: [
    ManagementItem(key: _deviceKey, name: deviceName, groupId: groupId),
  ]);
}

class _Harness {
  _Harness() {
    sync = LcdNameSync(
      store: store,
      account: () => account,
      probe: (id) async {
        probes.add(id);
        final gate = probeGate;
        if (gate != null) await gate.future;
        if (!exists) return null;
        return DeviceLinkStatus(
          isOnline: online,
          lastSeenAt: null,
          lcd: DeviceLcdText(
              text: lcdText,
              updatedAt: lcdText == null ? null : DateTime.utc(2026, 12, 1)),
          lcdSupport: support,
        );
      },
      send: (id, text) async {
        if (sendError) throw Exception('send failed');
        sent.add((id, text));
      },
      inventory: () async {
        inventoryCalls++;
        final gate = inventoryGate;
        if (gate != null) await gate.future;
        return inv;
      },
      now: () => now,
    );
  }

  final store = _MemStore();
  late final LcdNameSync sync;
  String? account = 'user-a';
  bool online = true;
  bool exists = true;
  bool sendError = false;
  String? lcdText = '누구네 집';
  LcdSupport support = LcdSupport.supported;
  ManagementInventory inv = _inventory();
  DateTime now = DateTime(2026, 12, 18, 10);
  Completer<void>? probeGate;
  Completer<void>? inventoryGate;
  int inventoryCalls = 0;
  final probes = <String>[];
  final sent = <(String, String)>[];

  LcdNameSyncEntry? get entry => store.load('user-a', _device);
}

/// 실제 [HiveLcdNameSyncStore]를 임시 폴더 Hive로 검증한다.
Future<void> _openTempHive() async {
  final dir = await Directory.systemTemp.createTemp('lcd_name_sync');
  Hive.init(dir.path);
  await Hive.openBox<dynamic>(HiveLcdNameSyncStore.boxName);
  addTearDown(() async {
    await Hive.close();
    await dir.delete(recursive: true);
  });
}

void main() {
  test('request online sends owner name once', () async {
    final h = _Harness();
    await h.sync.request(_device, const GroupOwner(_group));
    expect(h.sent, [(_device, '1번 사육장')]);
    expect(h.entry, isNotNull, reason: '확정(ACK) 전까지 남는다');
    expect(h.entry!.attempts, 1);
    expect(h.entry!.lastSent, '1번 사육장');
    expect(h.entry!.nextAt, h.now.add(const Duration(minutes: 1)));
    expect(h.sync.hasPending, isTrue);

    // 간격 안에서 다시 돌려도 또 보내지 않는다.
    await h.sync.runAll();
    expect(h.sent, hasLength(1));
  });

  test('request offline keeps entry and sends nothing', () async {
    final h = _Harness()..online = false;
    await h.sync.request(_device, const GroupOwner(_group));
    expect(h.sent, isEmpty);
    expect(h.entry, isNotNull);
    expect(h.entry!.owner, const GroupOwner(_group));
    expect(h.entry!.attempts, 0);
    expect(h.entry!.nextAt, isNull);
    expect(h.sync.hasPending, isTrue);
  });

  test('comes online later sends latest owner name', () async {
    final h = _Harness()..online = false;
    await h.sync.request(_device, const GroupOwner(_group));
    expect(h.sent, isEmpty);

    // 대기 중 다른 폰에서 이름이 또 바뀌었다.
    h.inv = _inventory(groupName: '도도네 집');
    h.online = true;
    h.now = h.now.add(const Duration(minutes: 5));
    await h.sync.runAll();
    expect(h.sent, [(_device, '도도네 집')]);
    expect(h.entry!.lastSent, '도도네 집');
  });

  test('confirmed same text drops entry without sending', () async {
    final h = _Harness()..lcdText = '  1번 사육장 ';
    await h.sync.request(_device, const GroupOwner(_group));
    expect(h.sent, isEmpty);
    expect(h.entry, isNull);
    expect(h.sync.hasPending, isFalse);
  });

  test('missing device drops entry', () async {
    final h = _Harness()..exists = false;
    await h.sync.request(_device, const GroupOwner(_group));
    expect(h.sent, isEmpty);
    expect(h.entry, isNull);
  });

  test('noLcd drops entry', () async {
    final h = _Harness()..support = LcdSupport.noLcd;
    await h.sync.request(_device, const GroupOwner(_group));
    expect(h.sent, isEmpty);
    expect(h.entry, isNull);
  });

  test('owner changed drops entry without sending', () async {
    final h = _Harness()..online = false;
    await h.sync.request(_device, const GroupOwner(_group));
    expect(h.entry, isNotNull);

    // 꺼진 동안 그룹에서 뺐다 — 켜져도 기기 이름이 LCD로 가면 안 된다.
    h.inv = _inventory(groupId: null);
    h.online = true;
    await h.sync.runAll();
    expect(h.sent, isEmpty);
    expect(h.entry, isNull);
  });

  test('group deleted drops entry', () async {
    final h = _Harness()..online = false;
    await h.sync.request(_device, const GroupOwner(_group));
    expect(h.entry, isNotNull);

    h.inv = _inventory(groupExists: false);
    h.online = true;
    await h.sync.runAll();
    expect(h.sent, isEmpty);
    expect(h.entry, isNull);
  });

  test('backoff 1,2,4,8,16,30,30 minutes', () async {
    final h = _Harness();
    final start = h.now;
    await h.sync.request(_device, const GroupOwner(_group));
    expect(h.sent, hasLength(1));

    const gaps = [1, 2, 4, 8, 16, 30, 30];
    for (var i = 0; i < gaps.length; i++) {
      final gap = Duration(minutes: gaps[i]);
      final sentAt = h.now;
      expect(h.entry!.nextAt, sentAt.add(gap), reason: 'attempt ${i + 1}');

      // 간격 1초 전에는 보내지 않는다.
      h.now = sentAt.add(gap - const Duration(seconds: 1));
      await h.sync.runAll();
      expect(h.sent, hasLength(i + 1), reason: 'before gap ${gaps[i]}');

      h.now = sentAt.add(gap);
      await h.sync.runAll();
      expect(h.sent, hasLength(i + 2), reason: 'at gap ${gaps[i]}');
    }
    expect(h.entry!.attempts, gaps.length + 1);
    expect(h.now.difference(start), const Duration(minutes: 91));
  });

  test('name change resets backoff', () async {
    final h = _Harness();
    await h.sync.request(_device, const GroupOwner(_group));
    h.now = h.now.add(const Duration(minutes: 1));
    await h.sync.runAll();
    h.now = h.now.add(const Duration(minutes: 2));
    await h.sync.runAll();
    expect(h.sent, hasLength(3));
    expect(h.entry!.attempts, 3);
    expect(h.entry!.nextAt, h.now.add(const Duration(minutes: 4)));

    // 이 폰에서 이름을 바꾸면 request가 항목을 새로 써서 다음 시도 시각을
    // 기다리지 않고 처음 간격부터 보낸다.
    h.inv = _inventory(groupName: '도도네 집');
    h.now = h.now.add(const Duration(seconds: 10));
    await h.sync.request(_device, const GroupOwner(_group));
    expect(h.sent.last, (_device, '도도네 집'));
    expect(h.entry!.attempts, 1);
    expect(h.entry!.nextAt, h.now.add(const Duration(minutes: 1)));
  });

  test('name changed elsewhere waits for next try then restarts backoff',
      () async {
    final h = _Harness();
    await h.sync.request(_device, const GroupOwner(_group));
    h.now = h.now.add(const Duration(minutes: 1));
    await h.sync.runAll();
    expect(h.entry!.attempts, 2);

    // 다른 폰에서 이름이 바뀌었다 — 다음 시도 시각 전에는 조회도 하지 않는다.
    h.inv = _inventory(groupName: '도도네 집');
    final probesBefore = h.probes.length;
    final inventoryBefore = h.inventoryCalls;
    h.now = h.now.add(const Duration(seconds: 10));
    await h.sync.runAll();
    expect(h.sent, hasLength(2));
    expect(h.probes, hasLength(probesBefore));
    expect(h.inventoryCalls, inventoryBefore);

    h.now = h.now.add(const Duration(minutes: 2));
    await h.sync.runAll();
    expect(h.sent.last, (_device, '도도네 집'));
    expect(h.entry!.attempts, 1);
  });

  test('offline entry does not load inventory', () async {
    final h = _Harness()..online = false;
    await h.sync.request(_device, const GroupOwner(_group));
    for (var i = 0; i < 3; i++) {
      h.now = h.now.add(const Duration(seconds: 30));
      await h.sync.runAll();
    }
    expect(h.inventoryCalls, 0);
    expect(h.sent, isEmpty);
    expect(h.entry, isNotNull);
  });

  test('empty owner name drops entry without sending', () async {
    final h = _Harness()..inv = _inventory(groupId: null, deviceName: '  ');
    await h.sync.request(_device, const ItemOwner(_deviceKey));
    expect(h.sent, isEmpty);
    expect(h.entry, isNull);
  });

  test('send error keeps entry and schedules retry', () async {
    final h = _Harness()..sendError = true;
    await h.sync.request(_device, const GroupOwner(_group));
    expect(h.sent, isEmpty);
    expect(h.entry, isNotNull);
    expect(h.entry!.attempts, 1);
    expect(h.entry!.nextAt, h.now.add(const Duration(minutes: 1)));

    h.sendError = false;
    h.now = h.now.add(const Duration(minutes: 1));
    await h.sync.runAll();
    expect(h.sent, [(_device, '1번 사육장')]);
    expect(h.entry!.attempts, 2);
  });

  test('no account does nothing', () async {
    final h = _Harness()..account = null;
    await h.store.save(
        'user-a', _device, const LcdNameSyncEntry(owner: GroupOwner(_group)));
    await h.sync.request(_device, const GroupOwner(_group));
    await h.sync.runAll();
    await h.sync.runOne(_device);
    expect(h.probes, isEmpty);
    expect(h.sent, isEmpty);
    expect(h.inventoryCalls, 0);
    expect(h.sync.hasPending, isFalse);
    expect(h.store.entries('user-a'), hasLength(1),
        reason: '다른 계정 항목을 건드리지 않는다');
  });

  test('runAll does not overlap', () async {
    final h = _Harness()..online = false;
    await h.sync.request(_device, const GroupOwner(_group));
    final callsBefore = h.inventoryCalls;
    h.online = true;

    final gate = Completer<void>();
    h.inventoryGate = gate;
    final first = h.sync.runAll();
    final second = h.sync.runAll();
    await second;
    expect(h.inventoryCalls, callsBefore + 1, reason: '두 번째는 건너뛴다');

    gate.complete();
    await first;
    expect(h.sent, [(_device, '1번 사육장')]);

    // 끝난 뒤엔 다시 돌 수 있다.
    h.inventoryGate = null;
    h.now = h.now.add(const Duration(minutes: 1));
    await h.sync.runAll();
    expect(h.sent, hasLength(2));
  });

  test('clearAll removes only sync keys', () async {
    await _openTempHive();
    const store = HiveLcdNameSyncStore();
    await store.save(
        'a', 'd1', const LcdNameSyncEntry(owner: GroupOwner('g1')));
    await store.save(
        'b',
        'd2',
        LcdNameSyncEntry(
            owner: const ItemOwner(
                ManagementKey(kind: ManagementKind.camera, id: 'c1')),
            attempts: 2,
            nextAt: DateTime.utc(2026, 12, 18, 1, 2),
            lastSent: '도도네 집'));
    await const HiveLcdTextStore().save('a', 'd1', '도도네 집');
    final box = Hive.box<dynamic>(HiveLcdNameSyncStore.boxName);
    await box.put('theme_mode', 'light');
    expect(store.entries('a').keys, ['d1']);
    expect(store.entries('b').keys, ['d2']);

    await store.clearAll();
    expect(store.entries('a'), isEmpty);
    expect(store.entries('b'), isEmpty);
    expect(store.load('a', 'd1'), isNull);
    expect(const HiveLcdTextStore().load('a', 'd1'), '도도네 집');
    expect(box.get('device_lcd_a_d1'), '도도네 집');
    expect(box.get('theme_mode'), 'light');
  });

  test('hive store round-trips entries and reads broken values as missing',
      () async {
    await _openTempHive();
    const store = HiveLcdNameSyncStore();
    final entry = LcdNameSyncEntry(
        owner: const ItemOwner(_deviceKey),
        attempts: 3,
        nextAt: DateTime.utc(2026, 12, 18, 1, 2),
        lastSent: '모듈1');
    await store.save('a', 'd1', entry);
    expect(store.load('a', 'd1'), entry);
    expect(store.load('b', 'd1'), isNull);

    final box = Hive.box<dynamic>(HiveLcdNameSyncStore.boxName);
    for (final bad in <Object>[
      'garbage',
      42,
      '{"owner":"nope:1","attempts":0,"nextAt":null,"lastSent":null}',
      '{"owner":"group:g1","attempts":"1","nextAt":null,"lastSent":null}',
      '{"owner":"group:g1","attempts":0,"nextAt":"x","lastSent":null}',
      '{"owner":"group:g1","attempts":0,"nextAt":null,"lastSent":3}',
      '[1,2]',
    ]) {
      await box.put(HiveLcdNameSyncStore.keyFor('a', 'd1'), bad);
      expect(store.load('a', 'd1'), isNull, reason: '$bad');
      expect(store.entries('a'), isEmpty, reason: '$bad');
    }

    await store.save('a', 'd1', entry);
    await store.remove('a', 'd1');
    expect(store.load('a', 'd1'), isNull);
  });
}
