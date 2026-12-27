/// 예약(스케줄) 실행 시각 로컬 알림 동기화 (2026-08-25).
///
/// 예약은 서버가 실행하고 결과를 푸시(`device.action.*`)로 알린다. **푸시를
/// 받는 폰에는 걸지 않고 걸린 것도 내린다**(2026-12-27 — 같은 예약에 두 번
/// 울렸다). 푸시 등록이 확인되지 않은 폰만 예약 목록으로 **실행 시각에 맞춘
/// 반복 로컬 알림**을 건다 — daily는 매일 반복, weekly는 요일별 반복이라 앱을
/// 다시 열지 않아도 계속 울린다.
/// 스펙 전개는 순수 함수(`scheduleNotificationSpecs`), 여기는 플러그인 배선.
///
/// 동기화 시점은 `SchedulesNotifier`(목록 로드·모든 수정 경로). 전량
/// 지우고 다시 걸어 삭제·수정·토글이 자연히 반영된다. 우리 것만 지우도록
/// payload에 `sched:{deviceId}` 마커를 심는다 — 팬 타이머 알림(`fan:{deviceId}`,
/// 2026-11-16 전에는 payload 없음)은 건드리지 않는다.
///
/// **알림 실패가 예약 CRUD를 막으면 안 된다** — 전부 삼키고 debugPrint만.
library;

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/timezone.dart' as tz;

import '../../../shared/services/local_notifications.dart';
import '../domain/all_schedules.dart';
import '../domain/schedule.dart';
import '../domain/schedule_notification_plan.dart';

/// iOS가 대기시켜 주는 로컬 알림은 앱마다 64개다. 넘치면 오류 없이 버려진다. 예약
/// 알림은 이만큼만 걸고 나머지 자리는 타이머 완료 알림에 남긴다.
const kIosScheduleNotificationLimit = 50;

class ScheduleNotificationSync {
  ScheduleNotificationSync({bool Function()? receivesPush})
      : _receivesPush = receivesPush ?? (() => false);

  final LocalNotifications _core = LocalNotifications.instance;

  /// 지금 이 폰이 서버 푸시를 받는가. 동기화 도중에도 바뀐다.
  final bool Function() _receivesPush;

  Future<void> _queue = Future.value();

  /// 알림을 걸고 내리는 일은 한 번에 하나씩 한다. 겹치면 내린 알림을 다른 쪽이
  /// 다시 건다. [job]은 던지지 않아야 한다.
  Future<T> _enqueue<T>(Future<T> Function() job) {
    final result = _queue.then((_) => job());
    _queue = result.then((_) {});
    return result;
  }

  /// 예약 알림(`sched:`)을 모두 내린다. 팬 타이머 알림은 그대로 둔다.
  Future<void> cancelSchedules() => _enqueue(() async {
        try {
          await _cancelSchedules();
        } catch (e, st) {
          debugPrint('[sched-notif] cancel failed: $e\n$st');
        }
      });

  Future<void> _cancelSchedules() async {
    await _core.ensurePluginReady();
    final plugin = _core.plugin;
    for (final p in await plugin.pendingNotificationRequests()) {
      if (p.payload?.startsWith('sched:') ?? false) {
        await plugin.cancel(id: p.id);
      }
    }
  }

  /// 푸시를 받는 폰이면 [register] 대신 모두 내린다. 거는 도중 등록됐으면 이미
  /// 건 것까지 내린다.
  Future<void> _syncUnlessPush(Future<void> Function() register) async {
    if (!_receivesPush()) await register();
    if (_receivesPush()) await _cancelSchedules();
  }

  /// [deviceIds]에 없는 기기(해제·삭제·다른 계정)의 예약 알림을 내린다.
  /// 동기화는 지금 보는 기기만 하므로, 지운 기기의 반복 알림은 여기서만
  /// 정리된다(2026-09-25 점검 — 삭제 후에도 매일 울렸다).
  ///
  /// 하나라도 내렸으면 true. [syncAll]이 건 알림은 여러 기기가 함께 쓰면서 첫
  /// 기기만 적혀 있어, 그 기기가 없어지면 남은 기기 몫을 다시 걸어야 한다.
  Future<bool> pruneExcept(Set<String> deviceIds) =>
      _enqueue(() => _pruneExcept(deviceIds));

  Future<bool> _pruneExcept(Set<String> deviceIds) async {
    var removed = false;
    try {
      await _core.ensureInitialized();
      final plugin = _core.plugin;
      for (final p in await plugin.pendingNotificationRequests()) {
        final payload = p.payload;
        if (payload == null || !payload.startsWith('sched:')) continue;
        if (!deviceIds.contains(payload.substring('sched:'.length))) {
          await plugin.cancel(id: p.id);
          removed = true;
        }
      }
    } catch (e, st) {
      debugPrint('[sched-notif] prune failed: $e\n$st');
    }
    return removed;
  }

  /// [schedules]는 [deviceId] 기기의 **전체** 예약 목록이어야 한다 — 여기
  /// 없는 예약의 알림은 지워진 것으로 보고 취소한다.
  Future<void> sync(String deviceId, List<Schedule> schedules) =>
      _enqueue(() async {
        try {
          await _syncUnlessPush(() => _syncDevice(deviceId, schedules));
        } catch (e, st) {
          debugPrint('[sched-notif] sync failed for $deviceId: $e\n$st');
        }
      });

