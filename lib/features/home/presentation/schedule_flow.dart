/// 예약 저장·켜고 끄기·삭제의 화면 흐름(통합제어) — 확인 창 → [ScheduleActions]
/// → 결과 안내. 제어 시트의 예약 탭과 전체 화면 '기기 예약 설정'이 함께 쓴다.
///
/// 어느 창에서든 아니라고 하면 **아무것도 보내지 않는다.** 여러 사육장 중 일부만
/// 문제여도 그 사육장만 빼고 진행하지 않는다.
///
/// 부르는 화면은 `allSchedulesProvider`를 구독하고 있어야 한다. 화면이 닫혀도
/// 보내던 것은 끝까지 가고 결과는 루트 Overlay에 뜬다([ControlFeedback]).
library;

import 'dart:async';

import 'package:clock/clock.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../shared/domain/keep_all_words.dart';
import '../../../shared/widgets/viva_modal.dart';
import '../domain/overlap_notice.dart';
import '../domain/schedule.dart';
import '../domain/schedule_batch.dart';
import '../domain/schedule_device.dart';
import 'all_schedules_provider.dart';
import 'overlap_notice_text.dart';
import 'schedule_actions.dart';
import 'schedule_writer.dart' show scheduleDraftOf;
import 'widgets/control_feedback.dart';
import 'widgets/schedule_editor_sheet.dart' show ScheduleDraft;

/// 지금 쓰고 있는 예약(줄을 대표하는 행의 id). 화면을 닫았다 다시 열어도 같은
/// 예약을 두 번 보내지 않게 화면 밖에 둔다. [isScheduleWriting]으로 본다.
final scheduleWritingProvider = StateProvider<Set<String>>((_) => const {});

/// 확인 창에서 답을 기다리는 중. 아직 보낸 것이 없으므로 화면은 진행 표시를
/// 하지 않는다.
final scheduleAskingProvider = StateProvider<bool>((_) => false);

/// 흐름은 한 번에 하나씩 돈다. 서로 겹치는 꺼진 예약 둘을 연달아 켜면, 앞의 것이
/// 켜지기 전에 뒤의 것이 겹침을 보아 둘 다 켜진다.
final _queueProvider = Provider((_) => _Queue());

class _Queue {
  Future<void> last = Future.value();
}

/// [row]를 쓰는 중인가. 목록이 새로 와 줄이 갈라져도 그 예약이 든 줄은 잠긴다.
bool isScheduleWriting(Set<String> writing, ScheduleGroupRow row) =>
    _headIds(row).any(writing.contains);

Iterable<String> _headIds(ScheduleGroupRow row) =>
    row.byDevice.values.map((r) => scheduleHead(r).id);

