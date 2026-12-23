import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

import '../../../core/theme/glass_palette.dart';
import '../../my_cage/presentation/widgets/management_widgets.dart';
import 'widgets/control/device_picker_page.dart';

/// 예약을 걸 수 있는 사육장 하나.
@immutable
class ScheduleTargetOption {
  const ScheduleTargetOption({
    required this.id,
    required this.name,
    this.overlaps = const [],
    this.unread = false,
  });

  final String id;
  final String name;

  /// 지금 고른 시간과 겹치는 기존 예약 글("16:35~17:30 · 화 수 목"). 한 줄씩 모두
  /// 보인다. 비어 있지 않으면 '예약 겹치는 기기' 묶음이다.
  final List<String> overlaps;

  /// 예약 목록을 읽지 못해 겹치는지 모른다. 안 겹치는 것처럼 그리지 않는다.
  final bool unread;
}

/// {예약 기기 선택}을 열고 고른 기기 id를 돌려준다. 뒤로가기·시스템 뒤로·[확인]이
/// 모두 같은 결과다(Figma 메모 `2481:15597`).
///
/// [selected] 중 [options]에 없는 기기는 버린다 — 화면에 안 보이는 기기에 예약이
/// 걸리지 않게. 하나라도 고른 채 열면 빈 결과는 나오지 않는다.
Future<Set<String>> openScheduleTargets(
  BuildContext context, {
  required List<ScheduleTargetOption> options,
  required Set<String> selected,
}) async {
  var picked = {
    for (final o in options)
      if (selected.contains(o.id)) o.id
  };
  // 제어 시트가 루트 내비게이터에 떠 있어 그 위로 연다.
  await Navigator.of(context, rootNavigator: true).push<void>(MaterialPageRoute(
      builder: (_) => ScheduleTargetScreen(
          options: options,
          selected: picked,
          onChanged: (next) => picked = next)));
  return picked;
}

/// {예약 기기 선택} 전체 화면(Figma `2379:11931`, 겹치는 기기가 있을 때
/// `2481:15530`). 오프라인 사육장도 고를 수 있다 — 예약은 서버가 가진다.
class ScheduleTargetScreen extends StatefulWidget {
  const ScheduleTargetScreen({
    super.key,
    required this.options,
    required this.selected,
    required this.onChanged,
  });

  final List<ScheduleTargetOption> options;

  /// 처음 고른 기기.
  final Set<String> selected;
  final ValueChanged<Set<String>> onChanged;

  static const confirmKey = Key('schedule_targets_confirm');

  @override
  State<ScheduleTargetScreen> createState() => _ScheduleTargetScreenState();
}

class _ScheduleTargetScreenState extends State<ScheduleTargetScreen> {
  late Set<String> _selected = widget.selected;

  PickerItem _item(ScheduleTargetOption o) => (
        id: o.id,
        name: o.name,
        notes: [
          ...o.overlaps,
          if (o.unread) 'schedule_targets_unread'.tr(),
        ],
        enabled: true,
      );

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.paddingOf(context).bottom;
    final available = [
      for (final o in widget.options)
        if (o.overlaps.isEmpty) _item(o)
    ];
    final overlapping = [
      for (final o in widget.options)
        if (o.overlaps.isNotEmpty) _item(o)
    ];
    return Scaffold(
      backgroundColor: context.glass.surfaceTint,
      body: Stack(children: [
        SafeArea(
          bottom: false,
          child: Column(children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: ManagementTopBar(
                  title: 'schedule_targets_title'.tr(),
                  onBack: () => Navigator.pop(context)),
            ),
            Expanded(
              child: SingleChildScrollView(
                // 원본 첫 제목 y118 = 헤더 106 + 12. "전체 선택"이 있는 제목은 위
                // 여백 4를 스스로 갖는다. 아래는 떠 있는 [확인](56, 66 위) + 16.
                padding: EdgeInsets.fromLTRB(
                    12, available.isEmpty ? 12 : 8, 12, bottom + 66 + 56 + 16),
                child: DevicePickerPage(
                  groups: [
                    PickerGroup(
                        key: 'available',
                        title: 'schedule_targets_available'
                            .tr(args: ['${available.length}']),
                        items: available),
                    PickerGroup(
                        key: 'overlap',
                        title: 'schedule_targets_overlap'.tr(),
                        items: overlapping,
                        selectAll: false),
                  ],
                  selected: _selected,
                  onChanged: (next) {
                    setState(() => _selected = next);
                    widget.onChanged(next);
                  },
                ),
              ),
            ),
          ]),
        ),
        Positioned(
          left: 12,
          right: 12,
          bottom: bottom + 66,
          child: ManagementButton(
              key: ScheduleTargetScreen.confirmKey,
              label: 'common_confirm'.tr(),
              onPressed: () => Navigator.pop(context)),
        ),
      ]),
    );
  }
}
