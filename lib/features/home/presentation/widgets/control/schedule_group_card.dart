import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

import '../../../../../core/theme/glass_palette.dart';
import '../../../../../shared/domain/num_format.dart';
import '../../../../../shared/widgets/figma_icon.dart';
import '../../../../my_cage/presentation/widgets/management_widgets.dart';
import '../../../domain/cage_labels.dart';
import '../../../domain/schedule.dart';
import '../../../domain/schedule_batch.dart';
import '../../../domain/schedule_device.dart';
import '../../../domain/schedule_last_run.dart';
import '../../routine_settings_screen.dart'
    show scheduleLastRunLabel, scheduleSingleTitle;
import '../control_loading_overlay.dart';
import '../schedule_device_badge.dart';
import '../schedule_switch.dart';
import 'control_parts.dart';

/// 예약의 시각 글 — 구간은 `12:00~15:30`, 시점은 지금 목록과 같은 글
/// (분무 `08:00 5초`, 끄기만 있는 옛 예약 `09:00 환기 끄기`).
String scheduleRowTitle(Object row) => switch (row) {
      SchedulePair(:final on, :final off) => '${on.hhmm}~${off.hhmm}',
      Schedule() => scheduleSingleTitle(row, ScheduleDevice.of(row.action)),
      _ => '',
    };

/// {예약 기기 선택}에서 겹치는 기존 예약 한 줄 — `16:35~17:30 · 화 수 목`.
String scheduleOverlapNote(Object row) =>
    '${scheduleRowTitle(row)} · ${_repeat(row)}';

/// [row]의 요일 — 짝이면 켜기 행의 요일.
String _repeat(Object row) {
  final s = _head(row);
  return repeatLabel(s.kind, s.daysOfWeek);
}

Schedule _head(Object row) => row is SchedulePair ? row.on : row as Schedule;

/// 예약 목록 한 줄(Figma 일괄 `2379:11880`·`2481:8733`, 개별 `2481:16893`).
///
/// 값과 콜백만 받는다 — 겹침 확인·끄기 명령·REST는 부르는 쪽이 한다.
class ScheduleGroupCard extends StatefulWidget {
  /// 한 사육장의 예약. 다른 사육장 수·이름을 적지 않는다(R20).
  const ScheduleGroupCard.single({
    super.key,
    required this.row,
    this.runs = const {},
    this.busy = false,
    this.selected,
    required this.onToggle,
    required this.onTap,
  })  : names = null,
        isAll = false;

  /// 여러 사육장에 똑같이 걸린 예약.
  const ScheduleGroupCard.bulk({
    super.key,
    required this.row,
    required Map<String, String> this.names,
    required this.isAll,
    this.runs = const {},
    this.busy = false,
    this.selected,
    required this.onToggle,
    required this.onTap,
  });

  final ScheduleGroupRow row;

  /// 기기 id → 사육장 이름. [row]의 기기가 모두 들어 있어야 한다. 개별이면 null.
  final Map<String, String>? names;

  /// 이 기능을 쓸 수 있는 사육장이 모두 들어 있다("전체").
  final bool isAll;

  /// 예약 행 id → 마지막 실행. 여러 기기 것을 한데 담아도 된다.
  final Map<String, ScheduleLastRun> runs;

  /// 이 예약을 쓰는 중 — 스위치와 수정을 잠그고 shimmer를 흘린다.
  final bool busy;

  /// 삭제 모드에서 골랐는가. null이면 삭제 모드가 아니다 — 스위치가 왼쪽으로
  /// 밀리고 체크 24가 붙는다(Figma 1107:10246).
  final bool? selected;

  final ValueChanged<bool> onToggle;

  /// 카드를 누름(수정, 삭제 모드면 고르기). [자세히] 줄은 따로다.
  final VoidCallback onTap;

  static const titleKey = Key('schedule_group_title');

  /// [자세히]·[숨기기] 줄.
  static const detailsKey = Key('schedule_group_details');
  static const checkKey = Key('schedule_group_check');

  @override
  State<ScheduleGroupCard> createState() => _ScheduleGroupCardState();
}

class _ScheduleGroupCardState extends State<ScheduleGroupCard> {
  bool _open = false;

  ScheduleLastRun? _lastRun(Object row) => latestOf(
      widget.runs,
      switch (row) {
        SchedulePair(:final on, :final off) => [on.id, off.id],
        _ => [_head(row).id],
      });