/// [draft]를 [deviceIds]에 저장한다. [editing]이면 그 줄을 고친다.
///
/// 한 사육장이라도 저장됐으면 true — 편집기를 닫는다. 취소했거나 하나도 저장되지
/// 않았으면 false — 편집기와 값을 남긴다. [names]는 기기 id → 사육장 이름(홈
/// 순서)이다. [announceSingle]은 일괄 화면에서 한 대에만 저장했을 때 그 이름을
/// 알린다(R21) — 일괄 목록에는 보이지 않기 때문이다.
Future<bool> saveScheduleFlow(
  BuildContext context, {
  required ScheduleDraft draft,
  required List<String> deviceIds,
  required Map<String, String> names,
  ScheduleGroupRow? editing,
  bool announceSingle = false,
}) =>
    _Flow(context, names).run(
      rows: [if (editing != null) editing],
      failedKey: 'schedule_save_failed_names',
      deviceIds: deviceIds,
      (flow) async {
        final actions = flow.actions;
        if (await flow.blockedByUnread(deviceIds)) return false;
        final overlaps = actions.overlaps(draft, deviceIds, editing: editing);
        final question = _OverlapQuestion(flow,
            message: 'schedule_overlap_title'.tr(),
            bulk: await flow
                .bulkNotices(actions.after(draft, deviceIds, editing: editing)),
            overlap: overlaps.isEmpty
                ? null
                : flow.overlapBody('schedule_overlap_body', draft, overlaps),
            confirmLabel: 'home_sheet_save_schedule'.tr());
        if (!await question.ask()) return false;
        final offline =
            await actions.offlineToStop(draft, deviceIds, editing: editing);
        if (!await flow
            .askOffline(offline, {...deviceIds, ...?editing?.byDevice.keys})) {
          return false;
        }
        if (!await question.askIfMissed()) return false;
        final result = await actions.save(draft, deviceIds,
            editing: editing, withoutStop: offline);
        flow.report(
          result,
          // 대상에서 뺀 사육장은 지우려던 것이다.
          failedKeyOf: (id) => deviceIds.contains(id)
              ? 'schedule_save_failed_names'
              : 'schedule_delete_failed_names',
          leftKey: ScheduleDevice.of(draft.action) == ScheduleDevice.mist
              ? 'schedule_old_not_changed'
              : 'schedule_old_left_running',
          nameTimer: deviceIds.length > 1,
          extra: [
            if (announceSingle &&
                deviceIds.length == 1 &&
                result.saved.isNotEmpty)
              'schedule_saved_one'.tr(args: [flow.name(deviceIds.single)]),
          ],
        );
        return result.saved.isNotEmpty;
      },
    );

/// [row]를 켜거나 끈다. 켤 때는 겹치는 예약이 있으면 묻고(B9), 끌 때는 도는
/// 기기가 끊겼을 때만 묻는다. 한 사육장이라도 바뀌었으면 true.
Future<bool> toggleScheduleFlow(
  BuildContext context, {
  required ScheduleGroupRow row,
  required bool enabled,
  required Map<String, String> names,
}) {
  final ids = row.byDevice.keys.toList();
  final failedKey =
      enabled ? 'schedule_on_failed_names' : 'schedule_off_failed_names';
  return _Flow(context, names).run(
    rows: [row],
    failedKey: failedKey,
    deviceIds: ids,
    (flow) async {
      final actions = flow.actions;
      _OverlapQuestion? question;
      if (enabled) {
        if (await flow.blockedByUnread(ids)) return false;
        final overlaps = actions.overlapsForEnable(row);
        question = _OverlapQuestion(flow,
            message: 'schedule_enable_title'.tr(),
            bulk: await flow.bulkNotices(actions.afterEnable(row)),
            overlap: overlaps.isEmpty
                ? null
                : flow.overlapBody('schedule_enable_body',
                    scheduleDraftOf(row.representative), overlaps),
            confirmLabel: 'schedule_enable_confirm'.tr());
        if (!await question.ask()) return false;
      }
      final offline = enabled
          ? await actions.offlineToStopForEnable(row)
          : await actions.offlineRunning(row);
      if (!await flow.askOffline(offline, {...ids})) return false;
      if (question != null && !await question.askIfMissed()) return false;
      final result =
          await actions.setEnabled(row, enabled, withoutStop: offline);
      flow.report(result,
          failedKeyOf: (_) => failedKey,
          leftKey: _isMist(row)
              ? 'schedule_old_not_changed'
              : 'schedule_old_left_running',
          nameTimer: ids.length > 1);
      return result.saved.isNotEmpty;
    },
  );
}