  Future<void> _syncDevice(String deviceId, List<Schedule> schedules) async {
    await _core.ensureInitialized();
    final plugin = _core.plugin;
    final marker = 'sched:$deviceId';

    // 이 기기 몫 전량 취소 후 재등록. 스펙 id가 예약 id 기반이라 대부분
    // 같은 id를 덮어쓰지만, 삭제된 예약·요일 축소는 취소로만 정리된다.
    for (final p in await plugin.pendingNotificationRequests()) {
      if (p.payload == marker) await plugin.cancel(id: p.id);
    }

    await _register([
      for (final spec in scheduleNotificationSpecs(schedules)) (marker, spec)
    ]);
  }

  AllSchedules? _latest;

  /// 모든 사육장의 예약으로 한 번에 맞춘다(통합제어). 같은 예약은 사육장 수와
  /// 상관없이 한 번 울린다([sharedNotificationSpecs]). [sync]와 섞어 쓰지 않는다
  /// — 서로의 알림을 모른다.
  ///
  /// 겹쳐 부르면 차례로 돌고, 기다리는 동안 더 새 목록이 왔으면 건너뛴다.
  Future<void> syncAll(AllSchedules schedules) {
    _latest = schedules;
    return _enqueue(() async {
      if (!identical(_latest, schedules)) return;
      try {
        await _syncUnlessPush(() => _syncAll(schedules));
      } catch (e, st) {
        debugPrint('[sched-notif] sync all failed: $e\n$st');
      }
    });
  }

  static int? get _limit => defaultTargetPlatform == TargetPlatform.iOS
      ? kIosScheduleNotificationLimit
      : null;

  /// 한도까지 걸어 뒤로 밀린 예약이 있을 수 있는가. 앱을 열 때 true면 다시 맞춘다 —
  /// 그 사이 지나간 알림 대신 다음 것을 건다.
  Future<bool> isFull() async {
    final limit = _limit;
    if (limit == null) return false;
    try {
      await _core.ensureInitialized();
      final pending = await _core.plugin.pendingNotificationRequests();
      return pending
              .where((p) => p.payload?.startsWith('sched:') ?? false)
              .length >=
          limit;
    } catch (e) {
      debugPrint('[sched-notif] pending unread: $e');
      return false;
    }
  }

  Future<void> _syncAll(AllSchedules all) async {
    await _core.ensureInitialized();
    final plugin = _core.plugin;
    final wanted = sharedNotificationSpecs(all);
    final limit = _limit;
    // 반복 알림이라 한 번 걸면 매주 울린다. 넘치면 가까운 것부터 걸고, 앱을 열 때
    // 다시 고른다([isFull]).
    final specs = limit == null
        ? wanted
        : nearestSpecs(wanted, DateTime.now(), limit);
    final cut = specs.length < wanted.length;
    final keep = {for (final s in specs) s.spec.id};
    // [sync]가 예약마다 걸어 둔 알림의 id. 새 알림이 대신한다.
    final replaced = {
      for (final list in all.byDevice.values)
        for (final s in scheduleNotificationSpecs(list)) s.id
    };
    for (final p in await plugin.pendingNotificationRequests()) {
      if (!(p.payload?.startsWith('sched:') ?? false)) continue;
      if (keep.contains(p.id)) continue;
      // 읽지 못한 기기가 있으면 남은 알림이 그 기기 몫인지 알 수 없다 — 함께
      // 쓰는 알림에는 첫 기기만 적혀 있다. 확실히 대신한 것만 내린다.
      // 한도를 넘겼으면 남겨 둘 자리도 없다.
      if (cut || all.failed.isEmpty || replaced.contains(p.id)) {
        await plugin.cancel(id: p.id);
      }
    }
    await _register([for (final s in specs) ('sched:${s.deviceId}', s.spec)]);
  }

  Future<void> _register(List<(String, ScheduleNotificationSpec)> specs) async {
    if (specs.isEmpty || _receivesPush()) return;
    await _core.requestPermissionUnlessPrompted();
    final plugin = _core.plugin;
    final mode = await _core.scheduleMode();
    final now = DateTime.now();
    for (final (payload, spec) in specs) {
      if (_receivesPush()) return;
      final first = nextOccurrence(now, spec.hour, spec.minute, spec.weekday);
      final hhmm = '${spec.hour.toString().padLeft(2, '0')}:'
          '${spec.minute.toString().padLeft(2, '0')}';
      await plugin.zonedSchedule(
        id: spec.id,
        title:
            'notif_schedule_fire_title'.tr(args: [spec.actionDisplayKey.tr()]),
        // 가드 예약은 서버가 조건으로 건너뛸 수 있다 — 알림만 보고 "실행됐다"
        // 로 믿지 않게 문구에 밝힌다.
        body: (spec.guarded
                ? 'notif_schedule_fire_body_guarded'
                : 'notif_schedule_fire_body')
            .tr(args: [hhmm]),
        scheduledDate: tz.TZDateTime.from(first, tz.local),
        notificationDetails: NotificationDetails(
          android: AndroidNotificationDetails(
            'schedule',
            'notif_channel_schedule_name'.tr(),
            channelDescription: 'notif_channel_schedule_desc'.tr(),
            importance: Importance.high,
            priority: Priority.high,
          ),
          iOS: const DarwinNotificationDetails(
            presentBanner: true,
            presentSound: true,
          ),
        ),
        androidScheduleMode: mode,
        payload: payload,
        matchDateTimeComponents: spec.weekday == null
            ? DateTimeComponents.time
            : DateTimeComponents.dayOfWeekAndTime,
      );
    }
  }
}
