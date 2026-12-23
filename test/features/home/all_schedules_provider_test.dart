// 모든 사육장의 예약 — 한 대가 실패해도 나머지는 보인다.
import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vivanaut/features/auth/presentation/auth_providers.dart';
import 'package:vivanaut/features/home/domain/enclosure_set.dart';
import 'package:vivanaut/features/home/domain/schedule.dart';
import 'package:vivanaut/features/home/presentation/all_schedules_provider.dart';
import 'package:vivanaut/features/home/presentation/home_set_providers.dart';
import 'package:vivanaut/features/home/presentation/schedule_providers.dart';
import 'package:vivanaut/features/my_cage/domain/device.dart';
import 'package:vivanaut/features/my_cage/domain/enclosure.dart';

import 'schedule_fixtures.dart';

class _Repo extends FakeScheduleRepo {
  final asked = <String>[];
  final down = <String>{};
  Completer<void>? gate;

  @override
  Future<List<Schedule>> list(String deviceId) async {
    asked.add(deviceId);
    await gate?.future;
    if (down.contains(deviceId)) throw ScheduleExceptionStub();
    return [fixtureSchedule(id: 's-$deviceId', action: ScheduleAction.fanOn)];
  }
}

class ScheduleExceptionStub implements Exception {}

EnclosureSet _set(String id) => EnclosureSet(
    enclosure: Enclosure(id: 'e-$id', name: id, createdAt: DateTime(2026)),
    device: Device(
        id: id,
        ownerId: null,
        enclosureId: null,
        name: id,
        isOnline: true,
        lastSeenAt: null),
    camera: null,
    pet: null);

void main() {
  late _Repo repo;
  late List<String> ids;

  ProviderContainer container() {
    final c = ProviderContainer(overrides: [
      currentUserProvider.overrideWithValue(null),
      scheduleRepositoryProvider.overrideWithValue(repo),
      homeDeviceSetsProvider
          .overrideWith((ref) async => [for (final id in ids) _set(id)]),
    ]);
    addTearDown(c.dispose);
    c.listen(allSchedulesProvider, (_, __) {});
    return c;
  }

  setUp(() {
    repo = _Repo();
    ids = ['b', 'a', 'c'];
  });

  test('홈 순서로 기기마다 담는다', () async {
    final all = await container().read(allSchedulesProvider.future);
    expect(all.byDevice.keys, ['b', 'a', 'c']);
    expect(all.byDevice['a']!.single.id, 's-a');
    expect(all.failed, isEmpty);
  });

  test('한 대가 실패해도 나머지는 보이고, 실패를 예약 없음으로 두지 않는다', () async {
    repo.down.add('a');
    final all = await container().read(allSchedulesProvider.future);
    expect(all.byDevice.keys, ['b', 'c']);
    expect(all.failed, {'a'});
  });

  test('모두 실패하면 전부 failed', () async {
    repo.down.addAll(ids);
    final all = await container().read(allSchedulesProvider.future);
    expect(all.byDevice, isEmpty);
    expect(all.failed, {'a', 'b', 'c'});
  });

  test('한꺼번에 묻는다 — 앞 기기의 답을 기다리지 않는다', () async {
    repo.gate = Completer();
    final c = container();
    await pumpEventQueue();
    expect(repo.asked, ['b', 'a', 'c']);
    repo.gate!.complete();
    await c.read(allSchedulesProvider.future);
  });

  test('기기 구성이 그대로면 홈이 다시 조립돼도 다시 읽지 않는다', () async {
    final c = container();
    await c.read(allSchedulesProvider.future);
    c.invalidate(homeDeviceSetsProvider);
    await pumpEventQueue();
    expect(repo.asked, hasLength(3));

    ids = ['b', 'a', 'c', 'd'];
    c.invalidate(homeDeviceSetsProvider);
    await pumpEventQueue();
    final all = await c.read(allSchedulesProvider.future);
    expect(all.byDevice.keys, ['b', 'a', 'c', 'd']);
  });

  test('기기가 없으면 묻지 않는다', () async {
    ids = [];
    final all = await container().read(allSchedulesProvider.future);
    expect((all.byDevice.isEmpty, all.failed.isEmpty), (true, true));
    expect(repo.asked, isEmpty);
  });
}
