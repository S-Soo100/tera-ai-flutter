import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../../core/theme/glass_palette.dart';
import '../../../../../shared/widgets/skeleton_loading.dart';
import '../../../../my_cage/presentation/supabase_module_providers.dart'
    show deviceListProvider;
import '../../../../my_cage/presentation/widgets/management_widgets.dart';
import '../../../domain/enclosure_set.dart';
import '../../../domain/schedule.dart';
import '../../../domain/schedule_batch.dart';
import '../../../domain/schedule_device.dart';
import '../../../domain/schedule_last_run.dart';
import '../../all_schedules_provider.dart';
import '../../home_control_providers.dart';
import '../../home_set_providers.dart';
import '../../schedule_actions.dart';
import '../../schedule_flow.dart';
import '../../schedule_providers.dart';
import '../../schedule_target_screen.dart';
import '../control_loading_overlay.dart';
import '../device_sheet_parts.dart';
import '../schedule_device_badge.dart' show scheduleDeviceColor;
import '../schedule_editor_sheet.dart';
import 'control_parts.dart';
import 'schedule_group_card.dart';

/// 편집 중인 것. [row]가 null이면 새 예약이다.
///
/// 연 순간의 줄을 붙들어 두므로 그 사이 목록이 새로 와도 고치던 값이 남는다.
class _Editing {
  _Editing(this.row);

  final ScheduleGroupRow? row;

  /// 편집 본문을 새로 그릴 때마다 다른 예약이 섞이지 않게 한다.
  final key = UniqueKey();

  /// 본문이 마지막으로 알린 값.
  ScheduleDraft? draft;

  /// {예약 기기 선택}에서 고른 기기. null이면 기본값.
  Set<String>? targets;
}

/// 제어 시트의 예약 탭 — 목록과 편집(Figma 일괄 `2379:11880`·`2481:14933`,
/// 개별 `2481:16893`·`2481:16790`).
///
/// [deviceId]가 있으면 그 사육장의 예약만 보고 그 사육장 행에만 쓴다(R20). null이면
/// 일괄 — 2대 이상에 똑같이 걸린 예약만 보인다. 묻고 저장하고 알리는 것은
/// `schedule_flow.dart`가 한다.
class ControlScheduleTab extends ConsumerStatefulWidget {
  const ControlScheduleTab({
    super.key,
    required this.device,
    this.deviceId,
    this.active = true,
  });

  final ScheduleDevice device;
  final String? deviceId;

  /// 일반 탭으로 가면 false — 상태는 남기고 뒤로가기만 놓는다.
  final bool active;

  static const addKey = Key('control_schedule_add');
  static const saveKey = Key('control_schedule_save');
  static const deleteKey = Key('control_schedule_delete');
  static const retryKey = Key('control_schedule_retry');

  @override
  ConsumerState<ControlScheduleTab> createState() => ControlScheduleTabState();
}

class ControlScheduleTabState extends ConsumerState<ControlScheduleTab> {
  _Editing? _editing;

  /// 편집기에서 저장·삭제하는 중.
  bool _sending = false;

  bool get _bulk => widget.deviceId == null;

  /// 편집기가 열려 있으면 목록으로 돌아가고 true. 저장하는 중에는 돌아갈 편집기를
  /// 지우지 않는다(false) — 실패하면 그 값이 필요하다.
  bool closeEditor() {
    if (_editing == null || _sending) return false;
    _show(null);
    return true;
  }

  void _show(_Editing? next) {
    setState(() => _editing = next);
    // 긴 목록을 내려 본 자리에서 편집기 중간이 열리지 않게 맨 위로.
    final position = Scrollable.maybeOf(context)?.position;
    if (position != null && position.pixels > 0) position.jumpTo(0);
  }

  Future<void> _toggle(
      ScheduleGroupRow row, bool enabled, Map<String, String> names) async {
    await toggleScheduleFlow(context, row: row, enabled: enabled, names: names);
  }

  /// 편집기를 잠그고 [send]를 돈다. 됐으면 목록으로, 아니면 값을 남긴다.
  Future<void> _submit(Future<bool> Function() send) async {
    if (_sending) return;
    setState(() => _sending = true);
    final done = await send();
    if (!mounted) return;
    setState(() => _sending = false);
    if (done) _show(null);
  }

  Future<void> _pickTargets(_Editing editing, List<String> candidates,
      List<String> selected, Map<String, String> names) async {
    final draft = editing.draft;
    if (draft == null || _sending) return;
    final actions = ref.read(scheduleActionsProvider);
    final overlaps = actions.overlaps(draft, candidates, editing: editing.row);
    final unread = actions.unread(candidates);
    final picked = await openScheduleTargets(
      context,
      options: [
        for (final id in candidates)
          ScheduleTargetOption(
              id: id,
              name: names[id] ?? 'home_value_none'.tr(),
              overlaps: [
                for (final row in overlaps[id] ?? const <Object>[])
                  scheduleOverlapNote(row)
              ],
              unread: unread.contains(id)),
      ],
      selected: {...selected},
    );
    if (mounted && picked.isNotEmpty) {
      setState(() => editing.targets = picked);
    }
  }

