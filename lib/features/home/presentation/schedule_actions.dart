/// 여러 사육장의 예약을 저장하고 켜고 끄고 지운다(통합제어).
///
/// 예약은 사육장마다 따로다(R20) — 서버에 묶음이 없어 기기마다 한 벌씩 동시에
/// 쓴다. 한 기기의 실패가 다른 기기를 막지 않는다.
///
/// **순서는 언제나 새 예약 → (필요하면) 기기 끄기 → 옛 예약 빼기다.** 끄지 못한
/// 기기의 옛 예약은 남긴다 — 도는 회차를 끝낼 끄기 예약이 거기 있다. 켜진 채
/// 끝나지 않는 온열 매트가 가장 위험하다.
library;

import 'dart:async';

import 'package:clock/clock.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/config/feature_flags.dart';
import '../../my_cage/domain/actuator_state.dart';
import '../../my_cage/presentation/supabase_module_providers.dart';
import '../data/schedule_repository.dart';
import '../domain/actuator_activity.dart';
import '../domain/schedule.dart';
import '../domain/schedule_batch.dart';
import '../domain/schedule_device.dart';
import '../domain/schedule_window.dart';
import 'all_schedules_provider.dart';
import 'bulk_control.dart';
import 'control_pending.dart';
import 'device_run_providers.dart';
import 'schedule_providers.dart';
import 'schedule_writer.dart';
import 'widgets/schedule_editor_sheet.dart';

/// 연결·상태·이력의 첫 값과 쓰기 뒤 목록을 기다리는 한도.
const _kWait = Duration(seconds: 5);

/// 쓰기 결과. 한 기기는 [saved]와 [failed] 중 한쪽에만 든다. [overlapNotRemoved]는
/// [saved]의 일부다.
@immutable
class ScheduleSaveResult {
  const ScheduleSaveResult({
    this.saved = const [],
    this.failed = const {},
    this.overlapNotRemoved = const [],
    this.timerEndsAt = const {},
  });

  /// 요청한 대로 된 기기. 저장하면서 대상에서 뺀 기기는 성공해도 들지 않는다.
  final List<String> saved;

  /// 되지 않은 기기와 이유. [ScheduleListUnread]·[DeviceNotStopped]·
  /// [StoppedButNotSaved]거나 서버 오류다.
  final Map<String, Object> failed;

  /// 새 예약은 저장됐지만 겹친(또는 바꾸려던) 옛 예약이 남은 기기.
  final List<String> overlapNotRemoved;

  /// 옛 온열 매트 단건이 도는 중이라 새 종료 시각이 아니라 **기기 타이머가 끝나는
  /// 이 시각에** 꺼지는 기기.
  final Map<String, DateTime> timerEndsAt;
}

/// 예약 목록을 읽지 못해 겹침을 알 수 없다.
class ScheduleListUnread {
  const ScheduleListUnread();
}

/// 도는 기기를 끄지 못해 예약을 그대로 뒀다.
class DeviceNotStopped {
  const DeviceNotStopped(
      {required this.offline, this.outcome, this.scheduleKept = true});

  /// 연결이 끊겨 끄기를 보내지 못했다.
  final bool offline;

  /// 보냈지만 기기가 받아들이지 않은 이유.
  final ControlOutcome? outcome;

  /// false면 고친 시각을 되돌리는 것까지 실패했다 — 목록을 확인해야 한다.
  final bool scheduleKept;
}

/// 기기는 껐는데 예약을 바꾸지 못했다. 다음 시각에 다시 켜진다.
class StoppedButNotSaved {
  const StoppedButNotSaved(this.error);
  final Object error;
}

/// 겹친 옛 예약에 무슨 일이 생기는가 — 확인 창 문구를 고른다(R19·C33).
enum OverlapEffect {
  /// 모두 겹치는 요일만 빠지고 남는다.
  trimmed,

  /// 모두 요일이 남지 않아 사라진다.
  removed,

  /// 남는 것과 사라지는 것이 섞였다.
  mixed,
}

/// [draft]를 저장하면 [overlaps]가 어떻게 되는가. [overlaps]는
/// [ScheduleActions.overlaps]의 결과로, 비어 있으면 물을 것이 없다.
OverlapEffect overlapEffect(
    ScheduleDraft draft, Map<String, List<Object>> overlaps) {
  final next = _rowOf(draft);
  final gone = {
    for (final row in overlaps.values.expand((rows) => rows))
      _remainingDays(row, next).isEmpty
  };
  if (gone.length > 1) return OverlapEffect.mixed;
  return gone.contains(true) ? OverlapEffect.removed : OverlapEffect.trimmed;
}

/// 저장한 뒤 한 기기의 켜진 예약([Schedule] 또는 [SchedulePair])과 그중 새 예약.
typedef ScheduleAfter = ({List<Object> rows, Object added});

