/// 팬 타이머 완료 로컬 알림 (2026-08-24 A안).
///
/// 자동 OFF는 펌웨어가 수행하고 서버에 "타이머 끝" 이벤트가 없으므로, 명령을
/// 보낸 이 폰이 만료 시각에 맞춰 OS 로컬 알림을 예약한다. FCM 서버 푸시는
/// 보류 — 도입되면 이 서비스를 서버발로 승격하면 된다. 판단 로직(어떤 명령이
/// 예약/취소인가)은 순수 함수 [FanTimerNotificationPlan]에 있고 여기는 플러그인
/// 배선만 맡는다. 초기화·권한은 [LocalNotifications] 공용 코어 경유.
///
/// payload `fan:<기기 id>`(2026-11-16) — 탭하면 그 사육장을 홈에서 선택한다
/// (`LocalTapRouter`). 예약 알림 정리는 `sched:` 접두만 지우므로 이 알림은
/// 건드리지 않는다. 업데이트 전에 걸린 payload 없는 알림은 앱을 열 때 재동기화
/// (`FanTimerResyncObserver`)가 다시 걸며 payload가 붙는다.
///
/// **알림 실패가 팬 제어를 막으면 안 된다** — 권한 거부·플러그인 오류는 전부
/// 삼키고 debugPrint만 남긴다. 알림은 부가 기능이고 명령은 이미 나갔다.
library;

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:timezone/timezone.dart' as tz;

import '../../features/notification/domain/local_notification_target.dart';
import '../domain/fan_timer_notification_plan.dart';
import '../domain/fan_actuator.dart';
import 'local_notifications.dart';

final fanTimerNotificationServiceProvider =
    Provider<FanTimerNotificationService>(
        (ref) => FanTimerNotificationService());

class FanTimerNotificationService {
  FanTimerNotificationService([LocalNotifications? core])
      : _core = core ?? LocalNotifications.instance;

  final LocalNotifications _core;

  /// 팬 명령 전송 **성공 후** 호출한다. 실패한 명령에 알림을 걸면 기기는 안
  /// 도는데 "꺼졌어요" 알림만 온다.
  Future<void> onFanCommandSent(
    String deviceId,
    String action,
    int? durationMs,
  ) async {
    final plan = FanTimerNotificationPlan.of(action, durationMs);
    if (plan == null) return;
    try {
      await _core.ensureInitialized();
      switch (plan) {
        case ScheduleFanDone p:
          await _schedule(deviceId, p);
        case CancelFanDone p:
          await _core.plugin
              .cancel(id: notificationIdFor(deviceId, actuator: p.actuator));
      }
    } catch (e, st) {
      debugPrint('[fan-timer-notif] $action failed: $e\n$st');
    }
  }

  /// 서버 `commands` 이력에서 재계산한 타이머 상태로 알림을 맞춘다 (앱 열 때
  /// 재동기화, 2026-08-25). 다른 폰이 타이머를 취소·대체했으면 알림을 내리고,
  /// 다른 폰이 **시작**한 타이머면 이 폰에도 알림을 건다.
  ///
  /// 명령 발행 경로와 달리 **권한을 요청하지 않는다** — 앱을 열자마자 맥락
  /// 없는 권한 팝업이 뜨면 안 된다. 권한이 없으면 OS가 표시만 막는다.
  Future<void> resyncTimer(
    String deviceId, {
    DateTime? endsAt,
    int? minutes,
    FanActuator actuator = FanActuator.ventilation,
  }) async {
    try {
      await _core.ensureInitialized();
      final id = notificationIdFor(deviceId, actuator: actuator);
      if (endsAt == null || !endsAt.isAfter(DateTime.now())) {
        await _core.plugin.cancel(id: id);
        return;
      }
      await _core.plugin.zonedSchedule(
        id: id,
        title: _titleKey(actuator).tr(),
        body: _body(actuator, minutes ?? 0),
        // 여기는 상대가 아니라 **절대 시각**이다 — 타이머를 시작한 폰과 같은
        // 종료 시각(issued_at + duration_ms)에 울려야 한다.
        scheduledDate: tz.TZDateTime.from(endsAt, tz.local),
        notificationDetails: _details(),
        androidScheduleMode: await _core.scheduleMode(),
        payload: fanNotificationPayload(deviceId),
      );
    } catch (e, st) {
      debugPrint('[fan-timer-notif] resync failed for $deviceId: $e\n$st');
    }
  }