  /// 마지막 실행 글과 그것이 실패인지. 일괄이면 실패한 곳과 건너뛴 곳을 따로
  /// 적는다.
  List<(String, bool)> _lastRunNotes() {
    final names = widget.names;
    if (names == null) {
      final run = _lastRun(widget.row.representative);
      return [
        if (run != null) (scheduleLastRunLabel(run), run.failureKey != null)
      ];
    }
    List<String> where(bool Function(ScheduleLastRun run) test) => [
          for (final MapEntry(key: id, value: row)
              in widget.row.byDevice.entries)
            if (_lastRun(row) case final run? when test(run)) names[id] ?? '--'
        ];
    final failed = where((r) => r.failureKey != null);
    final skipped = where((r) => r.bulkSkipped);
    return [
      if (failed.isNotEmpty)
        (
          'schedule_last_run_failed_names'.tr(args: [targetNames(failed)]),
          true
        ),
      if (skipped.isNotEmpty)
        (
          'schedule_last_run_bulk_skipped_names'
              .tr(args: [targetNames(skipped)]),
          false
        ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final glass = context.glass;
    final row = widget.row.representative;
    final device = ScheduleDevice.of(_head(row).action);
    final names = widget.names;
    // 말줄임하지 않는다 — 실패한 사육장 이름이나 경고가 잘리면 없는 것과 같다.
    Widget note(String text, {bool strong = false}) => Padding(
        padding: const EdgeInsets.only(top: 4),
        child: Text(text,
            style: managementStyle(context,
                size: 14,
                color: strong ? glass.textSecondary : glass.textTertiary)));

    final head = Semantics(
        checked: widget.selected,
        child: InkWell(
          onTap: widget.onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 72),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Row(children: [
                ScheduleDeviceBadge(device),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // 줄이 바뀌거나 잘리면 끝나는 시각을 모른다. 자리가 모자랄 때만
                      // 줄여 그린다.
                      FittedBox(
                        key: ScheduleGroupCard.titleKey,
                        fit: BoxFit.scaleDown,
                        child: Text(scheduleRowTitle(row),
                            maxLines: 1,
                            style: managementStyle(context,
                                weight: FontWeight.w600)),
                      ),
                      const SizedBox(height: 4),
                      Text(_repeat(row),
                          style: managementStyle(context, size: 14)),
                      if (_head(row).guard case final g? when g.enabled)
                        note(_guardLabel(g)),
                      if (widget.row.isMixed)
                        note('routine_pair_skewed'.tr(), strong: true),
                      for (final (text, failed) in _lastRunNotes())
                        note(text, strong: failed),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                ScheduleSwitch(
                    value: widget.row.enabled,
                    semanticLabel: scheduleRowTitle(row),
                    color: scheduleDeviceColor(context, device) ??
                        glass.textPrimary,
                    onChanged: widget.onToggle),
                if (widget.selected case final selected?) ...[
                  const SizedBox(width: 8),
                  FigmaIcon.tinted(
                      selected
                          ? 'redesign_v2/check_box_400'
                          : 'redesign_v2/check_box_outline_blank_400',
                      key: ScheduleGroupCard.checkKey,
                      size: 24,
                      color: selected ? glass.navSelected : glass.deviceOff),
                ],
              ]),
            ),
          ),
        ));

    return Material(
      color: glass.surfaceHeader,
      borderRadius: BorderRadius.circular(16),
      clipBehavior: Clip.antiAlias,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (widget.busy)
            Stack(children: [
              head,
              const Positioned.fill(
                  child:
                      ControlLoadingOverlay(borderRadius: BorderRadius.zero)),
            ])
          else
            head,
          if (names != null) ...[
            _details(context),
            if (_open)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                child: ScheduleTargetNames([
                  for (final id in widget.row.byDevice.keys) names[id] ?? '--'
                ]),
              ),
          ],
        ],
      ),
    );
  }

  Widget _details(BuildContext context) {
    final glass = context.glass;
    return Semantics(
      button: true,
      expanded: _open,
      child: InkWell(
        key: ScheduleGroupCard.detailsKey,
        onTap: () => setState(() => _open = !_open),
        // 선은 이 줄의 위 끝에 겹쳐 그린다 — 줄 높이가 정확히 44다.
        child: DecoratedBox(
          decoration: BoxDecoration(
              border: Border(top: BorderSide(color: glass.outline))),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 44),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(children: [
                Expanded(
                  child: Text(
                      scheduleTargetCount(widget.row.byDevice.length,
                          isAll: widget.isAll),
                      style: managementStyle(context)),
                ),
                Text((_open ? 'schedule_card_hide' : 'schedule_card_show').tr(),
                    style: managementStyle(context, color: glass.textTertiary)),
                const SizedBox(width: 4),
                ScheduleChevron(
                    quarterTurns: _open ? 3 : 1, color: glass.textTertiary),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

/// `습도>70%면 건너뜀` — 지금 목록과 같은 글.
String _guardLabel(ScheduleGuard g) =>
    'routine_guard_chip_${g.type.wire.substring('skip_when_'.length)}'
        .tr(args: [formatCompact(g.value, maxFractionDigits: 2)]);