final scheduleActionsProvider =
    Provider<ScheduleActions>((ref) => ScheduleActions(ref.container));

class ScheduleActions {
  ScheduleActions(this._container);

  /// 화면이 닫혀도 쓰기가 끝까지 가도록 컨테이너로 읽는다.
  final ProviderContainer _container;

  ScheduleWriter get _writer =>
      ScheduleWriter(_container.read(scheduleRepositoryProvider));

  /// [deviceIds] 중 예약 목록을 읽지 못한 기기. 있으면 저장할 수 없다.
  Set<String> unread(Iterable<String> deviceIds) =>
      _unread(_container.read(allSchedulesProvider).valueOrNull, deviceIds);

  static Set<String> _unread(AllSchedules? all, Iterable<String> ids) => {
        for (final id in ids)
          if (all?.byDevice[id] == null) id
      };

  /// [draft]를 저장하면 줄어들거나 사라질 켜진 예약, 기기별. 겹치는 것이 없는
  /// 기기는 들지 않는다. 내용이 똑같은 켜진 예약은 새로 만들지 않으므로 겹침이
  /// 아니고, 꺼진 예약을 고칠 때는 언제나 비어 있다.
  ///
  /// 읽어 둔 목록만 본다 — **[allSchedulesProvider]를 구독하는 화면에서 부르고,
  /// 먼저 [unread]로 모르는 기기가 없는지 볼 것.**
  Map<String, List<Object>> overlaps(
          ScheduleDraft draft, Iterable<String> deviceIds,
          {ScheduleGroupRow? editing}) =>
      editing != null && !editing.enabled
          ? const {}
          : _overlaps({
              for (final id in deviceIds)
                id: (
                  next: _rowOf(_filled(draft, editing, id)),
                  own: editing?.byDevice[id]
                )
            });

  /// 꺼 둔 [row]를 켜면 줄어들거나 사라질 켜진 예약. [overlaps]와 같은 규칙이다.
  Map<String, List<Object>> overlapsForEnable(ScheduleGroupRow row) =>
      _overlaps(
          row.byDevice.map((id, own) => MapEntry(id, (next: own, own: own))));

  Map<String, List<Object>> _overlaps(
      Map<String, ({Object next, Object? own})> targets) {
    final all = _container.read(allSchedulesProvider).valueOrNull;
    return {
      for (final MapEntry(key: id, value: t) in targets.entries)
        if (_clash(all, id, t.next, t.own).overlapping case final rows
            when rows.isNotEmpty)
          id: rows
    };
  }

  /// [draft]를 저장한 **뒤의** 켜진 예약, 기기별. `added`는 그중 새 예약이고(똑같은
  /// 것이 이미 있으면 그 예약), 겹친 예약은 겹치는 요일이 빠진 모습이다. 꺼진
  /// 예약을 고칠 때는 켜지지 않으므로 비어 있다. 읽는 목록은 [overlaps]와 같다.
  Map<String, ScheduleAfter> after(
          ScheduleDraft draft, Iterable<String> deviceIds,
          {ScheduleGroupRow? editing}) =>
      editing != null && !editing.enabled
          ? const {}
          : {
              for (final id in deviceIds)
                id: _after(id, _rowOf(_filled(draft, editing, id)),
                    editing?.byDevice[id])
            };

  /// 꺼 둔 [row]를 켠 뒤의 켜진 예약. [after]와 같은 규칙이다.
  Map<String, ScheduleAfter> afterEnable(ScheduleGroupRow row) => row.byDevice
      .map((id, own) => MapEntry(id, _after(id, _turnedOn(own), own)));

  ScheduleAfter _after(String id, Object next, Object? own) {
    final all = _container.read(allSchedulesProvider).valueOrNull;
    final clash = _clash(all, id, next, own);
    final ownId = own == null ? null : scheduleHead(own).id;
    // 짝은 묶을 때마다 새로 만들어져 id로 견준다.
    final trimmed = {for (final row in clash.overlapping) scheduleHead(row).id};
    return (
      rows: [
        for (final row in Schedule.group(all?.byDevice[id] ?? const []))
          if (scheduleHead(row).id != ownId && _enabled(row))
            if (!trimmed.contains(scheduleHead(row).id))
              row
            else if (_remainingDays(row, next) case final left
                when left.isNotEmpty)
              _withDays(row, left),
        if (clash.identical == null) next,
      ],
      added: clash.identical ?? next,
    );
  }

  /// [device]의 일괄 타이머가 도는 기기와 끝나는 시각. 이력을 읽지 못했거나
  /// [_kWait] 안에 오지 않은 기기는 넣지 않는다 — 안내에만 쓰이므로 모른다고
  /// 저장을 막지 않는다.
  Future<Map<String, DateTime>> bulkEnds(
      ScheduleDevice device, Iterable<String> deviceIds) async {
    final runs = _Runs.hold(_container, device, deviceIds);
    try {
      await _Runs._quiet(runs.settle());
      return {
        for (final id in deviceIds)
          if (runs.bulkEnd(id) case final end?) id: end
      };
    } finally {
      runs.close();
    }
  }

