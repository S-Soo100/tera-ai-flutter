// 여러 사육장에 명령을 보내고 결과를 모으는 경로(통합제어 Task 3).
//
// 전송기·저장소·확인 조회는 진짜를 쓰고 HTTP만 가짜([_World])로 바꿔, 실제로
// 나가는 INSERT 본문을 본다. 서버로는 아무것도 나가지 않는다.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:clock/clock.dart';
import 'package:easy_localization/easy_localization.dart';
// ignore: implementation_imports
import 'package:easy_localization/src/localization.dart';
// ignore: implementation_imports
import 'package:easy_localization/src/translations.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:vivanaut/core/supabase/supabase_provider.dart';
import 'package:vivanaut/features/auth/presentation/auth_providers.dart';
import 'package:vivanaut/features/home/data/fan_timer_notification_resync.dart';
import 'package:vivanaut/features/home/domain/fan_timer_duration.dart';
import 'package:vivanaut/features/home/domain/mist_duration.dart';
import 'package:vivanaut/features/home/domain/mist_lock.dart';
import 'package:vivanaut/features/home/domain/schedule_device.dart';
import 'package:vivanaut/features/home/presentation/bulk_control.dart';
import 'package:vivanaut/features/home/presentation/cage_control_actions.dart';
import 'package:vivanaut/features/home/presentation/control_pending.dart';
import 'package:vivanaut/features/home/presentation/home_control_providers.dart';
import 'package:vivanaut/features/home/presentation/widgets/control_feedback.dart';
import 'package:vivanaut/features/my_cage/domain/actuator_state.dart';
import 'package:vivanaut/features/my_cage/domain/device.dart';
import 'package:vivanaut/features/my_cage/domain/device_command.dart';
import 'package:vivanaut/features/my_cage/domain/telemetry_reading.dart';
import 'package:vivanaut/features/my_cage/presentation/supabase_module_providers.dart';
import 'package:vivanaut/features/my_cage/presentation/widgets/clip_toast.dart';
import 'package:vivanaut/shared/domain/fan_actuator.dart';
import 'package:vivanaut/shared/domain/fan_timer_notification_plan.dart';
import 'package:vivanaut/shared/services/fan_timer_notification_service.dart';
import 'package:vivanaut/shared/services/local_notifications.dart';

import 'control_sheet_fixtures.dart';

const _okStatus = (status: 'acked', result: 'ok');
const _busyStatus = (status: 'acked', result: 'busy');
const _silentStatus = (status: 'sent', result: null);

String _jwt() {
  String part(Object o) =>
      base64Url.encode(utf8.encode(jsonEncode(o))).replaceAll('=', '');
  return '${part({'alg': 'none'})}.${part({'exp': 4102444800, 'sub': 'u1'})}.x';
}

/// 로그인한 가짜 서버 + 기기들. `commands`의 INSERT·조회만 답한다.
class _World {
  _World({List<String> ids = const ['a', 'b', 'c'], this.notifs}) {
    for (final id in ids) {
      online[id] = true;
      state[id] = reading(
          fan: ActuatorState.off,
          fan2: ActuatorState.off,
          led: ActuatorState.off);
      _telemetry[id] = StreamController<TelemetryReading?>.broadcast();
    }
    final client = SupabaseClient('https://test.supabase.co', 'test-key',
        authOptions: const AuthClientOptions(autoRefreshToken: false),
        httpClient: MockClient(_handle));
    unawaited(client.auth.setInitialSession(jsonEncode({
      'access_token': _jwt(),
      'refresh_token': 'r',
      'token_type': 'bearer',
      'expires_in': 3600,
      'user': {
        'id': 'u1',
        'aud': 'authenticated',
        'created_at': '2026-01-01T00:00:00Z',
        'app_metadata': <String, dynamic>{},
        'user_metadata': <String, dynamic>{},
      },
    })));
    container = ProviderContainer(overrides: [
      currentUserProvider.overrideWithValue(null),
      currentDeviceIdProvider.overrideWith((ref) async => ids.first),
      supabaseClientProvider.overrideWithValue(client),
      moduleOnlineProvider.overrideWith((ref, id) => online[id] ?? false),
      telemetryStreamProvider.overrideWith((ref, id) {
        final out = StreamController<TelemetryReading?>()..add(state[id]);
        final sub = _telemetry[id]!.stream.listen(out.add);
        ref.onDispose(() {
          sub.cancel();
          out.close();
        });
        return out.stream;
      }),
      deviceListProvider.overrideWith((ref) async => [
            for (final id in ids)
              Device(
                  id: id,
                  ownerId: null,
                  enclosureId: null,
                  name: id,
                  isOnline: true,
                  lastSeenAt: null,
                  capabilities: {
                    'hub': true,
                    'led_dimmable': dimmable.contains(id)
                  }),
          ]),
      if (notifs case final n?)
        fanTimerNotificationServiceProvider.overrideWithValue(n),
    ]);
    // 화면이 켜 두는 구독 — 일괄 시트가 기기마다 이 셋을 본다.
    for (final id in ids) {
      container.listen(telemetryStreamProvider(id), (_, __) {});
      container.listen(moduleOnlineProvider(id), (_, __) {});
    }
    container.listen(deviceListProvider, (_, __) {});
  }

  final FanTimerNotificationService? notifs;
  final online = <String, bool>{};
  final state = <String, TelemetryReading?>{};
  final _telemetry = <String, StreamController<TelemetryReading?>>{};
  final dimmable = <String>{};

  /// 기기별 명령 처리 결과(없으면 acked/ok).
  final status = <String, ({String? status, String? result})>{};

  /// INSERT가 실패하는 기기.
  final failInsert = <String>{};

  /// 받아들인 명령을 곧바로 텔레메트리로 보고하는가.
  bool reports = true;

  /// 나간 INSERT 본문.
  final inserts = <Map<String, dynamic>>[];

  /// `commands` 이력(최신이 뒤).
  final history = <Map<String, dynamic>>[];

