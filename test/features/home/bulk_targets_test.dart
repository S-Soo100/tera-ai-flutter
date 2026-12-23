// 일괄 제어 시트의 대상 계산 — 실행 기기 묶음·라벨·지금 도는 일괄 실행.
import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vivanaut/core/config/feature_flags.dart';
import 'package:vivanaut/features/auth/presentation/auth_providers.dart';
import 'package:vivanaut/features/home/domain/actuator_activity.dart';
import 'package:vivanaut/features/home/domain/bulk_targets.dart';
import 'package:vivanaut/features/home/domain/enclosure_set.dart';
import 'package:vivanaut/features/home/domain/schedule_device.dart';
import 'package:vivanaut/features/home/presentation/device_run_providers.dart';
import 'package:vivanaut/features/home/presentation/home_control_providers.dart';
import 'package:vivanaut/features/home/presentation/home_set_providers.dart';
import 'package:vivanaut/features/my_cage/domain/actuator_state.dart';
import 'package:vivanaut/features/my_cage/domain/device.dart';
import 'package:vivanaut/features/my_cage/domain/enclosure.dart';
import 'package:vivanaut/features/my_cage/domain/telemetry_reading.dart';
import 'package:vivanaut/features/my_cage/presentation/supabase_module_providers.dart';

import 'control_sheet_fixtures.dart' show reading;

final _now = DateTime(2026, 12, 23, 12);
const _h2 = Duration(hours: 2);

BulkTarget _t(
  String id,
  TargetGroup group, {
  Duration? left,
  String? run,
  Duration startedAgo = const Duration(hours: 1),
  bool auto = false,
}) =>
    BulkTarget(
      deviceId: id,
      name: '${id.toUpperCase()} 사육장',
      group: group,
      endsAt: left == null ? null : _now.add(left),
      runId: run,
      startedAt: group == TargetGroup.off ? null : _now.subtract(startedAgo),
      auto: auto,
    );

BulkTarget _off(String id) => _t(id, TargetGroup.off);
BulkTarget _on(String id,
        {Duration? left, String? run, Duration? startedAgo, bool auto = false}) =>
    _t(id, TargetGroup.on,
        left: left,
        run: run,
        startedAgo: startedAgo ?? const Duration(hours: 1),
        auto: auto);