  /// [draft]를 [deviceIds]에 저장한다. [editing]이면 그 줄을 고친다 — 있던 기기는
  /// 고치고, 더한 기기는 만들고, 빠진 기기 것은 지운다. 기기가 이미 가진 똑같은
  /// 켜진 예약은 다시 만들지 않는다.
  ///
  /// 목록을 읽지 못한 기기가 대상에 있으면 **아무것도 저장하지 않는다.** 그때
  /// [ScheduleSaveResult.failed]에는 못 읽은 기기만 든다.
  ///
  /// [withoutStop]에 든 기기에는 끄기를 보내지 않는다([offlineToStop]). 거기 없는
  /// 끊긴 기기를 꺼야 한다면 그 기기에는 새 예약도 만들지 않는다.
  Future<ScheduleSaveResult> save(ScheduleDraft draft, List<String> deviceIds,
      {ScheduleGroupRow? editing, Set<String> withoutStop = const {}}) async {
    if (deviceIds.isEmpty) {
      throw ArgumentError.value(deviceIds, 'deviceIds', '한 대는 골라야 한다');
    }
    final all = await loadAllSchedules(_container);
    if (_unread(all, deviceIds) case final unread when unread.isNotEmpty) {
      return ScheduleSaveResult(
          failed: {for (final id in unread) id: const ScheduleListUnread()});
    }
    return _apply(ScheduleDevice.of(draft.action),
        _saveJobs(draft, deviceIds, editing, all), all, withoutStop);
  }

  /// 켜고 끈다. 끌 때 이 예약으로 도는 기기는 먼저 끈다. 켤 때 겹친 예약에는
  /// 저장할 때와 같은 규칙을 쓴다([overlapsForEnable]) — 똑같은 켜진 예약이 이미
  /// 있으면 두 개로 켜 두지 않고 이 줄 것을 지운다.
  Future<ScheduleSaveResult> setEnabled(ScheduleGroupRow row, bool enabled,
      {Set<String> withoutStop = const {}}) async {
    final all = await loadAllSchedules(_container);
    if (!enabled) {
      return _change(row, all, withoutStop, (w, r) => w.setEnabled(r, false));
    }
    if (_unread(all, row.byDevice.keys) case final unread
        when unread.isNotEmpty) {
      return ScheduleSaveResult(
          failed: {for (final id in unread) id: const ScheduleListUnread()});
    }
    return _apply(_deviceOf(row), _enableJobs(row, all), all, withoutStop);
  }

  /// 지운다. 이 예약으로 도는 기기는 먼저 끈다.
  Future<ScheduleSaveResult> remove(ScheduleGroupRow row,
          {Set<String> withoutStop = const {}}) async =>
      _change(row, await loadAllSchedules(_container), withoutStop,
          (w, r) => w.remove(r));

  Future<ScheduleSaveResult> _change(
      ScheduleGroupRow row,
      AllSchedules? all,
      Set<String> withoutStop,
      Future<void> Function(ScheduleWriter w, Object row) write) {
    final writer = _writer;
    return _apply(
        _deviceOf(row),
        [
          for (final MapEntry(key: id, value: r) in row.byDevice.entries)
            _Job(id, changes: [
              _Change(r, () => write(writer, r), essential: true),
            ])
        ],
        all,
        withoutStop);
  }

  /// 지금 이 예약으로 도는 기기.
  Future<Set<String>> runningIn(ScheduleGroupRow row) =>
      _running(row, (runs, id) => true);

  /// 이 예약으로 도는데 연결이 끊겨 끌 수 없는 기기. 끄거나 지우기 전에 "예약만
  /// 중지할까요?"를 묻고, 그러기로 한 기기를 `withoutStop`으로 넘긴다.
  Future<Set<String>> offlineRunning(ScheduleGroupRow row) =>
      _running(row, (runs, id) => !runs.linked(id));

  Future<Set<String>> _running(
      ScheduleGroupRow row, bool Function(_Runs runs, String id) also) async {
    final all = await loadAllSchedules(_container);
    final runs =
        await _Runs.open(_container, _deviceOf(row), row.byDevice.keys);
    try {
      return {
        for (final MapEntry(key: id, value: r) in row.byDevice.entries)
          if (runs.isRunning(id, r, all) && also(runs, id)) id
      };
    } finally {
      runs.close();
    }
  }

  /// [save]가 꺼야 하지만 연결이 끊겨 끌 수 없는 기기.
  Future<Set<String>> offlineToStop(
      ScheduleDraft draft, Iterable<String> deviceIds,
      {ScheduleGroupRow? editing}) async {
    final all = await loadAllSchedules(_container);
    return _offline(ScheduleDevice.of(draft.action),
        _saveJobs(draft, deviceIds, editing, all), all);
  }

