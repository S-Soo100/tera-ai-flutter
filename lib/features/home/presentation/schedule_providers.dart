import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show SupabaseClient;

import '../../../core/config/feature_flags.dart';
import '../../../core/network/terra_rest_client.dart';
import '../../../core/supabase/supabase_provider.dart';
import '../../auth/presentation/auth_providers.dart';
import '../../notification/presentation/push_providers.dart';
import '../data/command_history_repository.dart';
import '../data/schedule_notification_sync.dart';
import '../data/schedule_repository.dart';
import '../domain/schedule.dart';
import '../domain/schedule_last_run.dart';
import 'all_schedules_provider.dart';
import 'home_control_providers.dart';
import 'schedule_writer.dart';
import 'widgets/schedule_editor_sheet.dart' show ScheduleDraft;

final scheduleRepositoryProvider = Provider<ScheduleRepository>((ref) {
  return ScheduleRepository(ref.watch(terraRestClientProvider));
});

/// 등록 기록이 지금 계정 것일 때만 서버 푸시를 받는 폰으로 본다. 걸기 직전마다
/// 새로 읽어야 하므로 watch하지 않는다.
final scheduleNotificationSyncProvider = Provider<ScheduleNotificationSync>(
    (ref) => ScheduleNotificationSync(receivesPush: () {
          final userId = ref.read(currentUserProvider)?.id;
          return userId != null &&
              ref.read(pushPreferencesProvider).registeredUser() == userId;
        }));

/// 현재 사육장 예약들의 마지막 실행 결과(최근 7일, 예약 id → 결과).
///
/// 예약 목록을 다시 읽으면 같이 다시 읽는다. 실패하면 결과 표시만 빠진다.
final scheduleLastRunsProvider =
    FutureProvider.autoDispose<Map<String, ScheduleLastRun>>((ref) async {
  // watch는 전부 await 앞에서 — 뒤에서 하면 의존이 늦게 걸린다.
  final deviceIdFuture = ref.watch(currentDeviceIdProvider.future);
  final schedulesFuture = ref.watch(schedulesProvider.future);
  final client = ref.watch(supabaseClientProvider);
  final deviceId = await deviceIdFuture;
  await schedulesFuture;
  if (deviceId == null) return const {};
  return _readLastRuns(client, deviceId);
});

/// 기기 하나의 예약별 마지막 실행 결과(통합제어 화면). 모든 사육장의 예약
/// ([allSchedulesProvider])을 다시 읽으면 같이 다시 읽는다.
final scheduleLastRunsForProvider = FutureProvider.autoDispose
    .family<Map<String, ScheduleLastRun>, String>((ref, deviceId) async {
  ref.watch(currentUserProvider.select((u) => u?.id));
  final client = ref.watch(supabaseClientProvider);
  final schedules = ref.watch(allSchedulesProvider.future);
  try {
    await schedules;
  } catch (_) {
    // 다시 읽을 때를 알려는 것뿐이다. 목록 실패는 목록 화면이 알린다.
  }
  return _readLastRuns(client, deviceId);
});

Future<Map<String, ScheduleLastRun>> _readLastRuns(
        SupabaseClient client, String deviceId) async =>
    latestScheduleRuns(await CommandHistoryRepository(client)
        .recentScheduleRuns(deviceId,
            since: DateTime.now().subtract(const Duration(days: 7))));

/// 현재 사육장의 예약 목록.
///
/// autoDispose다 — 설정 화면을 벗어나면 버린다. 들어올 때마다 서버에서 다시
/// 읽어야 다른 기기에서 바꾼 예약이 반영된다.
final schedulesProvider =
    AsyncNotifierProvider.autoDispose<SchedulesNotifier, List<Schedule>>(
  SchedulesNotifier.new,
);

class SchedulesNotifier extends AutoDisposeAsyncNotifier<List<Schedule>> {
  String? _deviceId;

  @override
  Future<List<Schedule>> build() async {
    final deviceId = await ref.watch(currentDeviceIdProvider.future);
    _deviceId = deviceId;
    if (deviceId == null) return const [];
    final list = await ref.watch(scheduleRepositoryProvider).list(deviceId);
    _syncNotifications(list);
    return list;
  }

  /// 예약 실행 시각 로컬 알림을 서버 목록에 맞춘다. **fire-and-forget** —
  /// 알림 동기화가 목록 렌더·CRUD 응답을 붙잡으면 안 된다(실패는 서비스가
  /// 삼킨다). 목록이 바뀌는 모든 경로가 이걸 거쳐야 삭제·토글이 알림에
  /// 반영된다.
  ///
  /// 통합제어가 켜진 앱은 전체 목록으로만 맞춘다([allSchedulesProvider]가 읽으며
  /// 한다) — 기기별로도 걸면 같은 예약이 두 번 울린다.
  void _syncNotifications(List<Schedule> list, {bool written = false}) {
    final deviceId = _deviceId;
    if (deviceId == null) return;
    if (ref.read(integratedControlProvider)) {
      unawaited(loadAllSchedules(ref.container, refresh: written));
      return;
    }
    unawaited(ref.read(scheduleNotificationSyncProvider).sync(deviceId, list));
  }

  /// 상태 교체 + 알림 동기화. `state =` 직접 대입 대신 이걸 쓸 것.
  void _commit(List<Schedule> list) {
    state = AsyncData(list);
    _syncNotifications(list, written: true);
  }

