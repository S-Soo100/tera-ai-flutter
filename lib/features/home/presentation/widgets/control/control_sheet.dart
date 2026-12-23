import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../../core/config/feature_flags.dart';
import '../../../../../core/theme/glass_palette.dart';
import '../../../../my_cage/presentation/widgets/management_widgets.dart';
import '../../../domain/schedule_device.dart';
import '../../home_control_providers.dart';
import '../device_control_sheet.dart' show openDeviceControlSheet;
import '../device_sheet_parts.dart';
import 'control_general_tab.dart';
import 'control_parts.dart';

export '../device_sheet_parts.dart' show DeviceControlTab;

/// 시트가 제어하는 범위. 연 뒤에는 바뀌지 않는다 — 홈이 보고 있는 사육장
/// (`currentDeviceIdProvider`)이 바뀌어도 시트는 연 기기를 제어한다.
sealed class ControlScope {
  const ControlScope();

  /// 사육장 하나. [title]은 카드 홈에서 열 때의 사육장 이름이다.
  const factory ControlScope.single(String deviceId, {String? title}) =
      SingleScope;

  /// 여러 사육장(일괄 제어).
  const factory ControlScope.bulk() = BulkScope;
}

class SingleScope extends ControlScope {
  const SingleScope(this.deviceId, {this.title});

  final String deviceId;
  final String? title;
}

class BulkScope extends ControlScope {
  const BulkScope();
}

/// 제어 시트를 연다. 통합제어 스위치([integratedControlProvider])가 꺼져
/// 있으면 지금 시트다.
Future<void> openControlSheet(
  BuildContext context,
  WidgetRef ref, {
  required ControlScope scope,
  required ScheduleDevice device,
  DeviceControlTab initialTab = DeviceControlTab.immediate,
}) {
  // 일괄 시트는 계획 Task 5에서 붙는다. 그 전에는 여는 곳이 없다.
  final single = switch (scope) {
    SingleScope() => scope,
    BulkScope() => throw UnsupportedError('일괄 제어 시트는 아직 없다'),
  };
  if (!ref.read(integratedControlProvider)) {
    return openDeviceControlSheet(context, ref, single.deviceId, device,
        initialTab: initialTab);
  }
  return showDeviceSheet<void>(
      context,
      (_) =>
          ControlSheet(scope: single, device: device, initialTab: initialTab));
}

/// 새 개별 제어 시트(Figma `2481:16027` "개별 시트 모든 케이스").
///
/// 예약 탭은 계획 Task 6에서 채운다 — 지금 시트의 예약 탭은 그 시트의 상태
/// 클래스 안에 있고 홈이 보고 있는 사육장의 예약만 읽어 여기서 쓸 수 없다.
class ControlSheet extends ConsumerStatefulWidget {
  const ControlSheet({
    super.key,
    required this.scope,
    required this.device,
    this.initialTab = DeviceControlTab.immediate,
  });

  final SingleScope scope;
  final ScheduleDevice device;
  final DeviceControlTab initialTab;

  @override
  ConsumerState<ControlSheet> createState() => _ControlSheetState();
}

class _ControlSheetState extends ConsumerState<ControlSheet> {
  late DeviceControlTab _tab = widget.initialTab;

  @override
  Widget build(BuildContext context) {
    final id = widget.scope.deviceId;
    // 온열 매트를 못 쓰는 기기 — 이미 켜진 것을 끄는 길만 둔다.
    final offOnly = widget.device == ScheduleDevice.cool &&
        !ref.watch(heaterAvailableForProvider(id));
    return ControlSheetFrame(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ControlSheetHeader(title: widget.scope.title),
          if (!offOnly) ...[
            DeviceSheetSegment(
                tab: _tab, onChanged: (t) => setState(() => _tab = t)),
            const SizedBox(height: kControlGap),
          ],
          if (offOnly || _tab == DeviceControlTab.immediate)
            ControlGeneralTab(deviceId: id, device: widget.device)
          else
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 24),
              child: Text('placeholder_preparing'.tr(),
                  textAlign: TextAlign.center,
                  style: managementStyle(context,
                      size: 14, color: context.glass.textTertiary)),
            ),
        ],
      ),
    );
  }
}