  /// 꺼 둔 [row]를 켜면 꺼야 하지만 연결이 끊겨 끌 수 없는 기기.
  Future<Set<String>> offlineToStopForEnable(ScheduleGroupRow row) async {
    final all = await loadAllSchedules(_container);
    return _offline(_deviceOf(row), _enableJobs(row, all), all);
  }

  Future<Set<String>> _offline(
      ScheduleDevice? device, List<_Job> jobs, AllSchedules? all) async {
    final runs = await _Runs.open(_container, device, _touched(jobs));
    try {
      return {
        for (final job in jobs)
          if (!runs.linked(job.id) &&
              job.changes.any((c) => runs.mustStop(job.id, c, all)))
            job.id
      };
    } finally {
      runs.close();
    }
  }

  static Iterable<String> _touched(List<_Job> jobs) => [
        for (final j in jobs)
          if (j.changes.isNotEmpty) j.id
      ];

  static ScheduleDevice? _deviceOf(ScheduleGroupRow row) =>
      ScheduleDevice.of(scheduleHead(row.representative).action);

  // ── 할 일 정하기 ──────────────────────────────────────────────────────────

  List<_Job> _saveJobs(ScheduleDraft draft, Iterable<String> deviceIds,
      ScheduleGroupRow? editing, AllSchedules? all) {
    final writer = _writer;
    final live = editing?.enabled ?? true;
    final targets = {...deviceIds};
    return [
      for (final id in targets)
        _saveJob(writer, draft, id, editing, all, live: live),
      for (final MapEntry(key: id, value: own)
          in (editing?.byDevice ?? const <String, Object>{}).entries)
        if (!targets.contains(id))
          _Job(id, target: false, changes: [
            _Change(own, () => writer.remove(own), essential: true),
          ]),
    ];
  }

  /// 꺼진 예약을 고친 것([live] false)은 꺼진 채다 — 겹침도, 도는 기기도 보지
  /// 않는다.
  _Job _saveJob(ScheduleWriter writer, ScheduleDraft draft, String id,
      ScheduleGroupRow? editing, AllSchedules? all,
      {required bool live}) {
    final own = editing?.byDevice[id];
    final filled = _filled(draft, editing, id);
    final next = _rowOf(filled);
    final clash = live ? _clash(all, id, next, own) : _noClash;
    final trims = _trims(writer, clash.overlapping, next);

    if (clash.identical case final same?) {
      return _Job(id, changes: [
        if (own != null)
          _Change(own, () => writer.remove(own), essential: true, next: same),
        ...trims,
      ]);
    }
    if (own != null &&
        (own is SchedulePair) == draft.isSpan &&
        scheduleHead(own).action == draft.action) {
      final key = scheduleContentKey(next);
      if (key != null && key == scheduleContentKey(own)) {
        return _Job(id, changes: trims);
      }
      return _Job(id,
          first: () => writer.updateRow(own, _withoutTimer(draft)),
          undo: () => writer.updateRow(own, scheduleDraftOf(own)),
          changes: [
            // 쓸 것은 [first]에 있다. 여기서는 기기를 꺼야 하는지만 본다.
            if (live) _Change(own, null, essential: true, next: next),
            ...trims,
          ]);
    }
    return _Job(id,
        first: () => _create(writer, id, filled, enabled: live),
        changes: [
          if (own != null)
            _Change(own, () => writer.remove(own), next: next, checksRun: live),
          ...trims,
        ]);
  }

  List<_Job> _enableJobs(ScheduleGroupRow row, AllSchedules? all) {
    final writer = _writer;
    return [
      for (final MapEntry(key: id, value: own) in row.byDevice.entries)
        switch (_clash(all, id, own, own)) {
          (identical: final same?, :final overlapping) => _Job(id, changes: [
              _Change(own, () => writer.remove(own),
                  essential: true, next: same),
              ..._trims(writer, overlapping, own),
            ]),
          (identical: null, :final overlapping) => _Job(id,
              first: () => writer.setEnabled(own, true),
              changes: _trims(writer, overlapping, own)),
        }
    ];
  }

  static List<_Change> _trims(
          ScheduleWriter writer, List<Object> rows, Object next) =>
      [
        for (final row in rows)
          if (_remainingDays(row, next) case final left)
            _Change(
                row,
                () => left.isEmpty
                    ? writer.remove(row)
                    : writer.setDays(row, left),
                days: ScheduleWindow.of(row)!
                    .overlappingDays(ScheduleWindow.of(next)!),
                next: next)
      ];