/// [rows]를 지운다. 여러 줄이어도 확인은 한 번이다. 하나라도 지웠으면 true.
Future<bool> removeScheduleFlow(
  BuildContext context, {
  required List<ScheduleGroupRow> rows,
  required Map<String, String> names,
}) {
  const failedKey = 'schedule_delete_failed_names';
  final ids = {for (final row in rows) ...row.byDevice.keys};
  return _Flow(context, names).run(
    rows: rows,
    failedKey: failedKey,
    deviceIds: ids,
    (flow) async {
      if (rows.isEmpty) return false;
      if (!await flow.ask(
          message: (flow.leavesOnOnly(rows)
                  ? 'routine_delete_off_warning'
                  : 'routine_delete_question')
              .tr(),
          confirmLabel: 'routine_delete_confirm'.tr())) {
        return false;
      }
      final actions = flow.actions;
      final offline = [
        for (final row in rows) await actions.offlineRunning(row)
      ];
      if (!await flow.askOffline(offline.expand((o) => o).toSet(), ids)) {
        return false;
      }
      // 한 줄씩 — 같은 사육장에 끄기 명령을 겹쳐 보내면 기기가 거절한다.
      final results = [
        for (final (i, row) in rows.indexed)
          await actions.remove(row, withoutStop: offline[i])
      ];
      flow.reportAll(results, failedKeyOf: (_) => failedKey);
      return results.any((r) => r.saved.isNotEmpty);
    },
  );
}

bool _isMist(ScheduleGroupRow row) =>
    ScheduleDevice.of(scheduleHead(row.representative).action) ==
    ScheduleDevice.mist;

/// 흐름 하나. 화면이 살아 있을 때 필요한 것을 모두 잡아 둔다.
class _Flow {
  _Flow(this._context, this._names)
      : _container = ProviderScope.containerOf(_context, listen: false),
        _feedback = ControlFeedback.of(_context);

  final BuildContext _context;
  final Map<String, String> _names;
  final ProviderContainer _container;
  final ControlFeedback _feedback;

  /// 확인 창을 띄우지 못하고 그만뒀을 때 알릴 말.
  late final String _abandoned;

  ScheduleActions get actions => _container.read(scheduleActionsProvider);

  /// [rows]를 잠그고 [body]를 돈다. 이미 쓰고 있는 예약이면 아무것도 하지 않는다.
  Future<bool> run(
    Future<bool> Function(_Flow flow) body, {
    required List<ScheduleGroupRow> rows,
    required String failedKey,
    required Iterable<String> deviceIds,
  }) async {
    final writing = _container.read(scheduleWritingProvider.notifier);
    if (rows.any((r) => isScheduleWriting(writing.state, r))) return false;
    final mine = rows.expand(_headIds).toSet();
    writing.state = {...writing.state, ...mine};
    _abandoned = failedKey.tr(args: [quoted(deviceIds)]);
    // 화면이 닫혀도 겹침을 볼 목록이 사라지지 않게 붙든다.
    final hold = _container.listen(allSchedulesProvider, (_, __) {});
    final queue = _container.read(_queueProvider);
    final before = queue.last;
    final done = Completer<void>();
    queue.last = done.future;
    try {
      await before;
      return await body(this);
    } catch (e, st) {
      debugPrint('[schedule-flow] failed: $e\n$st');
      _feedback.show(_abandoned);
      return false;
    } finally {
      done.complete();
      hold.close();
      if (writing.mounted) writing.state = writing.state.difference(mine);
    }
  }

  // ── 묻기 ──

  /// 아니라고 했거나 물을 화면이 없으면 false.
  Future<bool> ask({
    required String message,
    String? detail,
    required String confirmLabel,
  }) async {
    if (!_context.mounted) {
      // 끄려고 누르고 바로 닫은 사람이 꺼진 줄 알면 안 된다.
      _feedback.show(_abandoned);
      return false;
    }
    final asking = _container.read(scheduleAskingProvider.notifier);
    asking.state = true;
    try {
      return await showVivaModal(_context,
          message: message,
          detail: detail,
          cancelLabel: 'common_cancel'.tr(),
          confirmLabel: confirmLabel);
    } finally {
      if (asking.mounted) asking.state = false;
    }
  }