  /// 이력 조회(확인 조회는 빼고) 횟수. [historyGate]가 있으면 거기서 멈춘다.
  int historyReads = 0;
  Completer<void>? historyGate;
  bool Function(Map<String, String> query)? failHistory;

  late final ProviderContainer container;

  List<String> get actions =>
      [for (final i in inserts) '${i['device_id']}:${i['action']}'];

  void report(String id, TelemetryReading r) {
    state[id] = r;
    _telemetry[id]!.add(r);
  }

  void addHistory(String deviceId, String action,
      {String source = 'manual',
      String? sourceId,
      Duration? duration,
      Duration ago = Duration.zero,
      String? status = 'acked',
      String? result = 'ok'}) {
    history.add({
      'id': 'h${history.length}',
      'device_id': deviceId,
      'issued_by': 'u1',
      'action': action,
      'payload':
          duration == null ? null : {'duration_ms': duration.inMilliseconds},
      'status': status,
      'result': result,
      'issued_at': clock.now().subtract(ago).toUtc().toIso8601String(),
      'source': source,
      'source_id': sourceId,
    });
  }

  Future<http.Response> _handle(http.Request req) async {
    http.Response json(Object? body, [int code = 200]) =>
        http.Response(jsonEncode(body), code,
            request: req, headers: {'content-type': 'application/json'});
    if (req.url.path != '/rest/v1/commands') {
      throw StateError('예상 밖 요청 ${req.url}');
    }
    if (req.method == 'POST') {
      final body = jsonDecode(req.body) as Map<String, dynamic>;
      final id = body['device_id'] as String;
      if (failInsert.contains(id)) return json({'message': 'down'}, 500);
      inserts.add(body);
      final s = status[id] ?? _okStatus;
      final ms = (body['payload'] as Map?)?['duration_ms'] as int?;
      addHistory(id, body['action'] as String,
          source: body['source'] as String? ?? 'manual',
          sourceId: body['source_id'] as String?,
          duration: ms == null ? null : Duration(milliseconds: ms),
          status: s.status,
          result: s.result);
      if (reports && s == _okStatus) _applyReport(id, body['action'] as String);
      return json(history.last, 201);
    }
    final q = req.url.queryParameters;
    if (q['id'] case final id?) {
      return json([
        for (final r in history)
          if (id == 'eq.${r['id']}') r
      ]);
    }
    historyReads++;
    if (historyGate case final gate?) await gate.future;
    if (failHistory?.call(q) ?? false) return json({'message': 'down'}, 500);
    final limit = int.tryParse(q['limit'] ?? '') ?? 1000;
    bool matches(String column, Object? value) {
      final f = q[column];
      if (f == null) return true;
      if (f.startsWith('eq.')) return f == 'eq.$value';
      return RegExp('[(,"]$value[,)"]').hasMatch(f);
    }

    final sorted = [...history]..sort((x, y) =>
        (y['issued_at'] as String).compareTo(x['issued_at'] as String));
    return json([
      for (final r in sorted)
        if (['device_id', 'action', 'source_id'].every((c) => matches(c, r[c])))
          r
    ].take(limit).toList());
  }

  void _applyReport(String id, String action) {
    final t = state[id];
    ActuatorState next(String wire, ActuatorState? now) =>
        action == '${wire}_on'
            ? ActuatorState.on
            : action == '${wire}_off'
                ? ActuatorState.off
                : now ?? ActuatorState.unavailable;
    report(
        id,
        reading(
            fan: next('fan', t?.fan),
            fan2: next('fan2', t?.fan2),
            led: next('led', t?.led)));
  }
}

/// 플러그인을 부르지 않는 알림 서비스 — 알림을 보지 않는 테스트용.
class _SilentNotifs extends NoopTimerNotifs {
  @override
  Future<void> resyncTimer(String deviceId,
      {DateTime? endsAt,
      int? minutes,
      FanActuator actuator = FanActuator.ventilation}) async {}
  @override
  Future<void> scheduleRun(String runId,
      {required String deviceId,
      required DateTime endsAt,
      required int minutes,
      required FanActuator actuator,
      bool askPermission = false}) async {}
  @override
  Future<void> cancelRun(String runId) async {}
}

class _SentNotifs extends _SilentNotifs {
  final commands = <(String, String, int?)>[];
  @override
  Future<void> onFanCommandSent(
      String deviceId, String action, int? durationMs) async {
    commands.add((deviceId, action, durationMs));
  }
}

/// 화면 없이 안내를 기록한다. [undo]는 '실행 취소'를 누른다.
class _RecFeedback extends ControlFeedback {
  _RecFeedback() : super(null);
  final shown = <String>[];
  VoidCallback? undo;

  @override
  VoidCallback show(String text,
      {String? actionLabel,
      VoidCallback? onAction,
      Duration duration = const Duration(seconds: 4)}) {
    shown.add(text);
    if (onAction != null) undo = onAction;
    return () {};
  }

  @override
  void toast(String text, {String icon = 'redesign_v2/check'}) =>
      shown.add(text);
}

const _names = {
  'a': '크랑이네 사육장',
  'b': '레오파드 사육장',
  'c': '거실',
  'd': '4번 사육장',
  'e': '베란다',
};
String _nameOf(String id) => _names[id]!;

/// 가짜 시간 안에서 [body]를 돌리고, 끝나면 남은 일을 흘려보낸 뒤 닫는다.
void _run(void Function(FakeAsync async, _World w, BulkControl bulk) body,
        {List<String> ids = const ['a', 'b', 'c'],
        FanTimerNotificationService? notifs}) =>
    fakeAsync((async) {
      final w = _World(ids: ids, notifs: notifs ?? _SilentNotifs());
      async.elapse(const Duration(milliseconds: 10));
      body(async, w, w.container.read(bulkControlProvider));
      async.elapse(const Duration(seconds: 45));
      w.container.dispose();
      async.elapse(const Duration(seconds: 1));
    });