  /// 만든다. 꺼진 예약이면 서버가 켠 채 만드므로 곧바로 끄고, 끄지 못하면 만든
  /// 것을 지운다 — 꺼 뒀다고 믿는 예약이 돌면 안 된다.
  static Future<void> _create(
      ScheduleWriter writer, String id, ScheduleDraft draft,
      {required bool enabled}) async {
    final made = await writer.create(id, draft);
    if (enabled) return;
    final row = made.length == 2
        ? SchedulePair(on: made.first, off: made.last)
        : made.single;
    try {
      await writer.setEnabled(row, false);
    } catch (e) {
      try {
        await writer.remove(row);
      } catch (_) {
        throw ScheduleException(0, '새 예약을 끄지도 지우지도 못했습니다 — 예약 목록을 확인하세요: $e');
      }
      rethrow;
    }
  }

  // ── 실행 ──────────────────────────────────────────────────────────────────

  Future<ScheduleSaveResult> _apply(ScheduleDevice? device, List<_Job> jobs,
      AllSchedules? all, Set<String> withoutStop) async {
    final failed = <String, Object>{};
    final left = <String>{};
    final timers = <String, DateTime>{};
    final runs = await _Runs.open(_container, device, _touched(jobs));
    var wrote = false;
    try {
      // 끊긴 기기는 끌 수 없다는 것을 이미 안다 — 새 예약도 만들지 않는다.
      final stopping = <_Change>{};
      final ready = <_Job>[];
      for (final job in jobs) {
        final stops = withoutStop.contains(job.id)
            ? const <_Change>[]
            : [
                for (final c in job.changes)
                  if (runs.mustStop(job.id, c, all)) c
              ];
        if (stops.isNotEmpty && !runs.linked(job.id)) {
          failed[job.id] = const DeviceNotStopped(offline: true);
          continue;
        }
        stopping.addAll(stops);
        ready.add(job);
        for (final c in job.changes) {
          if (runs.timerOutliving(job.id, c, all) case final at?) {
            timers[job.id] = at;
          }
        }
      }

      wrote = ready.any((j) => j.first != null || j.changes.isNotEmpty);
      await Future.wait([
        for (final job in ready)
          if (job.first case final first?)
            first().catchError((Object e) {
              failed[job.id] = e;
            })
      ]);
      ready.removeWhere((j) => failed.containsKey(j.id));

      final stop = await _stop(device, [
        for (final job in ready)
          if (job.changes.any(stopping.contains)) job.id
      ]);
      await Future.wait([
        for (final job in ready)
          _finish(job, stopping, stop).then((r) {
            if (r.failure case final why?) failed[job.id] = why;
            if (r.left) left.add(job.id);
          })
      ]);
    } finally {
      runs.close();
    }
    if (wrote) await _refresh(jobs.map((j) => j.id));

    final saved = [
      for (final job in jobs)
        if (job.target && !failed.containsKey(job.id)) job.id
    ];
    return ScheduleSaveResult(
      saved: saved,
      failed: failed,
      overlapNotRemoved: saved.where(left.contains).toList(),
      timerEndsAt: {
        for (final id in saved)
          if (timers[id] case final at?) id: at
      },
    );
  }

  /// 여러 대도 한 번에 보낸다. 일괄로 끌 수 없는 기능(옛 히터)은 끄지 못한 것이다.
  Future<BulkResult> _stop(ScheduleDevice? device, List<String> ids) async {
    if (device != null && ids.isNotEmpty) {
      try {
        return await _container.read(bulkControlProvider).turnOff(device, ids);
      } catch (e, st) {
        debugPrint('[schedule-actions] stop failed: $e\n$st');
      }
    }
    return const BulkResult(ok: [], failed: {}, skipped: [], offline: []);
  }

  Future<({Object? failure, bool left})> _finish(
      _Job job, Set<_Change> stopping, BulkResult stop) async {
    final stopped = stop.ok.contains(job.id);
    for (final c in job.changes.where((c) => c.essential)) {
      if (stopping.contains(c) && !stopped) {
        var kept = true;
        try {
          await job.undo?.call();
        } catch (e) {
          kept = false;
          debugPrint('[schedule-actions] undo failed: $e');
        }
        return (
          failure: DeviceNotStopped(
              offline: stop.offline.contains(job.id),
              outcome: stop.failed[job.id],
              scheduleKept: kept),
          left: false
        );
      }
      try {
        await c.write?.call();
      } catch (e) {
        return (failure: stopped ? StoppedButNotSaved(e) : e, left: false);
      }
    }
    var left = false;
    await Future.wait([
      for (final c in job.changes.where((c) => !c.essential))
        if (stopping.contains(c) && !stopped)
          Future.sync(() => left = true)
        else
          Future.sync(c.write!).catchError((Object e) {
            debugPrint('[schedule-actions] old schedule left: $e');
            left = true;
          })
    ]);
    return (failure: null, left: left);
  }

