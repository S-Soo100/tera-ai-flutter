import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

import '../../../../../core/theme/glass_palette.dart';
import '../../../../../shared/widgets/figma_icon.dart';
import '../../../../my_cage/presentation/widgets/management_widgets.dart';
import 'control_parts.dart';

/// 고를 수 있는 한 줄. [enabled]가 false면 체크를 바꿀 수 없다.
typedef PickerItem = ({
  String id,
  String name,
  List<String> notes,
  bool enabled
});

/// 사육장 묶음 하나.
@immutable
class PickerGroup {
  const PickerGroup({
    required this.key,
    required this.title,
    required this.items,
    this.badge,
    this.hint,
    this.selectable = true,
    this.selectAll = true,
  });

  /// 테스트·상태용 이름.
  final String key;
  final String title;
  final List<PickerItem> items;

  /// 28 원 아이콘. 없으면 제목만 그린다("기기 전원 꺼짐").
  final String? badge;

  /// 왜 고를 수 없는 줄이 있는지.
  final String? hint;

  /// false면 체크 상자를 그리지 않는다.
  final bool selectable;

  /// 제목 옆에 "전체 선택"을 둔다.
  final bool selectAll;
}

/// {실행 기기 선택}(`2481:6181`·`2481:7308`)·{예약 기기 선택}(`2379:11931`) 목록.
/// 고른 결과는 부르는 쪽이 갖는다.
///
/// 한 대 이상은 남긴다 — 마지막 체크는 눌러도 풀리지 않고, "전체 취소"로 모두
/// 풀리게 되면 그 묶음의 첫 기기를 남긴다.
class DevicePickerPage extends StatelessWidget {
  const DevicePickerPage({
    super.key,
    required this.groups,
    required this.selected,
    required this.onChanged,
  });

  /// 빈 묶음은 그리지 않는다.
  final List<PickerGroup> groups;
  final Set<String> selected;

  /// null이면 볼 수만 있다(명령을 보내는 중).
  final ValueChanged<Set<String>>? onChanged;

  static Key rowKey(String id) => Key('device_picker_row_$id');
  static Key groupKey(String group) => Key('device_picker_all_$group');

  /// 지금 고를 수 있는 기기 중 고른 것 — 고른 뒤 끊긴 기기는 '한 대 남김'에 세지
  /// 않는다.
  Set<String> get _live => {
        for (final g in groups)
          if (g.selectable)
            for (final i in g.items)
              if (selected.contains(i.id)) i.id
      };

  void _toggle(String id) {
    final next = {...selected};
    if (!next.remove(id)) {
      next.add(id);
    } else if (_live.length == 1) {
      return;
    }
    onChanged!(next);
  }

  void _toggleAll(Iterable<String> ids, {required bool clear}) {
    final next = {...selected};
    if (clear) {
      next.removeAll(ids);
      if (_live.difference(ids.toSet()).isEmpty) next.add(ids.first);
    } else {
      next.addAll(ids);
    }
    onChanged!(next);
  }

  @override
  Widget build(BuildContext context) {
    final shown = [
      for (final g in groups)
        if (g.items.isNotEmpty) g
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (i, g) in shown.indexed) ...[
          if (i > 0) const SizedBox(height: 24),
          _header(context, g),
          const SizedBox(height: 8),
          ControlListCard(children: [
            for (final item in g.items)
              DevicePickerRow(
                key: rowKey(item.id),
                item: item,
                checked: g.selectable && selected.contains(item.id),
                selectable: g.selectable,
                onTap: g.selectable && item.enabled && onChanged != null
                    ? () => _toggle(item.id)
                    : null,
              ),
          ]),
          if (g.hint case final hint?) ControlHint(hint),
        ],
      ],
    );
  }

  Widget _header(BuildContext context, PickerGroup g) {
    final glass = context.glass;
    final style = managementStyle(context,
        weight: FontWeight.w600, color: glass.textTertiary);
    if (!g.selectable || !g.selectAll) {
      return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Text(g.title, style: style));
    }
    final ids = [
      for (final i in g.items)
        if (i.enabled) i.id
    ];
    final clear = ids.isNotEmpty && ids.every(selected.contains);
    final enabled = ids.isNotEmpty && onChanged != null;
    return Row(children: [
      SizedBox(width: g.badge == null ? 12 : 8),
      if (g.badge case final badge?) ...[
        FigmaIcon.metric(badge, size: 28),
        const SizedBox(width: 8),
      ],
      Expanded(child: Text(g.title, style: style)),
      Semantics(
        button: true,
        enabled: enabled,
        child: GestureDetector(
          key: groupKey(g.key),
          behavior: HitTestBehavior.opaque,
          onTap: enabled ? () => _toggleAll(ids, clear: clear) : null,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 4),
            child: Text((clear ? 'bulk_clear_all' : 'bulk_select_all').tr(),
                style: managementStyle(context,
                    color: enabled ? glass.navSelected : glass.textTertiary)),
          ),
        ),
      ),
    ]);
  }
}