void main() {
  test('고를 수 있는 것은 꺼짐·켜짐뿐', () {
    expect([
      for (final g in TargetGroup.values)
        if (_t('a', g).selectable) g
    ], [
      TargetGroup.off,
      TargetGroup.on
    ]);
  });

  group('targetSummary', () {
    void check(List<BulkTarget> targets, Set<String> selected, String key,
        List<String> args) {
      final s = targetSummary(targets, selected, '환기팬');
      expect(s.key, key);
      expect(s.args, args);
    }

    test('전부 고르면 전체 기기', () {
      check([_off('a'), _off('b'), _off('c')], {'a', 'b', 'c'},
          'bulk_target_all', []);
      check([_off('a'), _on('b')], {'a', 'b'}, 'bulk_target_all', []);
    });

    test('켜진 기기가 있고 꺼진 기기 전부를 고름 → 꺼진 기기만(1대여도)', () {
      check([_off('a'), _off('b'), _on('c')], {'a', 'b'},
          'bulk_target_off_only', ['환기팬']);
      check([_off('a'), _on('c')], {'a'}, 'bulk_target_off_only', ['환기팬']);
    });

    test('한 대면 그 이름', () {
      check([_off('a'), _on('c')], {'c'}, 'bulk_target_one', ['C 사육장']);
    });

    test('나머지는 대수', () {
      check([_off('a'), _off('b'), _off('c')], {'a', 'b'},
          'bulk_target_selected', ['2']);
      check([_off('a'), _on('b'), _on('c')], {'b', 'c'},
          'bulk_target_selected', ['2']);
    });

    test('고른 뒤 끊긴 기기는 세지 않는다 — 전체는 남은 기기를 뜻한다', () {
      check([_off('a'), _t('b', TargetGroup.offline), _off('c')],
          {'a', 'b', 'c'}, 'bulk_target_all', []);
      check([
        _off('a'),
        _t('b', TargetGroup.scheduled),
        _t('d', TargetGroup.checking),
        _off('c')
      ], {
        'a',
        'b',
        'd'
      }, 'bulk_target_one', [
        'A 사육장'
      ]);
    });
  });

  group('currentBulkRun', () {
    test('같은 실행끼리 묶고, 따로 다시 켠 기기는 빠진다', () {
      final run = currentBulkRun([
        _on('a', run: 'r1', left: _h2),
        _on('b', left: _h2),
        _on('c', run: 'r1', left: _h2),
      ])!;
      expect(run.runId, 'r1');
      expect(run.memberIds, ['a', 'c']);
      expect(run.offlineIds, isEmpty);
      expect(run.endsAt, _now.add(_h2));
      expect(run.uniform, isTrue);
    });

    test('1대만 남으면 일괄 실행이 아니다', () {
      expect(currentBulkRun([_on('a', run: 'r1'), _on('b'), _off('c')]), isNull);
      expect(currentBulkRun(const []), isNull);
    });

    test('끊긴 구성원도 대수에 들고 이름은 따로 준다', () {
      final run = currentBulkRun(
          [_on('a', run: 'r1'), _t('b', TargetGroup.offline, run: 'r1')])!;
      expect(run.memberIds, ['a']);
      expect(run.offlineIds, ['b']);
    });

    test('연결을 확인 중인 구성원도 지금은 끌 수 없는 쪽이다', () {
      final run = currentBulkRun(
          [_on('a', run: 'r1'), _t('b', TargetGroup.checking, run: 'r1')])!;
      expect(run.memberIds, ['a']);
      expect(run.offlineIds, ['b']);
    });

    test('제어할 수 있는 구성원이 없으면 다른 기기를 붙잡지 않는다', () {
      expect(
          currentBulkRun([
            _t('a', TargetGroup.offline, run: 'r1'),
            _t('b', TargetGroup.offline, run: 'r1'),
            _off('c'),
          ]),
          isNull);
    });

    test('둘이면 가장 최근에 명령을 낸 실행', () {
      const m = Duration(minutes: 1);
      final targets = [
        _on('a', run: 'old', startedAgo: m * 50),
        _on('b', run: 'new', startedAgo: m * 40),
        _on('c', run: 'old', startedAgo: m * 50),
        _on('d', run: 'new', startedAgo: m * 5), // 나중에 더한 기기
        _on('e', run: 'one', startedAgo: m),
      ];
      expect(currentBulkRun(targets)!.runId, 'new');
      expect(currentBulkRun(targets.reversed.toList())!.memberIds, ['d', 'b']);
    });

    test('끝 시각 차이 60초까지는 같다고 보고 가장 늦은 것을 쓴다', () {
      BulkRun of(Duration gap) => currentBulkRun([
            _on('a', run: 'r1', left: _h2 + gap),
            _on('b', run: 'r1', left: _h2),
          ])!;
      const s = Duration(seconds: 1);
      expect(of(s * 30).uniform, isTrue);
      expect(of(s * 30).endsAt, _now.add(_h2 + s * 30));
      expect(of(s * 60).uniform, isTrue);
      expect(of(s * 61).uniform, isFalse);
      expect(of(s * 300).uniform, isFalse);
      expect(of(s * 300).endsAt, _now.add(_h2 + s * 300));
    });

    test('모두 끝이 없으면 같음, 하나만 없으면 다름이고 끝을 말하지 않는다', () {
      final all = currentBulkRun([_on('a', run: 'r1'), _on('b', run: 'r1')])!;
      expect((all.uniform, all.endsAt), (true, null));
      final some = currentBulkRun(
          [_on('a', run: 'r1', left: _h2), _on('b', run: 'r1')])!;
      expect((some.uniform, some.endsAt), (false, null));
    });
  });

  group('turnAllOnTargets (R6)', () {
    final targets = [
      _off('a'),
      _off('b'),
      _on('c', left: const Duration(minutes: 30)),
      _on('d', left: const Duration(hours: 3)),
      _on('e'),
    ];
    const all = {'a', 'b', 'c', 'd', 'e'};

    Set<String> pick(Duration? d,
            {bool canExtend = true,
            List<BulkTarget>? of,
            Set<String> selected = all}) =>
        turnAllOnTargets(of ?? targets, selected, d, _now,
            canExtend: canExtend);

    test('꺼진 기기와 더 일찍 끝나는 기기만', () {
      expect(pick(_h2), {'a', 'b', 'c'});
    });

    test("고른 값이 '계속'이면 타이머가 도는 기기 모두", () {
      expect(pick(null), {'a', 'b', 'c', 'd'});
    });

    test('온열 매트는 꺼진 기기만', () {
      expect(pick(const Duration(hours: 6), canExtend: false), {'a', 'b'});
      expect(pick(null, canExtend: false), {'a', 'b'});
    });

    test('남은 시간이 고른 시간과 같으면 그대로 둔다', () {
      expect(pick(_h2, of: [_on('c', left: _h2)]), isEmpty);
      expect(
          pick(_h2, of: [_on('c', left: _h2 - const Duration(seconds: 1))]),
          {'c'});
    });

    test('고르지 않았거나 고를 수 없는 기기는 빠진다', () {
      expect(pick(_h2, selected: {'a', 'd'}), {'a'});
      expect(
          pick(_h2, of: [
            _off('a'),
            for (final (id, g) in [
              ('b', TargetGroup.scheduled),
              ('c', TargetGroup.offline),
              ('d', TargetGroup.checking),
            ])
              _t(id, g, left: const Duration(minutes: 1)),
          ]),
          {'a'});
    });

    test('자동 환기가 켠 기기는 곧 꺼질 수 있어 끝 시각과 상관없이 넣는다', () {
      final auto = [
        _on('a', auto: true),
        _on('b', auto: true, left: const Duration(hours: 1)),
      ];
      expect(pick(const Duration(minutes: 30), of: auto), {'a', 'b'});
      expect(pick(_h2, of: auto, canExtend: false), isEmpty);
    });
  });

  group('bulkMatCapableProvider', () {
    Future<bool> capable(Map<String, dynamic>? caps, {bool flag = true}) async {
      final c = ProviderContainer(overrides: [
        coolFanEnabledProvider.overrideWithValue(flag),
        deviceListProvider.overrideWith((ref) async => [_device('a', caps)]),
      ]);
      addTearDown(c.dispose);
      final sub = c.listen(bulkMatCapableProvider('a'), (_, __) {});
      expect(sub.read(), isFalse, reason: '기기 목록을 모르면 못 쓰는 것');
      await c.read(deviceListProvider.future);
      return sub.read();
    }

    test('상한을 보고한 허브만', () async {
      expect(await capable(_hub), isTrue);
      expect(await capable({'hub': true}), isFalse);
      expect(await capable({'fan2_timer_max_ms': 43200000}), isFalse);
      expect(await capable(null), isFalse);
      expect(await capable(_hub, flag: false), isFalse);
    });
  });

  group('bulkTargetsProvider', () {
    test('홈 순서와 이름, 켜짐·꺼짐', () {
      _run((h) {
        h.set('b', reading(fan: ActuatorState.on),
            _activity(run: 'r1', duration: _h2));
        h.set('a', reading());
        h.listen();
        final t = h.targets;
        expect([for (final x in t) x.deviceId], ['b', 'a']);
        expect([for (final x in t) x.name], ['이름 b', '이름 a']);
        expect([for (final x in t) x.group], [TargetGroup.on, TargetGroup.off]);
        expect(t[0].runId, 'r1');
        expect(t[0].startedAt, _now.subtract(const Duration(hours: 1)));
        expect(t[0].endsAt, _now.add(const Duration(hours: 1)));
        expect((t[1].runId, t[1].endsAt, t[1].startedAt), (null, null, null));
      }, order: ['b', 'a']);
    });

    test('예약이 켠 기기는 예약 작동 중이고 고를 수 없다', () {
      _run((h) {
        h.set('a', reading(fan: ActuatorState.on),
            _activity(origin: ActivityOrigin.schedule, run: 's1'));
        h.listen();
        expect(h.one.group, TargetGroup.scheduled);
        expect(h.one.runId, isNull);
      });
    });

    test('자동 환기가 켠 기기', () {
      _run((h) {
        h.set(
            'a',
            reading(fan: ActuatorState.on),
            _activity(
                origin: ActivityOrigin.auto,
                duration: const Duration(hours: 1, minutes: 5)));
        h.listen();
        expect((h.one.group, h.one.auto), (TargetGroup.on, true));
      });
    });

    test('연결이 끊긴 기기는 마지막 상태의 실행 id를 갖는다', () {
      _run((h) {
        h.link['a'] = ModuleLink.offline;
        h.set('a', reading(fan: ActuatorState.on), _activity(run: 'r1'));
        h.listen();
        expect((h.one.group, h.one.runId), (TargetGroup.offline, 'r1'));
      });
    });

    test('연결을 모르거나 상태를 아직 못 받았으면 확인 중 — 꺼짐이라 하지 않는다', () {
      _run((h) {
        h.link['a'] = ModuleLink.unknown;
        h.set('a', reading());
        h.listen();
        expect(h.one.group, TargetGroup.checking);
      });
      _run((h) {
        h.listen(); // 연결됨, 텔레메트리 없음
        expect(h.one.group, TargetGroup.checking);
      });
    });

    test('이력을 못 읽으면 켜짐이되 끝 시각은 모름 — 끌 수는 있다', () {
      _run((h) {
        h.fail = true;
        h.set('a', reading(fan: ActuatorState.on));
        h.listen();
        final t = h.one;
        expect((t.group, t.endsAt, t.runId, t.auto),
            (TargetGroup.on, null, null, false));
      });
    });

    test('돌던 중 재조회만 실패하면 실행에서 빼지 않고 끝 시각만 모름으로 둔다', () {
      _run((h) {
        h.set('a', reading(fan: ActuatorState.on),
            _activity(run: 'r1', duration: _h2));
        h.listen();
        expect(h.one.endsAt, isNotNull);
        h.fail = true;
        h.container.invalidate(deviceActivitiesProvider('a'));
        h.settle();
        expect((h.one.runId, h.one.endsAt), ('r1', null));
      });
    });

    test('그 기능이 없는 기기는 목록에 없다', () {
      _run((h) {
        h.set('a', reading(led: ActuatorState.off));
        h.set('b', reading()); // LED 미보고
        h.link['b'] = ModuleLink.offline;
        h.listen(ScheduleDevice.led);
        expect([for (final t in h.targets) t.deviceId], ['a']);
      }, order: ['a', 'b']);
    });

    test('온열 매트는 상한을 보고한 허브만, 상태를 모르면 확인 중', () {
      _run((h) {
        h.set('a', reading(fan2: ActuatorState.off));
        h.set('b', reading(fan2: ActuatorState.off));
        h.set('c', reading());
        h.listen(ScheduleDevice.cool);
        expect([for (final t in h.targets) (t.deviceId, t.group)],
            [('a', TargetGroup.off), ('c', TargetGroup.checking)]);
      }, order: ['a', 'b', 'c'], caps: {
        'b': {'hub': true}
      });
    });

    test('분무는 도는 상태가 없고 명령 이력도 읽지 않는다', () {
      _run((h) {
        h.set('a', reading(relay: ActuatorState.on));
        h.set('b', reading(relay: ActuatorState.unavailable));
        h.listen(ScheduleDevice.mist);
        expect([for (final t in h.targets) (t.deviceId, t.group)],
            [('a', TargetGroup.off)]);
        expect(h.historyReads, 0);
        // 분무 전송도 이 두 값을 읽는다.
        expect(h.container.exists(moduleOnlineProvider('a')), isTrue);
        expect(h.container.exists(telemetryStreamProvider('a')), isTrue);
      }, order: ['a', 'b']);
    });

    test('릴레이 히터는 새 화면에 없다', () {
      _run((h) {
        h.set('a', reading());
        h.listen(ScheduleDevice.heater);
        expect(h.targets, isEmpty);
      });
    });

    test('BulkControl이 읽을 연결·텔레메트리가 살아 있다', () {
      _run((h) {
        h.set('a', reading());
        h.listen();
        expect(h.container.exists(moduleOnlineProvider('a')), isTrue);
        expect(h.container.read(moduleOnlineProvider('a')), isTrue);
        expect(
            h.container.read(telemetryStreamProvider('a')).valueOrNull?.fan,
            ActuatorState.off);
      });
    });

    test('같은 값의 텔레메트리가 또 와도 다시 계산하지 않는다', () {
      _run((h) {
        h.set('a', reading());
        h.listen();
        final before = h.builds;
        h.emit('a', reading());
        h.emit('a', reading(relay: ActuatorState.on));
        expect(h.builds, before);
        h.emit('a', reading(fan: ActuatorState.on));
        expect(h.builds, greaterThan(before));
      });
    });

    test('새 보고가 없어도 끝 시각이 지나면 실행에서 빠진다', () {
      _run((h) {
        for (final id in ['a', 'b']) {
          h.set(id, reading(fan: ActuatorState.on),
              _activity(run: 'r1', duration: _h2));
        }
        h.listen();
        expect(currentBulkRun(h.targets)!.memberIds, ['a', 'b']);
        h.async.elapse(const Duration(minutes: 59));
        expect(currentBulkRun(h.targets), isNotNull);
        h.async.elapse(const Duration(minutes: 2));
        expect(currentBulkRun(h.targets), isNull);
        // 아직 켜짐으로 보고되니 켜짐이고, 끝 시각은 '계속'으로 바꾸지 않는다.
        expect(h.targets.first.group, TargetGroup.on);
        expect(h.targets.first.endsAt, _now.add(const Duration(hours: 1)));
      }, order: ['a', 'b']);
    });
  });
}