  /// 돌려줄 때 화면의 목록도 새것이게 잠깐 기다린다. 읽지 못해도 쓰기 결과는
  /// 그대로다.
  Future<void> _refresh(Iterable<String> ids) async {
    try {
      _container.invalidate(schedulesProvider);
      final all = await loadAllSchedules(_container, refresh: true)
          .timeout(_kWait, onTimeout: () => null);
      // 켜진 앱의 알림은 목록을 읽으며 전체로 맞췄다.
      if (all == null || _container.read(integratedControlProvider)) return;
      final sync = _container.read(scheduleNotificationSyncProvider);
      for (final id in ids) {
        if (all.byDevice[id] case final list?) unawaited(sync.sync(id, list));
      }
    } catch (e) {
      debugPrint('[schedule-actions] refresh skipped: $e');
    }
  }
}

/// 기기 하나에 할 일.
class _Job {
  _Job(this.id,
      {this.first, this.undo, this.changes = const [], this.target = true});

  final String id;

  /// 가장 먼저 하는 쓰기(새 예약·고치기·켜기). 실패하면 나머지를 하지 않는다.
  final Future<void> Function()? first;

  /// 기기를 끄지 못했을 때 [first]를 되돌린다.
  final Future<void> Function()? undo;

  /// 그 뒤에 바뀌는 예약들.
  final List<_Change> changes;

  /// 저장하려는 기기인가. false면 대상에서 빠진 기기다.
  final bool target;
}

/// 바뀌거나 없어지는 예약 하나.
class _Change {
  _Change(this.row, this.write,
      {this.days, this.next, this.essential = false, this.checksRun = true});

  final Object row;
  final Future<void> Function()? write;

  /// 빠지는 시작 요일. null이면 예약 전체가 바뀐다.
  final List<int>? days;

  /// 이어받는 예약. 지금을 포함하면 기기를 끄지 않는다. null이면 이어받는 것이
  /// 없다.
  final Object? next;

  /// 실패하면 이 기기는 실패다. false면 옛 예약이 남았다고만 알린다.
  final bool essential;

  /// 도는 중인지 볼 것인가.
  final bool checksRun;
}

/// 한 번의 쓰기 동안 붙들고 있는 기기들의 실행 상태.
///
/// 화면이 닫히면 연결·텔레메트리 구독이 끊겨 끄기가 "연결 끊김"으로 나가지
/// 못한다. 그래서 끝날 때까지 직접 구독한다.
class _Runs {
  _Runs._(this._container, this._device);

  final ProviderContainer _container;
  final ScheduleDevice? _device;
  final _ids = <String>{};
  final _holds = <ProviderSubscription<Object?>>[];

  static Future<_Runs> open(ProviderContainer container, ScheduleDevice? device,
      Iterable<String> ids) async {
    final runs = hold(container, device, ids);
    await runs.settle();
    return runs;
  }

  /// 구독만 한다. 값은 [settle] 뒤에 믿을 수 있다.
  static _Runs hold(ProviderContainer container, ScheduleDevice? device,
      Iterable<String> ids) {
    final runs = _Runs._(container, device);
    // 분무는 도는 상태가 없다.
    if (device == null || device == ScheduleDevice.mist) return runs;
    runs._ids.addAll(ids);
    for (final id in runs._ids) {
      // 연결·텔레메트리·이력을 모두 물고 있는 provider다.
      runs._holds.add(container.listen(
          deviceRunStateProvider((deviceId: id, device: device)), (_, __) {}));
    }
    return runs;
  }

  Future<void> settle() => Future.wait(_ids.map(_settle));

  void close() {
    for (final h in _holds) {
      h.close();
    }
  }

  /// 첫 값을 기다린다. 이력을 모르면 한 번 다시 읽는다.
  Future<void> _settle(String id) async {
    await Future.wait([
      _quiet(_container.read(telemetryStreamProvider(id).future)),
      _linkKnown(id),
    ]);
    await _quiet(_container.read(deviceActivitiesProvider(id).future));
    if (_maybeOn(id) && !_state(id).activityKnown) {
      _container.invalidate(deviceActivitiesProvider(id));
      await _quiet(_container.read(deviceActivitiesProvider(id).future));
    }
  }

  static Future<void> _quiet(Future<Object?> future) async {
    try {
      await future.timeout(_kWait);
    } catch (_) {
      // 모르는 채로 판단한다([isRunning]).
    }
  }

  Future<void> _linkKnown(String id) async {
    final known = Completer<void>();
    final sub = _container.listen(moduleLinkProvider(id), (_, link) {
      if (link != ModuleLink.unknown && !known.isCompleted) known.complete();
    }, fireImmediately: true);
    await _quiet(known.future);
    sub.close();
  }

  DeviceRunState _state(String id) =>
      _container.read(deviceRunStateProvider((deviceId: id, device: _device!)));