  Future<void> _schedule(String deviceId, ScheduleFanDone plan) async {
    await _core.requestPermissionUnlessPrompted();
    await _core.plugin.zonedSchedule(
      id: notificationIdFor(deviceId, actuator: plan.actuator),
      title: _titleKey(plan.actuator).tr(),
      body: _body(plan.actuator, plan.minutes),
      // 이름 있는 시간대가 필요 없다 — 상대 시간 예약이라 tz.local이 무엇으로
      // 잡혀 있든 "지금 + duration"의 절대 시각은 같다.
      scheduledDate: tz.TZDateTime.now(tz.local).add(plan.duration),
      notificationDetails: _details(),
      androidScheduleMode: await _core.scheduleMode(),
      payload: fanNotificationPayload(deviceId),
    );
  }

  /// 일괄 실행([runId]) 하나의 완료 알림 — 기기 수만큼 울리지 않게 알림 id를
  /// 실행 기준으로 만든다. 같은 실행을 다시 부르면 덮어쓴다.
  ///
  /// [deviceId]는 알림을 눌렀을 때 열 사육장(구성원 중 하나)이다. 사용자가 방금
  /// 켠 경우에만 [askPermission]으로 권한을 묻는다([resyncTimer]와 같은 이유).
  Future<void> scheduleRun(
    String runId, {
    required String deviceId,
    required DateTime endsAt,
    required int minutes,
    required FanActuator actuator,
    bool askPermission = false,
  }) async {
    try {
      await _core.ensureInitialized();
      if (askPermission) await _core.requestPermissionUnlessPrompted();
      await _core.plugin.zonedSchedule(
        id: _runNotificationId(runId),
        title: _titleKey(actuator).tr(),
        body: _body(actuator, minutes),
        scheduledDate: tz.TZDateTime.from(endsAt, tz.local),
        notificationDetails: _details(),
        androidScheduleMode: await _core.scheduleMode(),
        payload: fanNotificationPayload(deviceId),
      );
    } catch (e, st) {
      debugPrint('[fan-timer-notif] run schedule failed for $runId: $e\n$st');
    }
  }

  /// 일괄 실행의 완료 알림을 내린다 — 타이머가 도는 구성원이 하나도 없을 때만.
  Future<void> cancelRun(String runId) async {
    try {
      await _core.ensureInitialized();
      await _core.plugin.cancel(id: _runNotificationId(runId));
    } catch (e, st) {
      debugPrint('[fan-timer-notif] run cancel failed for $runId: $e\n$st');
    }
  }

  /// 기기 id와 같은 해시를 쓴다 — 실행 간 안정([notificationIdFor]).
  static int _runNotificationId(String runId) =>
      notificationIdFor('run:$runId');

  /// 완료 알림을 내린다 — 히터 텔레메트리가 꺼짐인데 이력상 타이머가 남은
  /// 경우(재부팅으로 펌웨어 타이머 소멸, 최종 사양 2026-11-30 §5). 권한은
  /// 요청하지 않는다.
  Future<void> cancelTimer(String deviceId,
      {FanActuator actuator = FanActuator.ventilation}) async {
    try {
      await _core.ensureInitialized();
      await _core.plugin
          .cancel(id: notificationIdFor(deviceId, actuator: actuator));
    } catch (e, st) {
      debugPrint('[fan-timer-notif] cancel failed for $deviceId: $e\n$st');
    }
  }

  /// 본문 — 히터는 시간 단위(`설정한 6시간이 지났어요…`, 최종 사양 §6),
  /// 환기팬은 기존 분 문구 그대로.
  String _body(FanActuator actuator, int minutes) {
    if (actuator != FanActuator.cooling) {
      return _bodyKey(actuator).tr(args: ['$minutes']);
    }
    final d = fanDoneDurationText(minutes);
    return _bodyKey(actuator).tr(args: [d.key.tr(args: d.args)]);
  }

  String _titleKey(FanActuator actuator) => actuator == FanActuator.cooling
      ? 'notif_cooling_timer_done_title'
      : 'notif_fan_timer_done_title';
  String _bodyKey(FanActuator actuator) => actuator == FanActuator.cooling
      ? 'notif_cooling_timer_done_body'
      : 'notif_fan_timer_done_body';

  NotificationDetails _details() => NotificationDetails(
        android: AndroidNotificationDetails(
          'fan_timer',
          'notif_channel_timer_name'.tr(),
          channelDescription: 'notif_channel_timer_desc'.tr(),
          importance: Importance.high,
          priority: Priority.high,
        ),
        iOS: const DarwinNotificationDetails(
          presentBanner: true,
          presentSound: true,
        ),
      );
}
