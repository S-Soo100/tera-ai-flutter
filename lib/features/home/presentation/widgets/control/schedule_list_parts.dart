/// 예약 목록의 공용 조각 — 제어 시트의 예약 탭과 전체 화면 '기기 예약 설정'이 같은
/// 규칙으로 읽고 그린다.
library;

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../../core/theme/glass_palette.dart';
import '../../../../my_cage/presentation/supabase_module_providers.dart'
    show deviceListProvider;
import '../../../../my_cage/presentation/widgets/clip_toast.dart';
import '../../../../my_cage/presentation/widgets/management_widgets.dart';
import '../../../domain/enclosure_set.dart';
import '../../../domain/schedule_batch.dart';
import '../../../domain/schedule_device.dart';
import '../../../domain/schedule_last_run.dart';
import '../../all_schedules_provider.dart';
import '../../home_control_providers.dart';
import '../../home_set_providers.dart';
import '../../schedule_flow.dart';
import '../../schedule_providers.dart';
import 'schedule_group_card.dart';

/// 사육 모듈이 있는 사육장의 이름, 홈 순서. build에서 부른다.
Map<String, String> watchCageNames(WidgetRef ref) => {
      for (final s in ref.watch(homeDeviceSetsProvider).valueOrNull ??
          const <EnclosureSet>[])
        if (s.device?.id case final id?) id: s.homeLabel
    };

/// [device]를 일괄로 쓸 수 있는 사육장. 기능이 없는 것이 확실한 기기만 빠지고 끊긴
/// 기기와 상태를 모르는 기기는 남는다. build에서 부른다.
Set<String> watchUsableIds(WidgetRef ref, ScheduleDevice device) => ref
    .watch(bulkTargetsProvider(device)
        .select((l) => l.map((t) => t.deviceId).join(',')))
    .split(',')
    .where((id) => id.isNotEmpty)
    .toSet();

/// 보여 줄 목록을 읽었는가. [deviceId]가 null이면 일괄 — 한 대라도 읽었으면 된다.
bool schedulesKnown(AllSchedules? all, String? deviceId) =>
    all != null &&
    (deviceId == null
        ? all.byDevice.isNotEmpty || all.failed.isEmpty
        : all.byDevice.containsKey(deviceId));

/// 못 읽은 사육장([ids])을 이름으로 알리는 글.
String scheduleLoadFailedText(Set<String> ids, Map<String, String> names) {
  final failed = [
    for (final MapEntry(key: id, value: name) in names.entries)
      if (ids.contains(id)) 'bulk_quoted_name'.tr(args: [name])
  ];
  // 사육장 목록까지 못 읽으면 댈 이름이 없다.
  return failed.isEmpty
      ? 'schedule_load_failed'.tr()
      : 'schedule_load_failed_names'.tr(args: [failed.join(', ')]);
}

/// 목록을 다시 읽는다.
void retrySchedules(WidgetRef ref) {
  // 기기 목록을 못 읽어 예약을 못 읽은 것이면 거기부터 다시 읽는다.
  if (ref.read(homeDeviceSetsProvider).hasError) {
    ref
      ..invalidate(deviceListProvider)
      ..invalidate(enclosureSetsProvider)
      ..invalidate(homeDeviceSetsProvider);
  }
  ref.invalidate(allSchedulesProvider);
}

/// 줄의 기능. 모르는 동작이면 null.
ScheduleDevice? scheduleRowDevice(ScheduleGroupRow row) =>
    ScheduleDevice.of(scheduleHead(row.representative).action);

/// 예약 한 줄 — 진행 표시·마지막 실행·'전체' 판단과 온열 매트 잠금을 붙인
/// [ScheduleGroupCard].
class ScheduleRowCard extends ConsumerWidget {
  const ScheduleRowCard({
    super.key,
    required this.row,
    required this.bulk,
    required this.names,
    required this.onToggle,
    required this.onEdit,
    this.selected,
    this.onSelect,
  });

  final ScheduleGroupRow row;

  /// 일괄 목록의 줄. 아니면 한 사육장의 줄이라 다른 사육장을 적지 않는다(R20).
  final bool bulk;
  final Map<String, String> names;
  final ValueChanged<bool> onToggle;
  final VoidCallback onEdit;

  /// 삭제 모드의 선택 여부. null이면 삭제 모드가 아니다.
  final bool? selected;
  final VoidCallback? onSelect;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final device = scheduleRowDevice(row);
    final busy = !ref.watch(scheduleAskingProvider) &&
        ref.watch(
            scheduleWritingProvider.select((w) => isScheduleWriting(w, row)));
    final runs = <String, ScheduleLastRun>{
      for (final id in row.byDevice.keys)
        ...?ref.watch(scheduleLastRunsForProvider(id)).valueOrNull
    };
    // 온열 매트를 쓸 수 없는 사육장이 끼어 있으면 켜기·수정을 막는다. 끄기와
    // 삭제는 남은 예약을 정리할 수 있게 둔다(지금 예약 화면과 같은 규칙).
    final locked = device == ScheduleDevice.cool &&
        row.byDevice.keys
            .where((id) => !ref.watch(heaterAvailableForProvider(id)))
            .isNotEmpty;
    void unavailable() => showFeatureUnavailableToast(context);

    void toggle(bool v) => locked && v ? unavailable() : onToggle(v);
    final tap = selected != null
        ? onSelect ?? () {}
        : locked
            ? unavailable
            : onEdit;

    if (!bulk) {
      return ScheduleGroupCard.single(
          row: row,
          runs: runs,
          busy: busy,
          selected: selected,
          onToggle: toggle,
          onTap: tap);
    }
    final usable =
        device == null ? const <String>{} : watchUsableIds(ref, device);
    return ScheduleGroupCard.bulk(
        row: row,
        names: names,
        isAll: usable.isNotEmpty && usable.every(row.byDevice.containsKey),
        runs: runs,
        busy: busy,
        selected: selected,
        onToggle: toggle,
        onTap: tap);
  }
}

/// 못 읽은 사육장을 알리는 줄.
class ScheduleRetryRow extends StatelessWidget {
  const ScheduleRetryRow(this.text, {super.key, required this.onRetry});

  final String text;

  /// null이면 다시 읽는 중이다.
  final VoidCallback? onRetry;

  static const retryKey = Key('control_schedule_retry');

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
          key: retryKey,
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