  /// 꺼진 것이 확실하지 않다. 상태를 못 읽었거나 보고하지 않는 구 펌웨어 LED는
  /// 켜졌을 수 있다 — 꺼짐으로 보면 도는 기기를 켜 둔 채 예약만 없앤다.
  bool _maybeOn(String id) {
    final state = _state(id).state;
    return state == ActuatorState.on ||
        state == ActuatorState.unavailable ||
        !_container.read(telemetryStreamProvider(id)).hasValue;
  }

  /// [id]에서 도는 일괄 타이머가 끝나는 시각. '계속'이거나 모르면 null.
  DateTime? bulkEnd(String id) {
    if (!_ids.contains(id)) return null;
    final run = _state(id);
    return run.activityKnown && run.bulkRunId(clock.now()) != null
        ? run.activity?.endsAt
        : null;
  }

  bool linked(String id) => _container.read(moduleOnlineProvider(id));

  /// [row]가 켜서 지금 돌고 있는가.
  ///
  /// 켠 예약이 목록에서 사라졌으면(다른 예약으로 덮어씀) 지금을 포함하는 예약의
  /// 것으로 친다. 이력을 끝내 모르면 지금을 포함하는 켜진 예약이 켠 것으로 본다.
  bool isRunning(String id, Object row, AllSchedules? all) {
    if (!_ids.contains(id) || !_maybeOn(id)) return false;
    final now = clock.now();
    final head = scheduleHead(row);
    final covers =
        _enabled(row) && (ScheduleWindow.of(row)?.contains(now) ?? false);
    final run = _state(id);
    if (!run.activityKnown) return covers;
    final a = run.activity;
    if (a == null ||
        !a.turnedOn ||
        a.origin != ActivityOrigin.schedule ||
        !(a.endsAt?.isAfter(now) ?? true)) {
      return false;
    }
    if (a.originId == head.id) return true;
    final listed = all?.byDevice[id]?.any((s) => s.id == a.originId) ?? false;
    return !listed && covers;
  }

  /// [c]를 하려면 기기를 꺼야 하는가.
  bool mustStop(String id, _Change c, AllSchedules? all) =>
      _loses(id, c, all) && !_continues(id, c);

  /// [c] 뒤에도 켜진 채 이어지지만 새 종료 시각이 아니라 기기 타이머로 꺼지는
  /// 시각. 해당 없으면 null.
  DateTime? timerOutliving(String id, _Change c, AllSchedules? all) =>
      c.next is SchedulePair && _loses(id, c, all) && _continues(id, c)
          ? _timerEnd(id)
          : null;

  /// 지금 도는 회차가 [c]로 없어지는가. 다른 요일만 빠지면 아니다.
  bool _loses(String id, _Change c, AllSchedules? all) {
    if (!c.checksRun || !isRunning(id, c.row, all)) return false;
    final days = c.days;
    if (days == null) return true;
    final window = ScheduleWindow.of(c.row);
    final now = clock.now();
    // 끝을 모르는 낱개 켜기는 구간으로 지금을 담지 못한다 — 켠 시각으로 센다.
    final at = window?.contains(now) ?? false
        ? now
        : _state(id).activity?.issuedAt ?? now;
    return days.contains(window?.lastStartDay(at));
  }

  /// 이어받는 예약이 지금을 포함하고, **나중에 꺼 줄 것이 있는가.** 시간을 실은
  /// 단건은 이미 켜진 기기의 타이머를 걸지 않으므로 끄기 예약이 있거나 기기
  /// 타이머가 돌고 있어야 한다.
  bool _continues(String id, _Change c) {
    final next = c.next;
    if (next == null) return false;
    return (ScheduleWindow.of(next)?.contains(clock.now()) ?? false) &&
        (next is SchedulePair || _timerEnd(id) != null);
  }

  DateTime? _timerEnd(String id) {
    final run = _state(id);
    return run.activityKnown ? run.activity?.endsAt : null;
  }
}

// ── 예약 견주기 ─────────────────────────────────────────────────────────────

typedef _Clash = ({Object? identical, List<Object> overlapping});
const _Clash _noClash = (identical: null, overlapping: []);

/// [id]의 켜진 예약 중 [next]와 똑같은 것과 겹치는 것. [own]은 고치는 중인
/// 예약이라 뺀다.
_Clash _clash(AllSchedules? all, String id, Object next, Object? own) {
  final window = ScheduleWindow.of(next);
  if (window == null) return _noClash;
  final key = scheduleContentKey(next);
  final ownId = own == null ? null : scheduleHead(own).id;
  Object? identical;
  final overlapping = <Object>[];
  for (final row in Schedule.group(all?.byDevice[id] ?? const [])) {
    if (scheduleHead(row).id == ownId || !_enabled(row)) continue;
    // 끄기만 꺼진 짝은 켜지고 안 꺼진다 — 같은 예약으로 치지 않고 바꾼다.
    if (scheduleContentKey(row) == key &&
        !(row is SchedulePair && row.isSkewed)) {
      identical ??= row;
    } else if (ScheduleWindow.of(row)?.overlaps(window) ?? false) {
      overlapping.add(row);
    }
  }
  return (identical: identical, overlapping: overlapping);
}

