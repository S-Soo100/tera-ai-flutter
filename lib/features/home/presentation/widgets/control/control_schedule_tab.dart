import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../../core/theme/glass_palette.dart';
import '../../../../../shared/widgets/skeleton_loading.dart';
import '../../../../my_cage/presentation/widgets/management_widgets.dart';
import '../../../domain/schedule_batch.dart';
import '../../../domain/schedule_device.dart';
import '../../all_schedules_provider.dart';
import '../../schedule_flow.dart';
import '../device_sheet_parts.dart';
import '../schedule_device_badge.dart' show scheduleDeviceColor;
import '../schedule_editor_sheet.dart';
import 'control_parts.dart';
import 'schedule_edit_form.dart';
import 'schedule_list_parts.dart';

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
  static const retryKey = ScheduleRetryRow.retryKey;

  @override
  ConsumerState<ControlScheduleTab> createState() => ControlScheduleTabState();
}

class ControlScheduleTabState extends ConsumerState<ControlScheduleTab> {
  /// 열린 편집기. [ScheduleGroupRow]가 null이면 새 예약이다. key는 다른 예약의
  /// 값이 섞이지 않게 한다.
  ({ScheduleGroupRow? row, Key key})? _editing;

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

  void _open(ScheduleGroupRow? row) => _show((row: row, key: UniqueKey()));

  void _show(({ScheduleGroupRow? row, Key key})? next) {
    setState(() => _editing = next);
    // 긴 목록을 내려 본 자리에서 편집기 중간이 열리지 않게 맨 위로.
    final position = Scrollable.maybeOf(context)?.position;
    if (position != null && position.pixels > 0) position.jumpTo(0);
  }

  @override
  Widget build(BuildContext context) {
    final all = ref.watch(allSchedulesProvider);
    final names = watchCageNames(ref);
    final editing = _editing;
    return PopScope(
      // 저장하는 중이면 시트를 닫게 둔다 — 보내던 것은 끝까지 간다.
      canPop: !widget.active || editing == null || _sending,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) closeEditor();
      },
      child: editing == null
          ? _list(context, all, names)
          : _editor(editing.row, editing.key),
    );
  }

  Color _accent(BuildContext context) =>
      scheduleDeviceColor(context, widget.device) ?? context.glass.textPrimary;

  // ── 목록 ──

  Widget _list(BuildContext context, AsyncValue<AllSchedules> async,
      Map<String, String> names) {
    final all = async.valueOrNull;
    final own = widget.deviceId;
    if (all == null || !schedulesKnown(all, own)) {
      if (async.isLoading) return const SkeletonListLoading(itemCount: 2);
      final failed = _bulk ? all?.failed ?? names.keys.toSet() : {own!};
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        _Note(scheduleLoadFailedText(failed, names)),
        DeviceSheetCta(
            key: ControlScheduleTab.retryKey,
            label: 'common_retry'.tr(),
            color: _accent(context),
            onPressed: () => retrySchedules(ref)),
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
    final noTarget = _bulk && watchUsableIds(ref, widget.device).isEmpty;
    final failed = _bulk ? all.failed : const <String>{};

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (i, row) in rows.indexed) ...[
          if (i > 0) const SizedBox(height: 8),
          ScheduleRowCard(
              key: ValueKey(scheduleHead(row.representative).id),
              row: row,
              bulk: _bulk,
              names: names,
              onToggle: (v) => toggleScheduleFlow(context,
                  row: row, enabled: v, names: names),
              onEdit: () => _open(row)),
        ],
        if (failed.isNotEmpty)
          ScheduleRetryRow(scheduleLoadFailedText(failed, names),
              onRetry: async.isLoading ? null : () => retrySchedules(ref))
        else if (rows.isEmpty)
          _Note((noTarget && names.isNotEmpty
                  ? 'bulk_no_target'
                  : _bulk
                      ? 'bulk_schedule_empty'
                      : 'routine_schedule_empty')
              .tr()),
        if (rows.isNotEmpty) const SizedBox(height: kControlGap),
        DeviceSheetCta(
            key: ControlScheduleTab.addKey,
            label: 'home_sheet_add_schedule'.tr(),
            color: _accent(context),
            onPressed: noTarget ? null : () => _open(null)),
      ],
    );
  }

  // ── 편집 ──

  Widget _editor(ScheduleGroupRow? row, Key key) => ScheduleEditForm(
        key: key,
        device: widget.device,
        row: row,
        deviceId: widget.deviceId,
        layout: ScheduleEditorLayout.sheet,
        overlayRadius: BorderRadius.circular(16),
        onSending: (v) => setState(() => _sending = v),
        onDone: () => _show(null),
        builder: (context, body, onSave, onDelete) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            body,
            const SizedBox(height: kControlGap),
            DeviceSheetCta(
                key: ControlScheduleTab.saveKey,
                label: 'home_sheet_save_schedule'.tr(),
                color: _accent(context),
                onPressed: onSave),
            if (row != null) ...[
              const SizedBox(height: 8),
              SizedBox(
                height: 44,
                child: TextButton(
                  key: ControlScheduleTab.deleteKey,
                  onPressed: onDelete,
                  style: TextButton.styleFrom(
                      foregroundColor: context.glass.navSelected,
                      textStyle: managementStyle(context,
                              size: 18, weight: FontWeight.w600)
                          .copyWith(height: 28 / 18)),
                  child: Text('routine_delete_title'.tr()),
                ),
              ),
            ],
          ],
        ),
      );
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