  /// 쓰는 동안은 화면이 닫혀도 버리지 않는다 — 구간의 두 행 중 하나만 바꾼 채
  /// 멈추면 켜지고 안 꺼지는 예약이 남는다.
  Future<void> _write(Future<void> Function(ScheduleWriter writer) body) async {
    final hold = ref.keepAlive();
    try {
      await body(ScheduleWriter(ref.read(scheduleRepositoryProvider),
          onPatched: _replace));
    } finally {
      hold.close();
    }
  }

  Future<void> _create(ScheduleDraft draft) async {
    final deviceId = _deviceId;
    if (deviceId == null) return;
    await _write((w) async {
      final created = await w.create(deviceId, draft);
      // 서버가 계산한 next_run_at을 그대로 쓴다 — 직접 계산하면 서버와 어긋난다.
      _commit([...created.reversed, ...state.valueOrNull ?? const []]);
    });
  }

  Future<void> add({
    required ScheduleAction action,
    required ScheduleKind kind,
    required int hour,
    required int minute,
    required List<int> daysOfWeek,
    Map<String, dynamic>? payload,
    ScheduleGuard? guard,
  }) =>
      _create(ScheduleDraft(
          action: action,
          kind: kind,
          hour: hour,
          minute: minute,
          daysOfWeek: daysOfWeek,
          payload: payload,
          guard: guard));

  /// 구간 예약 — on(시작)·off(종료) 2건. 반쪽을 남기지 않는 규칙과 자정 넘김은
  /// [ScheduleWriter.create]에 있다.
  Future<void> addSpan({
    required ScheduleAction onAction,
    required ScheduleAction offAction,
    required ScheduleKind kind,
    required int startHour,
    required int startMinute,
    required int endHour,
    required int endMinute,
    required List<int> daysOfWeek,
    ScheduleGuard? guard,
    // 켜기 행에만 싣는 payload(예: LED `brightness`, 2026-09-16 미리 구현).
    Map<String, dynamic>? payload,
  }) =>
      _create(ScheduleDraft(
          action: onAction,
          offAction: offAction,
          kind: kind,
          hour: startHour,
          minute: startMinute,
          endHour: endHour,
          endMinute: endMinute,
          daysOfWeek: daysOfWeek,
          payload: payload,
          guard: guard));

  /// 구간 한 줄 ON/OFF — 두 행을 같이 바꾼다([ScheduleWriter.setEnabled]).
  Future<void> setPairEnabled(SchedulePair p, bool enabled) =>
      _write((w) => w.setEnabled(p, enabled));

  /// 구간 삭제 — 서버가 짝을 함께 지운다(회신 §3)고 **믿지 않고 다시 읽는다.**
  /// 한 건만 DELETE한 뒤 목록을 재조회해 서버가 실제로 남긴 것을 그린다 —
  /// 캐스케이드가 없는 서버(구버전)라면 off 낱개가 그대로 보여 지울 수 있다.
  Future<void> removePair(SchedulePair p) => _write((w) async {
        final deviceId = _deviceId;
        final repo = ref.read(scheduleRepositoryProvider);
        await w.remove(p);
        if (deviceId == null) return;
        _commit(await repo.list(deviceId));
      });

  /// 구간 타이밍 수정 — 두 행을 함께([ScheduleWriter.updateRow]).
  Future<void> updateSpanTiming(
    SchedulePair p, {
    required ScheduleKind kind,
    required int startHour,
    required int startMinute,
    required int endHour,
    required int endMinute,
    required List<int> daysOfWeek,
    ScheduleGuard? guard,
    bool clearGuard = false,
    Map<String, dynamic>? payload,
  }) =>
      _write((w) => w.updateRow(
          p,
          ScheduleDraft(
              action: p.on.action,
              offAction: p.off.action,
              kind: kind,
              hour: startHour,
              minute: startMinute,
              endHour: endHour,
              endMinute: endMinute,
              daysOfWeek: daysOfWeek,
              payload: payload,
              guard: guard,
              clearGuard: clearGuard)));

  /// 일정 ON/OFF. 목록에서 토글로 바로 누른다.
  ///
  /// **낙관적 업데이트는 하지 않는다.** 실패했는데 켜진 것처럼 보이면
  /// 사용자는 예약이 도는 줄 알고 기다린다 — 사육 기기에서 이건 위험한 거짓말이다.
  Future<void> setEnabled(Schedule s, bool enabled) =>
      _write((w) => w.setEnabled(s, enabled));

  Future<void> remove(Schedule s) => _write((w) async {
        await w.remove(s);
        _commit([...?state.valueOrNull].where((e) => e.id != s.id).toList());
      });

  Future<void> updateTiming(
    Schedule s, {
    required ScheduleKind kind,
    required int hour,
    required int minute,
    required List<int> daysOfWeek,
    Map<String, dynamic>? payload,
    ScheduleGuard? guard,
    bool clearGuard = false,
  }) =>
      _write((w) => w.updateRow(
          s,
          ScheduleDraft(
              action: s.action,
              kind: kind,
              hour: hour,
              minute: minute,
              daysOfWeek: daysOfWeek,
              payload: payload,
              guard: guard,
              clearGuard: clearGuard)));

  /// PATCH 응답의 `pair_id`가 비어 있으면 기존 값을 지킨다 — 회신 §3은 GET/POST
  /// 응답만 명시했다. 응답이 바뀐 컬럼만 돌려주는 순간 구간 한 줄이 낱개 둘로
  /// 쪼개지는 걸 막는다.
  void _replace(Schedule updated) {
    _commit([
      for (final e in state.valueOrNull ?? const <Schedule>[])
        if (e.id == updated.id)
          (updated.pairId == null && e.pairId != null
              ? updated.copyWith(pairId: e.pairId)
              : updated)
        else
          e,
    ]);
  }
}