  /// 끊겨서 끌 수 없는 기기([offline])가 있으면 예약만 바꿀지 묻는다. [all]은 이번에
  /// 바뀌는 기기 전부 — 한 대뿐이면 이름을 덧붙이지 않는다.
  Future<bool> askOffline(Set<String> offline, Set<String> all) async =>
      offline.isEmpty ||
      await ask(
          message: 'schedule_stop_offline'.tr(),
          detail: all.length > 1 ? quoted(offline) : null,
          confirmLabel: 'schedule_stop_offline_confirm'.tr());

  /// 목록을 **서버에서 새로 읽고**, 못 읽은 기기가 있으면 이름을 알린다. 겹침을
  /// 모르는 채 저장하지 않는다.
  ///
  /// 화면이 붙들고 있던 목록으로 정하면, 다른 폰에서 지운 예약을 '똑같은 것이 이미
  /// 있다'고 보아 아무것도 만들지 않고 저장됐다고 끝난다.
  Future<bool> blockedByUnread(Iterable<String> ids) async {
    final all = await loadAllSchedules(_container, refresh: true);
    final unread = all == null ? ids.toSet() : actions.unread(ids);
    if (unread.isEmpty) return false;
    _feedback.show('schedule_load_failed_names'.tr(args: [quoted(unread)]));
    return true;
  }

  /// 일괄 타이머가 도는 사육장에서 새 예약이 이번에 어떻게 되는가.
  Future<List<OverlapNotice>> bulkNotices(
      Map<String, ScheduleAfter> after) async {
    final added = after.values.firstOrNull?.added;
    final device =
        added == null ? null : ScheduleDevice.of(scheduleHead(added).action);
    if (device == null) return const [];
    final ends = await actions.bulkEnds(device, after.keys);
    final now = clock.now();
    return [
      for (final MapEntry(key: id, value: end) in ends.entries)
        if (after[id] case (:final rows, :final added)?)
          if (saveOverlap(id, rows, added, end, now: now) case final notice?)
            notice
    ];
  }

  /// 기존 예약과 겹칠 때의 본문. [key]와 `_removed`·`_mixed`가 한 벌이다(R19·C33).
  String overlapBody(String key, ScheduleDraft draft,
          Map<String, List<Object>> overlaps) =>
      switch (overlapEffect(draft, overlaps)) {
        OverlapEffect.trimmed => key,
        OverlapEffect.removed => '${key}_removed',
        OverlapEffect.mixed => '${key}_mixed',
      }
          .tr(args: [quoted(overlaps.keys)]);

  /// [rows]의 끄기 낱개를 지우면 켜진 켜기 예약만 남는가 — 짝 id가 없는 옛
  /// 예약은 목록으로만 알 수 있다(지금 예약 화면과 같은 규칙).
  bool leavesOnOnly(List<ScheduleGroupRow> rows) {
    final all = _container.read(allSchedulesProvider).valueOrNull;
    final deleting = {for (final row in rows) ..._headIds(row)};
    return rows.expand((row) => row.byDevice.entries).any((e) {
      final off = e.value;
      if (off is! Schedule || !off.action.isOffAction) return false;
      return all?.byDevice[e.key]?.any((s) =>
              s.enabled &&
              !deleting.contains(s.id) &&
              s.action == off.action.onCounterpart) ??
          false;
    });
  }

  // ── 알리기 ──

  String name(String id) => _names[id] ?? 'home_value_none'.tr();

  /// `'크랑이 사육장', '거실'` — 홈 순서, 줄이지 않은 이름.
  String quoted(Iterable<String> ids) {
    final wanted = ids.toSet();
    return [
      ..._names.keys.where(wanted.contains),
      ...wanted.where((id) => !_names.containsKey(id)),
    ].map((id) => 'bulk_quoted_name'.tr(args: [name(id)])).join(', ');
  }

  void report(
    ScheduleSaveResult result, {
    required String Function(String id) failedKeyOf,
    required String leftKey,
    required bool nameTimer,
    List<String> extra = const [],
  }) =>
      reportAll([result],
          failedKeyOf: failedKeyOf,
          leftKey: leftKey,
          nameTimer: nameTimer,
          extra: extra);