/// [future]가 [within] 안에 끝난 값. 안 끝났으면 실패.
T _get<T>(FakeAsync async, Future<T> future,
    {Duration within = const Duration(seconds: 12)}) {
  T? value;
  var done = false;
  unawaited(future.then((v) {
    value = v;
    done = true;
  }));
  async.elapse(within);
  expect(done, isTrue, reason: '${within.inSeconds}초 안에 끝나지 않았다');
  return value as T;
}

/// 앱처럼 컨테이너가 화면보다 오래 사는 구성. 화면 하나를 띄우고 context를 준다.
Future<BuildContext> _pumpHost(WidgetTester tester, _World w) async {
  late BuildContext ctx;
  await tester.pumpWidget(UncontrolledProviderScope(
      container: w.container,
      child: MaterialApp(home: Scaffold(body: Builder(builder: (c) {
        ctx = c;
        return const SizedBox();
      })))));
  await tester.pump();
  await tester.pump();
  return ctx;
}

/// 남은 안내·확인 타이머를 흘려보내고 컨테이너를 닫는다.
Future<void> _drain(WidgetTester tester, _World w) async {
  await tester.pump(const Duration(seconds: 45));
  dismissClipToast();
  await tester.pumpWidget(const SizedBox());
  w.container.dispose();
  await tester.pump(const Duration(seconds: 1));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() {
    final ko = jsonDecode(File('assets/l10n/ko.json').readAsStringSync())
        as Map<String, dynamic>;
    EasyLocalization.logger.enableBuildModes = [];
    Localization.load(const Locale('ko'), translations: Translations(ko));
  });

  group('단일 경로는 그대로다', () {
    testWidgets('거절 안내는 이력 재조회를 기다리지 않는다', (tester) async {
      final w = _World(notifs: _SilentNotifs())
        ..status['a'] = _busyStatus
        ..historyGate = Completer<void>();
      final ctx = await _pumpHost(tester, w);
      bool? sent;
      unawaited(sendCageCommandWith(
              w.container, ControlFeedback.of(ctx), 'a', CommandAction.fanOn,
              device: ScheduleDevice.fan, expectOn: true)
          .then((v) => sent = v));
      await tester
          .pump(kControlPollInterval + const Duration(milliseconds: 50));
      await tester.pump();
      expect(find.text('module_command_busy'.tr()), findsOneWidget);
      expect(w.container.read(controlPendingProvider('a')), isNull);
      expect(sent, isNull, reason: '반환은 지금처럼 뒷정리 뒤');
      w.historyGate!.complete();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(sent, isFalse);
      await _drain(tester, w);
    });

    testWidgets('받아들이면 true이고 안내 없음, 본문에 출처 키가 없다', (tester) async {
      final w = _World(notifs: _SilentNotifs());
      final ctx = await _pumpHost(tester, w);
      bool? sent;
      unawaited(sendCageCommandWith(
              w.container, ControlFeedback.of(ctx), 'a', CommandAction.fanOn,
              device: ScheduleDevice.fan, expectOn: true)
          .then((v) => sent = v));
      await tester.pump(const Duration(milliseconds: 50));
      await tester.pump(const Duration(milliseconds: 50));
      expect(sent, isTrue);
      expect(find.byKey(const Key('control_feedback_bar')), findsNothing);
      expect(w.inserts.single,
          {'device_id': 'a', 'issued_by': 'u1', 'action': 'fan_on'});
      await _drain(tester, w);
    });

    testWidgets('이미 확인 대기 중이면 false, 전송도 안내도 없다', (tester) async {
      final w = _World(notifs: _SilentNotifs());
      final ctx = await _pumpHost(tester, w);
      w.container
          .read(controlPendingProvider('a').notifier)
          .begin(ScheduleDevice.led, null);
      final sent = await sendCageCommandWith(
          w.container, ControlFeedback.of(ctx), 'a', CommandAction.fanOn,
          device: ScheduleDevice.fan, expectOn: true);
      await tester.pump();
      expect(sent, isFalse);
      expect(w.inserts, isEmpty);
      expect(find.byKey(const Key('control_feedback_bar')), findsNothing);
      expect(w.container.read(controlPendingProvider('a'))?.device,
          ScheduleDevice.led,
          reason: '남의 대기를 풀지 않는다');
      await _drain(tester, w);
    });

    testWidgets('전송 실패는 false + 전송 실패 문구, 이력은 다시 읽지 않는다', (tester) async {
      final w = _World(notifs: _SilentNotifs())..failInsert.add('a');
      final ctx = await _pumpHost(tester, w);
      bool? sent;
      unawaited(sendCageCommandWith(
              w.container, ControlFeedback.of(ctx), 'a', CommandAction.fanOn,
              device: ScheduleDevice.fan, expectOn: true)
          .then((v) => sent = v));
      await tester.pump(const Duration(milliseconds: 50));
      await tester.pump();
      expect(sent, isFalse);
      expect(find.text('module_command_failed'.tr()), findsOneWidget);
      expect(w.historyReads, 0);
      expect(w.container.read(controlPendingProvider('a')), isNull);
      await _drain(tester, w);
    });

    for (final (name, status, fail, key) in [
      ('성공', _okStatus, false, 'home_mist_done_toast'),
      ('busy', _busyStatus, false, 'module_command_busy'),
      ('무응답', _silentStatus, false, 'home_mist_unconfirmed'),
      ('전송 실패', _okStatus, true, 'home_mist_failed_toast'),
    ]) {
      testWidgets('sendMistWith $name 문구', (tester) async {
        final w = _World(notifs: _SilentNotifs())..status['a'] = status;
        if (fail) w.failInsert.add('a');
        final ctx = await _pumpHost(tester, w);
        unawaited(sendMistWith(w.container, ControlFeedback.of(ctx), 'a',
            MistDuration.threeSeconds));
        final wait = name == '무응답'
            ? kControlPollInterval * kControlConfirmPolls
            : fail
                ? Duration.zero
                : kControlPollInterval;
        await tester.pump(wait + const Duration(milliseconds: 100));
        await tester.pump();
        expect(find.text(key.tr()), findsOneWidget);
        expect(w.container.read(mistLockProvider('a')).isLocked(clock.now()),
            name == '성공' || name == '무응답');
        await _drain(tester, w);
      });
    }

    testWidgets('startFan·stopFan — 본문·안내·알림 호출', (tester) async {
      final notifs = _SentNotifs();
      final w = _World(notifs: notifs);
      late WidgetRef ref;
      late BuildContext ctx;
      await tester.pumpWidget(UncontrolledProviderScope(
          container: w.container,
          child: MaterialApp(home: Consumer(builder: (c, r, _) {
            ctx = c;
            ref = r;
            return const SizedBox();
          }))));
      await tester.pump();
      bool? started;
      unawaited(startFan(ctx, ref, 'a', FanTimerDuration.m30)
          .then((v) => started = v));
      await tester.pump(const Duration(milliseconds: 50));
      await tester.pump(const Duration(milliseconds: 50));
      expect(started, isTrue);
      expect(w.inserts.single, {
        'device_id': 'a',
        'issued_by': 'u1',
        'action': 'fan_on',
        'payload': {'duration_ms': 1800000},
      });
      expect(find.text('home_fan_started_timer'.tr(args: ['30분'])),
          findsOneWidget);
      unawaited(stopFan(ctx, ref, 'a'));
      await tester.pump(const Duration(milliseconds: 50));
      await tester.pump(const Duration(milliseconds: 50));
      expect(w.inserts.last,
          {'device_id': 'a', 'issued_by': 'u1', 'action': 'fan_off'});
      expect(
          notifs.commands, [('a', 'fan_on', 1800000), ('a', 'fan_off', null)]);
      await _drain(tester, w);
    });
  });

  group('일괄 켜기·끄기', () {
    test('환기팬 3대 — 기기마다 한 건, 시간과 실행 id가 같다', () {
      _run((async, w, bulk) {
        final r = _get(
            async,
            bulk.turnOn(ScheduleDevice.fan, ['a', 'b', 'c'],
                runId: 'r1', duration: const Duration(hours: 2)));
        expect(r.ok, ['a', 'b', 'c']);
        expect(r.failed, isEmpty);
        expect(w.inserts, [
          for (final id in ['a', 'b', 'c'])
            {
              'device_id': id,
              'issued_by': 'u1',
              'action': 'fan_on',
              'payload': {'duration_ms': 7200000},
              'source': 'manual',
              'source_id': 'r1',
            }
        ]);
      });
    });

    test("'계속'이면 본문에 시간 키가 없다", () {
      _run((async, w, bulk) {
        _get(async, bulk.turnOn(ScheduleDevice.fan, ['a'], runId: 'r1'));
        expect(w.inserts.single.containsKey('payload'), isFalse);
      });
    });

    test('한 대가 busy여도 나머지는 성공', () {
      _run((async, w, bulk) {
        w.status['b'] = _busyStatus;
        final r = _get(async,
            bulk.turnOn(ScheduleDevice.fan, ['a', 'b', 'c'], runId: 'r1'));
        expect(r.ok, ['a', 'c']);
        expect(r.failed, {'b': ControlOutcome.busy});
      });
    });

    test('한 대의 전송이 실패해도 나머지 전송과 확인이 끝난다', () {
      _run((async, w, bulk) {
        w
          ..failInsert.add('b')
          ..reports = false; // 나머지가 확인을 끝까지 기다리게
        final r = _get(async,
            bulk.turnOn(ScheduleDevice.fan, ['a', 'b', 'c'], runId: 'r1'));
        expect(r.failed, {'b': ControlOutcome.notSent});
        expect(r.ok, ['a', 'c']);
        for (final id in ['a', 'b', 'c']) {
          expect(w.container.read(controlPendingProvider(id)), isNull);
        }
      });
    });

    test('응답이 없으면 성공으로 세지 않는다', () {
      _run((async, w, bulk) {
        w.status['c'] = _silentStatus;
        final r = _get(
            async, bulk.turnOn(ScheduleDevice.fan, ['a', 'c'], runId: 'r1'));
        expect(r.ok, ['a']);
        expect(r.failed, {'c': ControlOutcome.unconfirmed});
      });
    });

    test('이미 확인 대기 중인 기기는 locked이고 보내지 않는다', () {
      _run((async, w, bulk) {
        w.container
            .read(controlPendingProvider('b').notifier)
            .begin(ScheduleDevice.led, true);
        final r = _get(
            async, bulk.turnOn(ScheduleDevice.fan, ['a', 'b'], runId: 'r1'));
        expect(r.ok, ['a']);
        expect(r.failed, {'b': ControlOutcome.locked});
        expect(w.actions, ['a:fan_on']);
        expect(w.container.read(controlPendingProvider('b'))?.device,
            ScheduleDevice.led);
        final off = _get(async, bulk.turnOff(ScheduleDevice.fan, ['b']));
        expect(off.failed, {'b': ControlOutcome.locked});
        expect(w.actions, ['a:fan_on']);
      });
    });

    test('분무 실행 취소 창이 떠 있는 기기도 locked — 분무가 삼켜지지 않게', () {
      _run((async, w, bulk) {
        w.container.read(mistPendingProvider('b').notifier).state = true;
        final r = _get(
            async, bulk.turnOn(ScheduleDevice.fan, ['a', 'b'], runId: 'r1'));
        expect(r.failed, {'b': ControlOutcome.locked});
        expect(w.actions, ['a:fan_on']);
      });
    });

    test('연결이 끊긴 기기에는 켜기도 끄기도 보내지 않는다', () {
      _run((async, w, bulk) {
        w.online['c'] = false;
        w.container.invalidate(moduleOnlineProvider('c'));
        final on = _get(
            async, bulk.turnOn(ScheduleDevice.fan, ['a', 'c'], runId: 'r1'));
        expect(on.ok, ['a']);
        expect(on.offline, ['c']);
        final off = _get(async, bulk.turnOff(ScheduleDevice.fan, ['a', 'c']));
        expect(off.ok, ['a']);
        expect(off.offline, ['c']);
        expect(w.actions, ['a:fan_on', 'a:fan_off']);
      });
    });

    test('끄기 본문에는 출처 키가 없다', () {
      _run((async, w, bulk) {
        w.report('a', reading(fan: ActuatorState.on));
        async.elapse(const Duration(milliseconds: 10));
        final r = _get(async, bulk.turnOff(ScheduleDevice.fan, ['a']));
        expect(r.ok, ['a']);
        expect(w.inserts.single,
            {'device_id': 'a', 'issued_by': 'u1', 'action': 'fan_off'});
      });
    });

    test('켜진 환기팬은 상태가 안 바뀌므로 수락만으로 확인한다', () {
      _run((async, w, bulk) {
        w
          ..report('a', reading(fan: ActuatorState.on))
          ..reports = false;
        async.elapse(const Duration(milliseconds: 10));
        final r = _get(
            async,
            bulk.turnOn(ScheduleDevice.fan, ['a'],
                runId: 'r1', duration: const Duration(minutes: 30)),
            within: const Duration(milliseconds: 1500));
        expect(r.ok, ['a']);
      });
    });

    test('켜진 온열 매트에는 보내지 않고 skipped', () {
      _run((async, w, bulk) {
        w.report('b', reading(fan2: ActuatorState.on));
        async.elapse(const Duration(milliseconds: 10));
        final r = _get(
            async,
            bulk.turnOn(ScheduleDevice.cool, ['a', 'b'],
                runId: 'r1', duration: const Duration(hours: 6)));
        expect(r.ok, ['a']);
        expect(r.skipped, ['b']);
        expect(r.failed, isEmpty);
        expect(w.actions, ['a:fan2_on']);
        expect(w.inserts.single['payload'], {'duration_ms': 21600000});
      });
    });

    test('켜져 있는지 모르는 온열 매트에는 보내지 않고 이유를 남긴다', () {
      _run((async, w, bulk) {
        w
          ..report('b', reading(fan2: ActuatorState.unavailable))
          ..state['c'] = null;
        w.container.invalidate(telemetryStreamProvider('c'));
        async.elapse(const Duration(milliseconds: 10));
        final r = _get(async,
            bulk.turnOn(ScheduleDevice.cool, ['a', 'b', 'c'], runId: 'r1'));
        expect(r.ok, ['a']);
        expect(r.failed, {
          'b': ControlOutcome.stateUnknown,
          'c': ControlOutcome.stateUnknown,
        });
        expect(r.skipped, isEmpty);
        expect(w.actions, ['a:fan2_on']);
      });
    });

    test('상태를 몰라도 온열 매트 끄기는 보낸다', () {
      _run((async, w, bulk) {
        w.state['a'] = null;
        w.container.invalidate(telemetryStreamProvider('a'));
        async.elapse(const Duration(milliseconds: 10));
        final r = _get(async, bulk.turnOff(ScheduleDevice.cool, ['a']));
        expect(r.ok, ['a']);
        expect(w.actions, ['a:fan2_off']);
      });
    });

    test('LED에는 시간을 싣지 않고, 밝기는 되는 보드에만 싣는다', () {
      _run((async, w, bulk) {
        w.dimmable.add('b');
        w.container.invalidate(deviceListProvider);
        async.elapse(const Duration(milliseconds: 10));
        final r = _get(
            async,
            bulk.turnOn(ScheduleDevice.led, ['a', 'b'],
                runId: 'r1',
                duration: const Duration(hours: 1),
                brightness: 40));
        expect(r.ok, ['a', 'b']);
        expect(w.inserts[0].containsKey('payload'), isFalse);
        expect(w.inserts[1]['payload'], {'brightness': 40});
        expect(w.inserts.map((i) => i['action']), everyElement('led_on'));
      });
    });

    test('일괄로 켜고 끌 수 없는 기능과 0 이하의 시간은 보내기 전에 막는다', () {
      _run((async, w, bulk) {
        for (final d in [ScheduleDevice.heater, ScheduleDevice.mist]) {
          expect(() => bulk.turnOn(d, ['a'], runId: 'r1'), throwsArgumentError);
          expect(() => bulk.turnOff(d, ['a']), throwsArgumentError);
        }
        expect(
            () => bulk.turnOn(ScheduleDevice.cool, ['a'],
                runId: 'r1', duration: Duration.zero),
            throwsArgumentError);
        async.elapse(const Duration(seconds: 1));
        expect(w.inserts, isEmpty);
      });
    });

    test('같은 기기를 두 번 넘겨도 한 번만 보낸다', () {
      _run((async, w, bulk) {
        final r = _get(
            async, bulk.turnOn(ScheduleDevice.fan, ['a', 'a'], runId: 'r1'));
        expect(r.ok, ['a']);
        expect(w.inserts, hasLength(1));
      });
    });

    test('결과는 이력 재조회를 기다리지 않는다', () {
      _run((async, w, bulk) {
        w.historyGate = Completer<void>();
        final r = _get(
            async, bulk.turnOn(ScheduleDevice.fan, ['a', 'b'], runId: 'r1'),
            within: const Duration(milliseconds: 100));
        expect(r.ok, ['a', 'b']);
        w.historyGate!.complete();
      });
    });

    test('이력 재조회는 기기마다 한 번이다 — 대수의 제곱으로 늘지 않는다', () {
      _run((async, w, bulk) {
        _get(
            async,
            bulk.turnOn(ScheduleDevice.fan, ['a', 'b', 'c', 'd', 'e'],
                runId: 'r1', duration: const Duration(hours: 1)));
        // 기기 5 × (환기팬·매트) + 묶음 구성원 1.
        expect(w.historyReads, 11);
      }, ids: ['a', 'b', 'c', 'd', 'e']);
    });

    testWidgets('도중에 화면이 닫혀도 끝까지 확인하고 예외가 없다', (tester) async {
      final w = _World(notifs: _SilentNotifs())
        ..reports = false
        ..status['b'] = _silentStatus;
      final ctx = await _pumpHost(tester, w);
      final feedback = ControlFeedback.of(ctx);
      BulkResult? r;
      unawaited(w.container
          .read(bulkControlProvider)
          .turnOn(ScheduleDevice.fan, ['a', 'b'], runId: 'r1')
          .then((v) => r = v));
      BulkResult? mist;
      unawaited(w.container
          .read(bulkControlProvider)
          .mist(feedback, ['c'], MistDuration.threeSeconds, nameOf: _nameOf)
          .then((v) => mist = v));
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 15));
      expect(tester.takeException(), isNull);
      expect(r?.ok, ['a']);
      expect(r?.failed, {'b': ControlOutcome.unconfirmed});
      expect(mist?.ok, ['c']);
      await _drain(tester, w);
    });

    test('컨테이너까지 닫혀도 처리되지 않은 예외가 없다', () {
      fakeAsync((async) {
        final w = _World(notifs: _SilentNotifs())..reports = false;
        async.elapse(const Duration(milliseconds: 10));
        var done = false;
        unawaited(w.container
            .read(bulkControlProvider)
            .turnOn(ScheduleDevice.fan, ['a', 'b'], runId: 'r1')
            .then((_) => done = true));
        async.elapse(const Duration(milliseconds: 500));
        w.container.dispose();
        async.elapse(const Duration(seconds: 15));
        expect(done, isTrue);
      });
    });
  });

  group('sendCageCommandQuiet', () {
    test('실행 id가 있을 때만 출처 키를 싣는다', () {
      _run((async, w, _) {
        final a = _get(
            async,
            sendCageCommandQuiet(w.container, 'a', CommandAction.fanOn,
                device: ScheduleDevice.fan, expectOn: true, sourceId: 'r1'));
        final b = _get(
            async,
            sendCageCommandQuiet(w.container, 'b', CommandAction.fanOn,
                device: ScheduleDevice.fan, expectOn: true));
        expect((a, b), (ControlOutcome.ok, ControlOutcome.ok));
        expect(w.inserts[0]['source'], kBulkCommandSource);
        expect(w.inserts[0]['source_id'], 'r1');
        expect(w.inserts[1].keys, ['device_id', 'issued_by', 'action']);
      });
    });

    test('전송 실패는 notSent, 대기 중이면 locked', () {
      _run((async, w, _) {
        w.failInsert.add('a');
        Future<ControlOutcome> send(String id) =>
            sendCageCommandQuiet(w.container, id, CommandAction.fanOff,
                device: ScheduleDevice.fan, expectOn: false);
        expect(_get(async, send('a')), ControlOutcome.notSent);
        w.container
            .read(controlPendingProvider('b').notifier)
            .begin(ScheduleDevice.led, null);
        expect(_get(async, send('b')), ControlOutcome.locked);
        expect(w.inserts, isEmpty);
      });
    });

    test('새 결과의 문구 — 단일 경로에서 locked는 조용하다', () {
      expect(controlOutcomeMessageKey(ControlOutcome.notSent),
          'module_command_failed');
      expect(controlOutcomeMessageKey(ControlOutcome.locked), isNull);
    });
  });

  group('일괄 분무', () {
    test('2초 안에 취소하면 아무것도 나가지 않고 null', () {
      _run((async, w, bulk) {
        final f = _RecFeedback();
        BulkResult? r;
        var done = false;
        unawaited(bulk
            .mist(f, ['a', 'b'], MistDuration.fiveSeconds, nameOf: _nameOf)
            .then((v) {
          r = v;
          done = true;
        }));
        async.elapse(const Duration(milliseconds: 1500));
        expect(w.inserts, isEmpty);
        for (final id in ['a', 'b']) {
          expect(w.container.read(mistPendingProvider(id)), isTrue);
        }
        f.undo!();
        async.elapse(const Duration(seconds: 5));
        expect((done, r), (true, null));
        expect(w.inserts, isEmpty);
        for (final id in ['a', 'b']) {
          expect(w.container.read(mistPendingProvider(id)), isFalse);
        }
        expect(f.shown,
            ['home_mist_pending'.tr(), 'home_mist_cancelled_toast'.tr()]);
      });
    });

    test('5대 — 분무 한 건씩, 끄기 0건, 결과 안내 1번', () {
      _run((async, w, bulk) {
        final f = _RecFeedback();
        final ids = _names.keys.toList();
        final r = _get(async,
            bulk.mist(f, ids, MistDuration.fiveSeconds, nameOf: _nameOf));
        expect(r?.ok, ids);
        expect(w.actions, [for (final id in ids) '$id:mist']);
        expect(w.inserts.map((i) => i['payload']),
            everyElement({'duration_ms': 5000}));
        expect(w.inserts.any((i) => i.containsKey('source_id')), isFalse);
        expect(f.shown, ['home_mist_pending'.tr(), '분무가 실행되었습니다']);
        for (final id in ids) {
          expect(w.container.read(mistPendingProvider(id)), isFalse);
        }
      }, ids: _names.keys.toList());
    });

    test('한 대가 응답이 없으면 이름과 이유를 밝히고 30초 잠근다', () {
      _run((async, w, bulk) {
        w.status['c'] = _silentStatus;
        final f = _RecFeedback();
        final ids = _names.keys.toList();
        final r = _get(async,
            bulk.mist(f, ids, MistDuration.threeSeconds, nameOf: _nameOf));
        expect(r?.failed, {'c': ControlOutcome.unconfirmed});
        expect(f.shown.last, '4대 분무 · 확인 필요: 거실(응답 늦음)');
        expect(f.shown, hasLength(2));
        expect(w.container.read(mistLockProvider('a')).isLocked(clock.now()),
            isFalse);
        expect(w.container.read(mistLockProvider('c')).isLocked(clock.now()),
            isTrue);
      }, ids: _names.keys.toList());
    });

    test('이름을 모르면 대수로 말한다', () {
      _run((async, w, bulk) {
        w
          ..status['b'] = _busyStatus
          ..status['c'] = _busyStatus;
        final f = _RecFeedback();
        _get(async, bulk.mist(f, ['a', 'b', 'c'], MistDuration.threeSeconds));
        expect(f.shown.last, '1대 분무 · 확인 필요: 2대(거절됨)');
      });
    });

    test('잠긴 기기는 건너뛰고, 대기 중·끊긴 기기는 이유를 밝힌다', () {
      _run((async, w, bulk) {
        w.container.read(mistLockProvider('b').notifier).state =
            MistLock(lockedUntil: clock.now().add(const Duration(minutes: 1)));
        w.container
            .read(controlPendingProvider('c').notifier)
            .begin(ScheduleDevice.fan, true);
        w.online['d'] = false;
        w.container.invalidate(moduleOnlineProvider('d'));
        final f = _RecFeedback();
        final r = _get(
            async,
            bulk.mist(f, ['a', 'b', 'c', 'd'], MistDuration.threeSeconds,
                nameOf: _nameOf));
        expect(r?.ok, ['a']);
        expect(r?.skipped, ['b']);
        expect(r?.failed, {'c': ControlOutcome.locked});
        expect(r?.offline, ['d']);
        expect(w.actions, ['a:mist']);
        expect(
            f.shown.last,
            '1대 분무 · 확인 필요: 거실(다른 제어 처리 중), 4번 사육장(연결 끊김)'
            ' · 그대로 둠: 레오파드 사육장');
      }, ids: ['a', 'b', 'c', 'd']);
    });

    test('보낼 기기가 없으면 실행 취소 창 없이 바로 알린다', () {
      _run((async, w, bulk) {
        w.online['a'] = false;
        w.container.invalidate(moduleOnlineProvider('a'));
        final f = _RecFeedback();
        final r = _get(async,
            bulk.mist(f, ['a'], MistDuration.threeSeconds, nameOf: _nameOf),
            within: const Duration(milliseconds: 100));
        expect(r?.offline, ['a']);
        expect(f.shown, ['확인 필요: 크랑이네 사육장(연결 끊김)']);
      });
    });
  });

  group('안내 문구', () {
    BulkResult result({
      List<String> ok = const [],
      Map<String, ControlOutcome> failed = const {},
      List<String> skipped = const [],
      List<String> offline = const [],
    }) =>
        BulkResult(ok: ok, failed: failed, skipped: skipped, offline: offline);
    String on(BulkResult r) => bulkResultMessage(r, on: true, nameOf: _nameOf);
    String off(BulkResult r) =>
        bulkResultMessage(r, on: false, nameOf: _nameOf);

    test('일부 실패', () {
      expect(
          on(result(
              ok: ['a', 'c', 'd', 'e'],
              failed: {'b': ControlOutcome.unconfirmed})),
          '4대 켜짐 · 확인 필요: 레오파드 사육장(응답 늦음)');
      expect(off(result(ok: ['a', 'b', 'd'], offline: ['c'])),
          '3대 꺼짐 · 확인 필요: 거실(연결 끊김)');
    });

    test('모두 성공·모두 실패·그대로 둠', () {
      expect(on(result(ok: ['a', 'b', 'c', 'd', 'e'])), '5대 켜짐');
      expect(off(result(ok: ['a', 'b', 'c', 'd', 'e'])), '5대 꺼짐');
      expect(
          on(result(failed: {
            'a': ControlOutcome.busy,
            'b': ControlOutcome.noResponse
          })),
          '확인 필요: 크랑이네 사육장(거절됨), 레오파드 사육장(응답 늦음)');
      expect(on(result(ok: ['a'], skipped: ['c'])), '1대 켜짐 · 그대로 둠: 거실');
      expect(on(result(skipped: ['c'])), '그대로 둠: 거실');
    });

    test('이유는 결과마다 정해져 있다', () {
      const reasons = {
        ControlOutcome.unconfirmed: '응답 늦음',
        ControlOutcome.noResponse: '응답 늦음',
        ControlOutcome.busy: '거절됨',
        ControlOutcome.rejected: '거절됨',
        ControlOutcome.notSent: '전송 실패',
        ControlOutcome.locked: '다른 제어 처리 중',
        ControlOutcome.stateUnknown: '상태 모름',
      };
      expect(reasons.keys.toSet(),
          ControlOutcome.values.toSet()..remove(ControlOutcome.ok));
      reasons.forEach((o, text) =>
          expect(on(result(failed: {'c': o})), '확인 필요: 거실($text)'));
    });
  });

  group('완료 알림', () {
    const channel = MethodChannel('dexterous.com/flutter/local_notifications');
    final runId = notificationIdFor('run:r1');

    /// 지금 걸려 있는 알림: id → 인자.
    late Map<int, Map<Object?, Object?>> alarms;

    setUp(() async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      AndroidFlutterLocalNotificationsPlugin.registerWith();
      alarms = {};
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'zonedSchedule') {
          final args = call.arguments as Map<Object?, Object?>;
          alarms[args['id'] as int] = args;
        } else if (call.method == 'cancel') {
          alarms.remove((call.arguments as Map<Object?, Object?>)['id']);
        }
        return switch (call.method) {
          'initialize' => true,
          'canScheduleExactNotifications' => false,
          _ => null,
        };
      });
      // 시간대 조회는 실제 채널을 타서 가짜 시간 안에서는 끝나지 않는다.
      await LocalNotifications.instance.ensureInitialized();
    });
    tearDown(() {
      debugDefaultTargetPlatformOverride = null;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    });

    void run(void Function(FakeAsync, _World, BulkControl) body) =>
        _run(body, notifs: FanTimerNotificationService());
    Future<void> resync(_World w, List<String> ids) =>
        FanTimerNotificationResync(w.container.read(supabaseClientProvider),
                FanTimerNotificationService())
            .run(ids);
    BulkResult start(FakeAsync async, BulkControl bulk, List<String> ids,
            {Duration? duration = const Duration(hours: 2)}) =>
        _get(
            async,
            bulk.turnOn(ScheduleDevice.fan, ids,
                runId: 'r1', duration: duration));
    DateTime alarmTime(int id) =>
        // 시간대 이름(UTC)은 따로 실려 온다.
        DateTime.parse('${alarms[id]!['scheduledDateTime']}Z');

    test('같은 실행의 2시간 타이머 3대 → 알림 1건', () {
      run((async, w, bulk) {
        start(async, bulk, ['a', 'b', 'c']);
        expect(alarms.keys, [runId]);
        expect(alarms[runId]!['payload'], 'fan:a');
        expect(alarms[runId]!['body'], contains('120분'));
      });
    });

    test('개별 타이머가 있던 기기는 옛 알림을 내린다', () {
      run((async, w, bulk) {
        w.addHistory('a', 'fan_on',
            duration: const Duration(minutes: 30),
            ago: const Duration(minutes: 1));
        _get(async, resync(w, ['a']));
        expect(alarms.keys, [notificationIdFor('a')]);
        start(async, bulk, ['a', 'b']);
        expect(alarms.keys, [runId]);
      });
    });

    test('한 대만 끄면 남은 기기의 알림이 남고, 모두 끄면 내린다', () {
      run((async, w, bulk) {
        start(async, bulk, ['a', 'b', 'c']);
        _get(async, bulk.turnOff(ScheduleDevice.fan, ['a']));
        expect(alarms.keys, [runId]);
        // 개별 시트에서 끈 경우도 같다.
        _get(
            async,
            sendCageCommandQuiet(w.container, 'b', CommandAction.fanOff,
                device: ScheduleDevice.fan, expectOn: false));
        expect(alarms.keys, [runId]);
        _get(async, bulk.turnOff(ScheduleDevice.fan, ['c']));
        expect(alarms, isEmpty);
      });
    });

    test('한꺼번에 끄면 내린다', () {
      run((async, w, bulk) {
        start(async, bulk, ['a', 'b', 'c']);
        _get(async, bulk.turnOff(ScheduleDevice.fan, ['a', 'b', 'c']));
        expect(alarms, isEmpty);
      });
    });

    test('한 대가 빠져 개별 타이머가 되면 두 알림이 따로 있다', () {
      run((async, w, bulk) {
        start(async, bulk, ['a', 'b']);
        w.addHistory('a', 'fan_on', duration: const Duration(minutes: 30));
        async.elapse(const Duration(milliseconds: 10));
        _get(async, resync(w, ['a']));
        expect(alarms.keys.toSet(), {runId, notificationIdFor('a')});
      });
    });

    test("같은 실행이 '계속'으로 바뀌면 내린다", () {
      run((async, w, bulk) {
        start(async, bulk, ['a', 'b']);
        start(async, bulk, ['a', 'b'], duration: null);
        expect(alarms, isEmpty);
      });
    });

    test('시각은 남은 구성원의 가장 늦은 끝, 문구는 가장 긴 시간', () {
      run((async, w, bulk) {
        w
          ..addHistory('a', 'fan_on',
              sourceId: 'r1',
              duration: const Duration(minutes: 60),
              ago: const Duration(minutes: 30))
          ..addHistory('b', 'fan_on',
              sourceId: 'r1',
              duration: const Duration(minutes: 40),
              ago: Duration.zero);
        final end = clock.now().add(const Duration(minutes: 40));
        _get(async, resync(w, ['a'])); // 한 대만 다시 맞춰도 전체를 본다
        expect(alarms.keys, [runId]);
        expect(alarmTime(runId).difference(end).inSeconds.abs(), lessThan(2));
        expect(alarms[runId]!['body'], contains('60분'));
      });
    });

    test('구성원 조회에 실패하면 걸린 알림을 그대로 둔다', () {
      run((async, w, bulk) {
        start(async, bulk, ['a', 'b']);
        w.failHistory = (q) => q.containsKey('source_id');
        _get(async, bulk.turnOff(ScheduleDevice.fan, ['a', 'b']));
        expect(alarms.keys, [runId]);
      });
    });

    test('구성원 한 대의 이력을 못 읽어도 그대로 둔다', () {
      run((async, w, bulk) {
        start(async, bulk, ['a', 'b']);
        w.failHistory = (q) => q['device_id'] == 'eq.b';
        _get(async, bulk.turnOff(ScheduleDevice.fan, ['a']));
        expect(alarms.keys, [runId]);
      });
    });

    test('예약이 켠 타이머는 source_id가 있어도 기기 id 그대로', () {
      run((async, w, bulk) {
        w.addHistory('a', 'fan2_on',
            source: 'schedule',
            sourceId: 'r1',
            duration: const Duration(hours: 6));
        async.elapse(const Duration(milliseconds: 10));
        _get(async, resync(w, ['a']));
        expect(alarms.keys,
            [notificationIdFor('a', actuator: FanActuator.cooling)]);
        expect(w.historyReads, 2, reason: '묶음 조회를 더 하지 않는다');
      });
    });

    test('온열 매트 묶음은 매트 문구로 한 번', () {
      run((async, w, bulk) {
        _get(
            async,
            bulk.turnOn(ScheduleDevice.cool, ['a', 'b'],
                runId: 'r1', duration: const Duration(hours: 6)));
        expect(alarms.keys, [runId]);
        expect(alarms[runId]!['title'], 'notif_cooling_timer_done_title'.tr());
      });
    });

    test('모두 거절되면 알림을 걸지 않는다', () {
      run((async, w, bulk) {
        w
          ..status['a'] = _busyStatus
          ..status['b'] = _busyStatus;
        start(async, bulk, ['a', 'b']);
        expect(alarms, isEmpty);
      });
    });
  });
}