/// 한 줄 — 48 높이, 설명이 있으면 64. 이름 16/600 왼쪽 16, 체크 24 오른쪽 16.
class DevicePickerRow extends StatelessWidget {
  const DevicePickerRow({
    super.key,
    required this.item,
    required this.checked,
    required this.selectable,
    required this.onTap,
  });

  final PickerItem item;
  final bool checked;
  final bool selectable;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final glass = context.glass;
    final row = ConstrainedBox(
      constraints: BoxConstraints(minHeight: item.notes.isEmpty ? 48 : 64),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Row(children: [
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(item.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: managementStyle(context, weight: FontWeight.w600)),
                for (final note in item.notes) ...[
                  const SizedBox(height: 3),
                  Text(note,
                      style: managementStyle(context,
                          size: 14, color: glass.textTertiary)),
                ],
              ],
            ),
          ),
          if (selectable) ...[
            const SizedBox(width: 12),
            FigmaIcon.tinted(
                checked
                    ? 'redesign_v2/check_box_400'
                    : 'redesign_v2/check_box_outline_blank_400',
                size: 24,
                color: checked && onTap != null
                    ? glass.navSelected
                    : glass.deviceOff),
          ],
        ]),
      ),
    );
    if (!selectable) return row;
    return MergeSemantics(
      child: Semantics(
        checked: checked,
        enabled: onTap != null,
        child: GestureDetector(
            behavior: HitTestBehavior.opaque, onTap: onTap, child: row),
      ),
    );
  }
}

/// 선택 화면의 머리 — 끌어내리는 바(58×4, 위에서 6)와 뒤로가기·제목. 목록이
/// 길어도 스크롤되지 않는다. 끌어내리면 [onDrag]로 움직인 거리를 알린다.
class DevicePickerTop extends StatelessWidget {
  const DevicePickerTop({
    super.key,
    required this.title,
    required this.onBack,
    required this.onDrag,
    required this.onDragEnd,
  });

  final String title;
  final VoidCallback onBack;
  final ValueChanged<double> onDrag;

  /// 손을 뗄 때의 아래쪽 속도(px/s).
  final ValueChanged<double> onDragEnd;

  static const grabberKey = Key('device_picker_grabber');

  @override
  Widget build(BuildContext context) => GestureDetector(
        behavior: HitTestBehavior.opaque,
        onVerticalDragUpdate: (d) => onDrag(d.delta.dy),
        onVerticalDragEnd: (d) => onDragEnd(d.velocity.pixelsPerSecond.dy),
        onVerticalDragCancel: () => onDragEnd(0),
        child: Stack(alignment: Alignment.topCenter, children: [
          Padding(
            // 머리 아래 16은 ControlSheetHeader가 갖는다 — 목록까지 20.
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 4),
            child: ControlSheetHeader(title: title, onBack: onBack),
          ),
          Positioned(
            top: 6,
            child: DecoratedBox(
              key: grabberKey,
              decoration: BoxDecoration(
                  color: context.glass.deviceOff,
                  borderRadius: BorderRadius.circular(2)),
              child: const SizedBox(width: 58, height: 4),
            ),
          ),
        ]),
      );
}
