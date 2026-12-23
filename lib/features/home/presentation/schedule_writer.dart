import 'package:uuid/uuid.dart';

import '../data/schedule_repository.dart';
import '../domain/schedule.dart';
import '../domain/schedule_batch.dart';
import 'widgets/schedule_editor_sheet.dart';

/// 이미 있는 예약([Schedule] 또는 [SchedulePair])을 같은 내용의 초안으로.
ScheduleDraft scheduleDraftOf(Object row) {
  final on = scheduleHead(row);
  final off = row is SchedulePair ? row.off : null;
  return ScheduleDraft(
    action: on.action,
    offAction: off?.action,
    kind: on.kind,
    hour: on.hour,
    minute: on.minute,
    endHour: off?.hour,
    endMinute: off?.minute,
    daysOfWeek: on.daysOfWeek,
    payload: on.payload,
    guard: on.guard,
    clearGuard: on.guard == null,
  );
}

/// 기기 하나의 예약 쓰기. 구간(켜기·끄기 두 행)이 **반쪽만 바뀐 채 남지 않게**
/// 되돌리는 규칙이 여기 한 벌로 있다. `row`는 [Schedule] 또는 [SchedulePair].
///
/// 화면 상태를 모른다 — 목록을 다시 읽거나 알림을 맞추는 것은 부르는 쪽 몫이다.
class ScheduleWriter {
  ScheduleWriter(this._repo, {void Function(Schedule updated)? onPatched})
      : _onPatched = onPatched;

  final ScheduleRepository _repo;

  /// PATCH가 하나 끝날 때마다(되돌린 것 포함) 서버가 준 행을 넘긴다.
  final void Function(Schedule updated)? _onPatched;

  /// 만든 행을 돌려준다. 구간이면 켜기, 끄기 순서다.
  ///
  /// 구간은 on(시작)·off(종료) 2건을 **같은 `pair_id`**로 만든다(2026-08-18 회신
  /// §3). **off 생성이 실패하면 on을 지우고 다시 던진다.** on만 남으면 기기가
  /// 켜진 채 방치된다 — 히터면 과열이다. 롤백 삭제까지 실패하면 그 사실을 담아
  /// 던져 화면이 "예약 목록을 확인하라"고 말할 수 있게 한다.
  ///
  /// 가드와 payload(LED 밝기)는 **on쪽에만** 싣는다 — off는 조건 없이 꺼져야
  /// 안전하다(서버도 off+guard를 400으로 막는다, §4-3).
  ///
  /// 시작>종료 검증은 하지 않는다 — 자정을 넘는 구간("22:00 켜고 06:00 끄기")은
  /// 정상 사용이다. 대신 off쪽 요일을 하루 민다([Schedule.offLegDays]).
  Future<List<Schedule>> create(String deviceId, ScheduleDraft draft) async {
    final pairId = draft.isSpan ? const Uuid().v4() : null;
    final on = await _repo.create(
      deviceId,
      action: draft.action,
      kind: draft.kind,
      hour: draft.hour,
      minute: draft.minute,
      daysOfWeek: draft.daysOfWeek,
      payload: draft.payload,
      guard: draft.guard,
      pairId: pairId,
    );
    if (!draft.isSpan) return [on];
    try {
      final off = await _repo.create(
        deviceId,
        action: draft.offAction!,
        kind: draft.kind,
        hour: draft.endHour!,
        minute: draft.endMinute!,
        daysOfWeek: _offDays(draft, draft.kind, draft.daysOfWeek),
        pairId: pairId,
      );
      return [on, off];
    } catch (e) {
      try {
        await _repo.delete(on.id);
      } catch (_) {
        throw ScheduleException(
            0, '종료 예약 생성 실패 + 시작 예약 롤백 실패 — 예약 목록을 확인하세요: $e');
      }
      rethrow;
    }
  }

  /// 시각·요일·밝기를 바꾼다. [draft]의 가드가 null이면 서버 값을 그대로 두고,
  /// 끄려면 `clearGuard`다. 동작과 모양(구간 ↔ 시점)은 못 바꾼다 — 서버가
  /// `action` 수정을 안 받는다.
  ///
  /// 구간은 on을 먼저, off를 나중에 PATCH한다. **off가 실패하면 on을 원래
  /// 시각·밝기·가드로 되돌린다.** 안 되돌리면 새 시각에 켜지고 옛 시각에 꺼지는
  /// 반쪽 구간이 남는다 — 히터면 꺼지기 전에 켜지는 순서로 뒤집힐 수 있다.
  Future<void> updateRow(Object row, ScheduleDraft draft) async {
    if ((row is SchedulePair) != draft.isSpan) {
      throw ArgumentError.value(draft, 'draft', '구간과 시점은 서로 바꿀 수 없다');
    }
    final changes = _timing(draft.kind, draft.hour, draft.minute,
        draft.daysOfWeek, draft.payload, draft.guard, draft.clearGuard);
    if (row is! SchedulePair) {
      await _patch((row as Schedule).id, changes);
      return;
    }
    final on = row.on;
    await _patchPair(
      row,
      on: changes,
      off: _timing(draft.kind, draft.endHour!, draft.endMinute!,
          _offDays(draft, draft.kind, draft.daysOfWeek)),
      // 원래 가드가 있었으면 그대로, 없었으면 명시적으로 비운다. payload는 null을
      // 받는지 모른다 — 거절되면 시각까지 못 되돌리므로 원래 없었으면 뺀다.
      restore: _timing(
          on.kind,
          on.hour,
          on.minute,
          on.daysOfWeek,
          draft.payload == null ? null : on.payload,
          on.guard,
          on.guard == null),
      what: '수정',
    );
  }

