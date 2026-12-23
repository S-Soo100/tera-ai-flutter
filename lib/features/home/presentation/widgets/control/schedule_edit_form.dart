import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../domain/schedule.dart';
import '../../../domain/schedule_batch.dart';
import '../../../domain/schedule_device.dart';
import '../../all_schedules_provider.dart';
import '../../schedule_actions.dart';
import '../../schedule_flow.dart';
import '../../schedule_target_screen.dart';
import '../control_loading_overlay.dart';
import '../schedule_editor_sheet.dart';
import 'schedule_group_card.dart';
import 'schedule_list_parts.dart';

/// 본문과 버튼을 자리에 놓는다. [onSave]·[onDelete]가 null이면 지금 누를 수 없다.
typedef ScheduleEditFormBuilder = Widget Function(BuildContext context,
    Widget body, VoidCallback? onSave, VoidCallback? onDelete);

/// 예약 편집 한 벌(통합제어) — 시각·요일과 예약 기기를 고치고 저장·삭제한다. 제어
/// 시트의 예약 탭과 전체 화면이 함께 쓰고, 놓는 자리만 [builder]로 다르다.
///
/// 연 순간의 [row]를 붙들어 두므로 그 사이 목록이 새로 와도 고치던 값이 남는다.
/// 다른 예약을 열 때는 새 key를 준다. 묻고 저장하고 알리는 것은
/// `schedule_flow.dart`가 한다.
class ScheduleEditForm extends ConsumerStatefulWidget {
  const ScheduleEditForm({
    super.key,
    this.device,
    this.row,
    required this.deviceId,
    required this.layout,
    required this.builder,
    required this.onDone,
    this.onSending,
    this.overlayRadius = BorderRadius.zero,
  }) : assert(device != null || row != null);

  /// 새 예약의 기능. 수정이면 [row]의 것을 쓴다.
  final ScheduleDevice? device;

  /// 고칠 줄. null이면 새 예약.
  final ScheduleGroupRow? row;

  /// 이 사육장에서 열었다. null이면 일괄 — 기본 기기가 전체이고, 한 대에만
  /// 저장하면 그 이름을 알린다(R21).
  final String? deviceId;

  final ScheduleEditorLayout layout;
  final ScheduleEditFormBuilder builder;

  /// 저장하거나 지웠다. 화면이 닫힌 뒤에는 부르지 않는다.
  final VoidCallback onDone;

  /// 저장·삭제가 시작되고(true) 끝날 때(false).
  final ValueChanged<bool>? onSending;

  final BorderRadius overlayRadius;

  @override
  ConsumerState<ScheduleEditForm> createState() => _ScheduleEditFormState();
}

class _ScheduleEditFormState extends ConsumerState<ScheduleEditForm> {
  /// 본문이 마지막으로 알린 값.
  ScheduleDraft? _draft;

  /// {예약 기기 선택}에서 고른 기기. null이면 기본값.
  Set<String>? _picked;

  bool _sending = false;

  /// 잠그고 [send]를 돈다. 됐으면 [ScheduleEditForm.onDone], 아니면 값을 남긴다.
  Future<void> _submit(Future<bool> Function() send) async {
    if (_sending) return;
    _setSending(true);
    final done = await send();
    if (!mounted) return;
    _setSending(false);
    if (done) widget.onDone();
  }

  void _setSending(bool v) {
    setState(() => _sending = v);
    widget.onSending?.call(v);
  }

  Future<void> _pickTargets(List<String> candidates, List<String> selected,
      Map<String, String> names) async {
    final draft = _draft;
    if (draft == null || _sending) return;
    final actions = ref.read(scheduleActionsProvider);
    final overlaps = actions.overlaps(draft, candidates, editing: widget.row);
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
    if (mounted && picked.isNotEmpty) setState(() => _picked = picked);
  }

  @override
  Widget build(BuildContext context) {
    // 겹침을 볼 목록이 화면이 떠 있는 동안 사라지지 않게 붙든다.
    ref.listen(allSchedulesProvider, (_, __) {});
    final names = watchCageNames(ref);
    final row = widget.row;
    final own = widget.deviceId;
    final device = row == null ? widget.device : scheduleRowDevice(row);
    // 동작을 모르는 옛 예약은 어느 사육장에 걸 수 있는지도 모른다.
    final pickable = device != null && names.length > 1;
    final usable = device != null && (own == null || pickable)
        ? watchUsableIds(ref, device)
        : const <String>{};
    final kept = {if (own != null) own, ...?row?.byDevice.keys};
    // 홈 순서. 지금 쓰는 사육장은 일괄로 다룰 수 없는 기기여도 넣는다.
    final candidates = [
      ...names.keys.where((id) => usable.contains(id) || kept.contains(id)),
      ...kept.where((id) => !names.containsKey(id)),
    ];
    final chosen =
        _picked ?? row?.byDevice.keys.toSet() ?? (own != null ? {own} : usable);
    final targets = candidates.where(chosen.contains).toList();
    final draft = _draft;
    final ready = draft != null && targets.isNotEmpty && !_sending;
    final representative = row?.representative;

    final body = ScheduleEditorBody(
      device: row == null ? device : null,
      initial: representative is Schedule ? representative : null,
      initialPair: representative is SchedulePair ? representative : null,
      matSpan: true,
      layout: widget.layout,
      targets: !pickable || targets.isEmpty
          ? null
          : ScheduleEditorTargets(
              names: [
                for (final id in targets) names[id] ?? 'home_value_none'.tr()
              ],
              isAll: usable.isNotEmpty && usable.every(targets.contains),
              onTap:
                  ready ? () => _pickTargets(candidates, targets, names) : null,
            ),
      onChanged: (d) => setState(() => _draft = d),
    );
    return Stack(children: [
      widget.builder(
        context,
        body,
        ready
            ? () => _submit(() => saveScheduleFlow(context,
                draft: draft,
                deviceIds: targets,
                names: names,
                editing: row,
                announceSingle: own == null))
            : null,
        row == null || _sending
            ? null
            : () => _submit(
                () => removeScheduleFlow(context, rows: [row], names: names)),
      ),
      if (_sending && !ref.watch(scheduleAskingProvider))
        Positioned.fill(
            child: ControlLoadingOverlay(borderRadius: widget.overlayRadius)),
    ]);
  }
}