  /// 안내는 하나다. 종류가 섞이면 위험한 것부터 한 줄씩 잇는다. 모두 됐으면 조용하다.
  void reportAll(
    List<ScheduleSaveResult> results, {
    required String Function(String id) failedKeyOf,
    String leftKey = 'schedule_old_left_running',
    bool nameTimer = false,
    List<String> extra = const [],
  }) {
    // 순서가 곧 위험한 순서다.
    final byKey = <String, Set<String>>{
      'schedule_stop_failed_check': {},
      'schedule_stop_failed_names': {},
      'schedule_stopped_not_saved': {},
      leftKey: {},
      'schedule_load_failed_names': {},
    };
    final ends = <String, DateTime>{};
    for (final r in results) {
      for (final MapEntry(key: id, value: why) in r.failed.entries) {
        final key = switch (why) {
          DeviceNotStopped(scheduleKept: false) => 'schedule_stop_failed_check',
          DeviceNotStopped() => 'schedule_stop_failed_names',
          StoppedButNotSaved() => 'schedule_stopped_not_saved',
          ScheduleListUnread() => 'schedule_load_failed_names',
          _ => failedKeyOf(id),
        };
        (byKey[key] ??= {}).add(id);
      }
      byKey[leftKey]!.addAll(r.overlapNotRemoved);
      ends.addAll(r.timerEndsAt);
    }
    final idsByEnd = <String, Set<String>>{};
    for (final MapEntry(key: id, value: at) in ends.entries) {
      (idsByEnd[DateFormat('HH:mm').format(at.toLocal())] ??= {}).add(id);
    }
    final lines = [
      for (final MapEntry(:key, value: ids) in byKey.entries)
        if (ids.isNotEmpty) key.tr(args: [quoted(ids)]),
      for (final MapEntry(key: at, value: ids) in idsByEnd.entries)
        nameTimer
            ? 'schedule_mat_ends_today_names'.tr(args: [quoted(ids), at])
            : 'schedule_mat_ends_today'.tr(args: [at]),
      ...extra,
    ];
    if (lines.isEmpty) return;
    _feedback.show(lines.join('\n'),
        duration: Duration(seconds: 2 + 2 * lines.length.clamp(1, 5)));
    if (byKey['schedule_load_failed_names']!.isNotEmpty) {
      _container.invalidate(allSchedulesProvider);
    }
  }
}

/// 도는 일괄 제어([bulk])와 기존 예약([overlap])을 **한 창에서** 묻는다.
class _OverlapQuestion {
  _OverlapQuestion(
    this._flow, {
    required this.message,
    required this.bulk,
    required this.overlap,
    required this.confirmLabel,
  });

  final _Flow _flow;
  final String message;
  final List<OverlapNotice> bulk;
  final String? overlap;
  final String confirmLabel;

  /// 말할 것이 없으면 묻지 않고 true.
  Future<bool> ask() async =>
      (bulk.isEmpty && overlap == null) || await _show(bulk);

  /// 쓰기 직전에 부른다. 창을 연 채 예약 시각이 지나 이어진다는 말이 거짓이
  /// 됐으면 고쳐서 한 번 더 묻는다.
  Future<bool> askIfMissed() async {
    final now = clock.now();
    final updated = [for (final n in bulk) missedWhileAsking(n, now)];
    return listEquals(updated, bulk) || await _show(updated);
  }

  Future<bool> _show(List<OverlapNotice> bulk) => _flow.ask(
      message: message,
      detail: keepAllWords([
        if (bulk.isNotEmpty)
          overlapNoticeText(bulk,
              names: _flow._names, now: clock.now(), saving: true),
        if (overlap case final overlap?) overlap,
      ].join('\n')),
      confirmLabel: confirmLabel);
}