  /// 도는 요일만 [days](시작 요일, 1=월)로 좁힌다 — 다른 값은 보내지 않는다.
  Future<void> setDays(Object row, List<int> days) async {
    Map<String, dynamic> body(ScheduleKind kind, List<int> days) =>
        {'kind': kind.wire, 'days_of_week': _wireDays(kind, days)};
    final on = scheduleHead(row);
    final changes = body(ScheduleKind.weekly, days);
    if (row is! SchedulePair) {
      await _patch(on.id, changes);
      return;
    }
    await _patchPair(
      row,
      on: changes,
      off: body(ScheduleKind.weekly,
          _offDays(scheduleDraftOf(row), ScheduleKind.weekly, days)),
      restore: body(on.kind, on.daysOfWeek),
      what: '수정',
    );
  }

  /// 켜고 끄기. 구간은 두 행을 같이 바꾼다 — on만 켜진 채 남는 쪽이 위험하므로
  /// (꺼지지 않는 히터) off가 실패하면 on을 **원래 값**으로 되돌린다.
  Future<void> setEnabled(Object row, bool enabled) async {
    final changes = {'enabled': enabled};
    if (row is! SchedulePair) {
      await _patch((row as Schedule).id, changes);
      return;
    }
    await _patchPair(row,
        on: changes,
        off: changes,
        restore: {'enabled': row.on.enabled},
        what: '변경');
  }

  /// 구간은 한 건만 지운다 — 서버가 짝을 함께 지운다(회신 §3). 그 말을 **믿지
  /// 말고 목록을 다시 읽을 것**: 캐스케이드가 없는 서버면 off 낱개가 남는다.
  Future<void> remove(Object row) => _repo.delete(scheduleHead(row).id);

  /// on → off 순서로 바꾸고, off가 실패하면 on에 [restore]를 보낸다. 되돌리기까지
  /// 실패하면 그 사실을 담아 던진다 — 원래 에러만 말하면 사용자는 목록이 서버와
  /// 어긋난 줄 모른다.
  Future<void> _patchPair(
    SchedulePair p, {
    required Map<String, dynamic> on,
    required Map<String, dynamic> off,
    required Map<String, dynamic> restore,
    required String what,
  }) async {
    await _patch(p.on.id, on);
    try {
      await _patch(p.off.id, off);
    } catch (e) {
      try {
        await _patch(p.on.id, restore);
      } catch (_) {
        throw ScheduleException(
            0, '종료 예약 $what 실패 + 시작 예약 복구 실패 — 예약 목록을 확인하세요: $e');
      }
      rethrow;
    }
  }

  Future<void> _patch(String id, Map<String, dynamic> changes) async {
    final updated = await _repo.patch(id, changes);
    _onPatched?.call(updated);
  }

  static List<int> _offDays(
          ScheduleDraft span, ScheduleKind kind, List<int> days) =>
      Schedule.offLegDays(
        kind: kind,
        daysOfWeek: days,
        crossesMidnight: Schedule.spanCrossesMidnight(
          startHour: span.hour,
          startMinute: span.minute,
          endHour: span.endHour!,
          endMinute: span.endMinute!,
        ),
      );

  /// daily로 바꾸면 요일을 비워야 서버가 next_run_at을 다시 계산한다.
  static List<int>? _wireDays(ScheduleKind kind, List<int> days) =>
      kind == ScheduleKind.weekly ? ([...days]..sort()) : null;

  /// 가드 해제는 명시적 null, 유지는 키 생략 — PATCH에서 "안 바꿈"과 "비움"을
  /// 구분해야 한다([Schedule.createBody]와 같은 원칙).
  static Map<String, dynamic> _timing(
    ScheduleKind kind,
    int hour,
    int minute,
    List<int> days, [
    Map<String, dynamic>? payload,
    ScheduleGuard? guard,
    bool clearGuard = false,
  ]) =>
      {
        'kind': kind.wire,
        'time_of_day':
            '${hour.toString().padLeft(2, '0')}:${minute.toString().padLeft(2, '0')}',
        'days_of_week': _wireDays(kind, days),
        if (payload != null) 'payload': payload,
        if (clearGuard)
          'guard': null
        else if (guard != null)
          'guard': guard.toJson(),
      };
}