const _hub = {'hub': true, 'fan2_timer_max_ms': 43200000};

Device _device(String id, Map<String, dynamic>? caps) => Device(
    id: id,
    ownerId: null,
    enclosureId: null,
    name: '기기 $id',
    isOnline: true,
    lastSeenAt: null,
    capabilities: caps);

/// 1시간 전에 낸 켜기.
ActuatorActivity _activity(
        {ActivityOrigin origin = ActivityOrigin.bulk,
        String? run,
        Duration? duration}) =>
    ActuatorActivity(
        turnedOn: true,
        origin: origin,
        originId: run,
        issuedAt: _now.subtract(const Duration(hours: 1)),
        duration: duration);

void _run(
  void Function(_Harness h) body, {
  List<String> order = const ['a'],
  Map<String, Map<String, dynamic>> caps = const {},
}) =>
    fakeAsync((async) {
      final h = _Harness(async, order, caps);
      body(h);
      h.container.dispose();
      async.flushMicrotasks();
      expect(async.nonPeriodicTimerCount, 0, reason: 'dispose 뒤 타이머가 남았다');
    }, initialTime: _now);

/// 연결·텔레메트리·이력만 가짜이고 판정은 실제 `deviceRunStateProvider`를 지난다.
class _Harness {
  _Harness(this.async, this.order, Map<String, Map<String, dynamic>> caps) {
    container = ProviderContainer(overrides: [
      currentUserProvider.overrideWithValue(null),
      coolFanEnabledProvider.overrideWithValue(true),
      deviceListProvider.overrideWith(
          (ref) async => [for (final id in order) _device(id, caps[id] ?? _hub)]),
      homeDeviceSetsProvider.overrideWith((ref) async => [
            for (final id in order)
              EnclosureSet(
                  enclosure:
                      Enclosure(id: 'e-$id', name: '이름 $id', createdAt: _now),
                  device: _device(id, caps[id] ?? _hub),
                  camera: null,
                  pet: null),
          ]),
      moduleLinkProvider
          .overrideWith((ref, id) => link[id] ?? ModuleLink.online),
      telemetryStreamProvider.overrideWith((ref, id) async* {
        if (_readings[id] case final r?) yield r;
        yield* _telemetry.stream.where((e) => e.$1 == id).map((e) => e.$2);
      }),
      deviceActivitiesProvider.overrideWith((ref, id) async {
        historyReads++;
        if (fail) throw StateError('down');
        return _activities[id] ?? const {};
      }),
    ]);
  }

  final FakeAsync async;
  final List<String> order;
  late final ProviderContainer container;
  final link = <String, ModuleLink>{};
  final _readings = <String, TelemetryReading>{};
  final _activities = <String, Map<ScheduleDevice, ActuatorActivity>>{};
  final _telemetry =
      StreamController<(String, TelemetryReading)>.broadcast();
  bool fail = false;
  int historyReads = 0;
  int builds = 0;
  late ProviderSubscription<List<BulkTarget>> _sub;

  void set(String id, TelemetryReading r, [ActuatorActivity? fan]) {
    _readings[id] = r;
    if (fan != null) _activities[id] = {ScheduleDevice.fan: fan};
  }

  void listen([ScheduleDevice d = ScheduleDevice.fan]) {
    _sub = container.listen(bulkTargetsProvider(d), (_, __) => builds++);
    settle();
  }

  List<BulkTarget> get targets => _sub.read();
  BulkTarget get one => targets.single;

  void emit(String id, TelemetryReading r) {
    _telemetry.add((id, r));
    settle();
  }

  /// 시계를 움직이지 않고 비동기만 흘린다.
  void settle() {
    async.elapse(Duration.zero);
    async.elapse(Duration.zero);
  }
}