  void _retry() {
    // 기기 목록을 못 읽어 예약을 못 읽은 것이면 거기부터 다시 읽는다.
    if (ref.read(homeDeviceSetsProvider).hasError) {
      ref
        ..invalidate(deviceListProvider)
        ..invalidate(enclosureSetsProvider)
        ..invalidate(homeDeviceSetsProvider);
    }
    ref.invalidate(allSchedulesProvider);
  }

  @override
  Widget build(BuildContext context) {
    final all = ref.watch(allSchedulesProvider);
    final names = {
      for (final s in ref.watch(homeDeviceSetsProvider).valueOrNull ??
          const <EnclosureSet>[])
        if (s.device?.id case final id?) id: s.homeLabel
    };
    final editing = _editing;
    return PopScope(
      // 저장하는 중이면 시트를 닫게 둔다 — 보내던 것은 끝까지 간다.
      canPop: !widget.active || editing == null || _sending,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) closeEditor();
      },
      child: editing == null
          ? _list(context, all, names)
          : _editor(context, editing, names),
    );
  }

  Color _accent(BuildContext context) =>
      scheduleDeviceColor(context, widget.device) ?? context.glass.textPrimary;

  // ── 목록 ──

  Widget _list(BuildContext context, AsyncValue<AllSchedules> async,
      Map<String, String> names) {
    final all = async.valueOrNull;
    final own = widget.deviceId;
    final known = all != null &&
        (_bulk
            ? all.byDevice.isNotEmpty || all.failed.isEmpty
            : all.byDevice.containsKey(own));
    if (!known) {
      if (async.isLoading) return const SkeletonListLoading(itemCount: 2);
      final failed = _bulk ? all?.failed ?? names.keys.toSet() : {own!};
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        _Note(_loadFailed(failed, names)),
        DeviceSheetCta(
            key: ControlScheduleTab.retryKey,
            label: 'common_retry'.tr(),
            color: _accent(context),
            onPressed: _retry),
      ]);
    }

    final rows = [
      for (final row in groupSchedules({
        for (final MapEntry(key: id, value: list) in all.byDevice.entries)
          if (_bulk || id == own)
            id: [
              for (final s in list)
                if (ScheduleDevice.of(s.action) == widget.device) s
            ]
      }))
        if (!_bulk || row.isBatch) row
    ];
    final usable = _bulk ? _usableIds() : const <String>{};
    final writing = ref.watch(scheduleAskingProvider)
        ? const <String>{}
        : ref.watch(scheduleWritingProvider);
    final runs = <String, ScheduleLastRun>{
      for (final id in {for (final row in rows) ...row.byDevice.keys})
        ...?ref.watch(scheduleLastRunsForProvider(id)).valueOrNull
    };
    final failed = _bulk ? all.failed : const <String>{};

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (i, row) in rows.indexed) ...[
          if (i > 0) const SizedBox(height: 8),
          _card(row, names, usable, runs, isScheduleWriting(writing, row)),
        ],
        if (failed.isNotEmpty)
          _RetryRow(_loadFailed(failed, names),
              onRetry: async.isLoading ? null : _retry)
        else if (rows.isEmpty)
          _Note((_bulk && usable.isEmpty && names.isNotEmpty
                  ? 'bulk_no_target'
                  : 'routine_schedule_empty')
              .tr()),
        if (rows.isNotEmpty) const SizedBox(height: kControlGap),
        DeviceSheetCta(
            key: ControlScheduleTab.addKey,
            label: 'home_sheet_add_schedule'.tr(),
            color: _accent(context),
            onPressed:
                _bulk && usable.isEmpty ? null : () => _show(_Editing(null))),
      ],
    );
  }

  Widget _card(ScheduleGroupRow row, Map<String, String> names,
      Set<String> usable, Map<String, ScheduleLastRun> runs, bool busy) {
    final key = ValueKey(scheduleHead(row.representative).id);
    void onToggle(bool v) => _toggle(row, v, names);
    void onTap() => _show(_Editing(row));
    return _bulk
        ? ScheduleGroupCard.bulk(
            key: key,
            row: row,
            names: names,
            isAll: usable.isNotEmpty && usable.every(row.byDevice.containsKey),
            runs: runs,
            busy: busy,
            onToggle: onToggle,
            onTap: onTap)
        : ScheduleGroupCard.single(
            key: key,
            row: row,
            runs: runs,
            busy: busy,
            onToggle: onToggle,
            onTap: onTap);
  }

  String _loadFailed(Set<String> ids, Map<String, String> names) {
    final failed = [
      for (final MapEntry(key: id, value: name) in names.entries)
        if (ids.contains(id)) 'bulk_quoted_name'.tr(args: [name])
    ];
    // 사육장 목록까지 못 읽으면 댈 이름이 없다.
    return failed.isEmpty
        ? 'schedule_load_failed'.tr()
        : 'schedule_load_failed_names'.tr(args: [failed.join(', ')]);
  }

  /// 이 기능을 일괄로 쓸 수 있는 사육장. 기능이 없는 것이 확실한 기기만 빠지고
  /// 끊긴 기기와 상태를 모르는 기기는 남는다.
  Set<String> _usableIds() => ref
      .watch(bulkTargetsProvider(widget.device)
          .select((l) => l.map((t) => t.deviceId).join(',')))
      .split(',')
      .where((id) => id.isNotEmpty)
      .toSet();

  // ── 편집 ──

  Widget _editor(
      BuildContext context, _Editing editing, Map<String, String> names) {
    final row = editing.row;
    final own = widget.deviceId;
    final pickable = names.length > 1;
    final usable = _bulk || pickable ? _usableIds() : const <String>{};
    final kept = {if (own != null) own, ...?row?.byDevice.keys};
    // 홈 순서. 지금 쓰는 사육장은 일괄로 다룰 수 없는 기기여도 넣는다.
    final candidates = [
      ...names.keys.where((id) => usable.contains(id) || kept.contains(id)),
      ...kept.where((id) => !names.containsKey(id)),
    ];
    final chosen = editing.targets ??
        row?.byDevice.keys.toSet() ??
        (own != null ? {own} : usable);
    final targets = candidates.where(chosen.contains).toList();
    final draft = editing.draft;
    final ready = draft != null && targets.isNotEmpty && !_sending;
    final representative = row?.representative;

    final form = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ScheduleEditorBody(
          key: editing.key,
          device: row == null ? widget.device : null,
          initial: representative is Schedule ? representative : null,
          initialPair: representative is SchedulePair ? representative : null,
          matSpan: true,
          layout: ScheduleEditorLayout.sheet,
          targets: !pickable || targets.isEmpty
              ? null
              : ScheduleEditorTargets(
                  names: [
                    for (final id in targets)
                      names[id] ?? 'home_value_none'.tr()
                  ],
                  isAll: usable.isNotEmpty && usable.every(targets.contains),
                  onTap: ready
                      ? () => _pickTargets(editing, candidates, targets, names)
                      : null,
                ),
          onChanged: (d) => setState(() => editing.draft = d),
        ),
        const SizedBox(height: kControlGap),
        DeviceSheetCta(
          key: ControlScheduleTab.saveKey,
          label: 'home_sheet_save_schedule'.tr(),
          color: _accent(context),
          onPressed: ready
              ? () => _submit(() => saveScheduleFlow(context,
                  draft: draft,
                  deviceIds: targets,
                  names: names,
                  editing: row,
                  announceSingle: _bulk))
              : null,
        ),
        if (row != null) ...[
          const SizedBox(height: 8),
          SizedBox(
            height: 44,
            child: TextButton(
              key: ControlScheduleTab.deleteKey,
              onPressed: _sending
                  ? null
                  : () => _submit(() =>
                      removeScheduleFlow(context, rows: [row], names: names)),
              style: TextButton.styleFrom(
                  foregroundColor: context.glass.navSelected,
                  textStyle: managementStyle(context,
                      size: 18, weight: FontWeight.w600)),
              child: Text('routine_delete_title'.tr()),
            ),
          ),
        ],
      ],
    );
    return Stack(children: [
      form,
      if (_sending && !ref.watch(scheduleAskingProvider))
        Positioned.fill(
            child:
                ControlLoadingOverlay(borderRadius: BorderRadius.circular(16))),
    ]);
  }
}

/// 목록 대신 보이는 글.
class _Note extends StatelessWidget {
  const _Note(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 24),
        child: Text(text,
            textAlign: TextAlign.center,
            style: managementStyle(context,
                size: 14, color: context.glass.textTertiary)),
      );
}

/// 일부 사육장만 못 읽었을 때 목록 아래에 붙는 줄.
class _RetryRow extends StatelessWidget {
  const _RetryRow(this.text, {required this.onRetry});

  final String text;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final glass = context.glass;
    return Padding(
      padding: const EdgeInsets.only(left: 12, top: 8),
      child: Row(children: [
        Expanded(
          child: Text(text,
              style: managementStyle(context,
                  size: 14, color: glass.textTertiary)),
        ),
        const SizedBox(width: 8),
        TextButton(
          key: ControlScheduleTab.retryKey,
          onPressed: onRetry,
          style: TextButton.styleFrom(
              foregroundColor: glass.textSecondary,
              textStyle:
                  managementStyle(context, size: 14, weight: FontWeight.w600)),
          child: Text('common_retry'.tr()),
        ),
      ]),
    );
  }
}