bool _enabled(Object row) =>
    row is SchedulePair ? row.enabled : (row as Schedule).enabled;

/// [next]와 겹치는 요일을 뺀 [row]의 시작 요일.
List<int> _remainingDays(Object row, Object next) {
  final window = ScheduleWindow.of(row)!;
  final lost = window.overlappingDays(ScheduleWindow.of(next)!);
  return window.days.where((d) => !lost.contains(d)).toList();
}

/// 시작 요일을 [days]로 바꾼 [row] — `ScheduleWriter.setDays`가 쓰는 것과 같다.
Object _withDays(Object row, List<int> days) {
  Schedule set(Schedule s, List<int> days) =>
      s.copyWith(kind: ScheduleKind.weekly, daysOfWeek: days);
  return row is SchedulePair
      ? SchedulePair(
          on: set(row.on, days),
          off: set(
              row.off,
              Schedule.offLegDays(
                  kind: ScheduleKind.weekly,
                  daysOfWeek: days,
                  crossesMidnight: _crossesMidnight(scheduleDraftOf(row)))))
      : set(row as Schedule, days);
}

/// 켜면 구간의 두 행이 함께 켜진다.
Object _turnedOn(Object row) => row is SchedulePair
    ? SchedulePair(
        on: row.on.copyWith(enabled: true),
        off: row.off.copyWith(enabled: true))
    : (row as Schedule).copyWith(enabled: true);

/// [id]에 새로 만들 때의 내용. 편집기는 스마트 조건을 다루지 않아 비워 보내므로
/// 고치던 예약의 것을 옮긴다 — 그 기기의 행이 있으면 그 행, 더한 기기는 대표 행.
/// 안 옮기면 조건을 걸어 둔 예약이 조건 없이 돈다.
ScheduleDraft _filled(
    ScheduleDraft draft, ScheduleGroupRow? editing, String id) {
  final source = editing == null
      ? null
      : scheduleHead(editing.byDevice[id] ?? editing.representative);
  return _withoutTimer(ScheduleDraft(
    action: draft.action,
    offAction: draft.offAction,
    kind: draft.kind,
    hour: draft.hour,
    minute: draft.minute,
    endHour: draft.endHour,
    endMinute: draft.endMinute,
    daysOfWeek: draft.daysOfWeek,
    payload: draft.payload ?? source?.payload,
    guard: draft.clearGuard ? null : draft.guard ?? source?.guard,
    clearGuard: draft.clearGuard,
  ));
}

/// 구간에는 작동 시간을 싣지 않는다 — 끄기 예약이 따로 있고, 시간이 실린 온열
/// 매트 켜기는 재부팅 뒤 복원되지 않는다(R24).
ScheduleDraft _withoutTimer(ScheduleDraft d) {
  if (!d.isSpan || !(d.payload?.containsKey('duration_ms') ?? false)) return d;
  final rest = {...?d.payload}..remove('duration_ms');
  return ScheduleDraft(
    action: d.action,
    offAction: d.offAction,
    kind: d.kind,
    hour: d.hour,
    minute: d.minute,
    endHour: d.endHour,
    endMinute: d.endMinute,
    daysOfWeek: d.daysOfWeek,
    payload: rest.isEmpty ? null : rest,
    guard: d.guard,
    clearGuard: d.clearGuard,
  );
}

/// 견주기용 — 저장하면 생길 예약. id는 비어 있다.
Object _rowOf(ScheduleDraft d) {
  Schedule leg(ScheduleAction action, int hour, int minute,
          {Map<String, dynamic>? payload,
          ScheduleGuard? guard,
          List<int>? days}) =>
      Schedule(
          id: '',
          deviceId: '',
          action: action,
          payload: payload,
          kind: d.kind,
          hour: hour,
          minute: minute,
          daysOfWeek: days ?? d.daysOfWeek,
          enabled: true,
          guard: guard,
          nextRunAt: null,
          lastRunAt: null);
  final on =
      leg(d.action, d.hour, d.minute, payload: d.payload, guard: d.guard);
  return d.isSpan
      ? SchedulePair(
          on: on,
          off: leg(d.offAction!, d.endHour!, d.endMinute!,
              days: Schedule.offLegDays(
                  kind: d.kind,
                  daysOfWeek: d.daysOfWeek,
                  crossesMidnight: _crossesMidnight(d))))
      : on;
}

bool _crossesMidnight(ScheduleDraft d) => Schedule.spanCrossesMidnight(
    startHour: d.hour,
    startMinute: d.minute,
    endHour: d.endHour!,
    endMinute: d.endMinute!);
