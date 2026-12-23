import 'dart:math' as math;

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../../core/config/feature_flags.dart';
import '../../../domain/schedule_device.dart';
import '../../home_control_providers.dart';
import '../device_control_sheet.dart' show openDeviceControlSheet;
import '../device_sheet_parts.dart';
import 'bulk_general_tab.dart';
import 'control_general_tab.dart';
import 'control_parts.dart';
import 'control_schedule_tab.dart';
import 'device_picker_page.dart';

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
/// 있으면 지금 시트다 — 일괄 시트는 지금 화면에 없으므로 열지 않는다.
Future<void> openControlSheet(
  BuildContext context,
  WidgetRef ref, {
  required ControlScope scope,
  required ScheduleDevice device,
  DeviceControlTab initialTab = DeviceControlTab.immediate,
}) async {
  final released = ref.read(integratedControlProvider);
  switch (scope) {
    case SingleScope():
      return released
          ? showDeviceSheet<void>(
              context,
              (_) => ControlSheet(
                  scope: scope, device: device, initialTab: initialTab))
          : openDeviceControlSheet(context, ref, scope.deviceId, device,
              initialTab: initialTab);
    case BulkScope():
      if (!released) return;
      // 끌어서 닫는 것은 위에 바가 있는 화면만이다(스펙 1-b). 바가 있는 선택
      // 화면은 시트가 직접 받는다 — 여기 끌기는 이전 화면이 아니라 시트를 닫는다.
      return showModalBottomSheet<void>(
        context: context,
        useRootNavigator: true,
        isScrollControlled: true,
        enableDrag: false,
        backgroundColor: Colors.transparent,
        barrierColor: Colors.transparent,
        builder: (_) =>
            BulkControlSheet(device: device, initialTab: initialTab),
      );
  }
}

/// 새 개별 제어 시트(Figma `2481:16027` "개별 시트 모든 케이스").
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
  final _schedules = GlobalKey<ControlScheduleTabState>();
  late DeviceControlTab _tab = widget.initialTab;

  /// 예약 탭을 한 번이라도 열었다. 그 뒤로는 일반 탭에서도 상태를 지킨다 —
  /// 고치던 값과 저장 중인 편집기가 사라지지 않게.
  late bool _visited = _tab == DeviceControlTab.scheduled;

  void _onTab(DeviceControlTab t) {
    // 예약 탭을 다시 누르면 편집기에서 목록으로 간다.
    if (t == _tab) {
      _schedules.currentState?.closeEditor();
      return;
    }
    setState(() {
      _tab = t;
      if (t == DeviceControlTab.scheduled) _visited = true;
    });
  }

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
            DeviceSheetSegment(tab: _tab, onChanged: _onTab),
            const SizedBox(height: kControlGap),
          ],
          if (offOnly || _tab == DeviceControlTab.immediate)
            ControlGeneralTab(deviceId: id, device: widget.device),
          if (_visited && !offOnly)
            Offstage(
              offstage: _tab != DeviceControlTab.scheduled,
              child: ControlScheduleTab(
                  key: _schedules,
                  deviceId: id,
                  device: widget.device,
                  active: _tab == DeviceControlTab.scheduled),
            ),
        ],
      ),
    );
  }
}

/// 일괄 제어 시트(Figma `2377:10450` "일괄 시트 모든 케이스").
///
/// {실행 기기 선택}은 같은 시트 안에서 바뀐다. 거기서는 뒤로가기·바깥 누르기·
/// 끌어내리기가 모두 이전 화면으로 간다.
class BulkControlSheet extends StatefulWidget {
  const BulkControlSheet({
    super.key,
    required this.device,
    this.initialTab = DeviceControlTab.immediate,
  });

  final ScheduleDevice device;
  final DeviceControlTab initialTab;

  @override
  State<BulkControlSheet> createState() => _BulkControlSheetState();
}

class _BulkControlSheetState extends State<BulkControlSheet> {
  /// 시트 틀의 모양이 바뀌어도(선택 화면의 고정 머리) 탭의 상태를 지킨다.
  final _general = GlobalKey<BulkGeneralTabState>();
  final _schedules = GlobalKey<ControlScheduleTabState>();
  late DeviceControlTab _tab = widget.initialTab;

  /// 예약 탭을 한 번이라도 열었다([_ControlSheetState._visited]와 같다).
  late bool _visited = _tab == DeviceControlTab.scheduled;
  bool _picking = false;

  /// 선택 화면을 끌어내린 거리.
  double _drag = 0;

  void _onTab(DeviceControlTab t) {
    if (t == _tab) {
      _schedules.currentState?.closeEditor();
      return;
    }
    setState(() {
      _tab = t;
      if (t == DeviceControlTab.scheduled) _visited = true;
    });
  }

  /// 편집기에서는 목록으로, 그 밖에는 시트를 닫는다.
  void _onBack() {
    if (_tab == DeviceControlTab.scheduled &&
        (_schedules.currentState?.closeEditor() ?? false)) {
      return;
    }
    Navigator.of(context).pop();
  }

  void _onDragEnd(double velocity) {
    final close = _drag > 80 || velocity > 700;
    setState(() => _drag = 0);
    if (close) _general.currentState?.closePicker();
  }

  @override
  Widget build(BuildContext context) {
    final immediate = _tab == DeviceControlTab.immediate;
    final general = widget.device == ScheduleDevice.mist
        ? const BulkMistTab()
        : BulkGeneralTab(
            key: _general,
            device: widget.device,
            active: immediate,
            onPicking: (v) => setState(() => _picking = v),
          );
    if (_picking) {
      return Transform.translate(
        offset: Offset(0, _drag),
        child: ControlSheetFrame(
          top: DevicePickerTop(
            title: 'bulk_pick_title'.tr(),
            onBack: () => _general.currentState?.closePicker(),
            onDrag: (dy) => setState(() => _drag = math.max(0, _drag + dy)),
            onDragEnd: _onDragEnd,
          ),
          child: general,
        ),
      );
    }
    return ControlSheetFrame(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ControlSheetHeader(
              title: 'bulk_title'.tr(args: [bulkDeviceName(widget.device)]),
              onBack: _onBack),
          DeviceSheetSegment(tab: _tab, onChanged: _onTab),
          const SizedBox(height: kControlGap),
          // 예약 탭을 보고 와도 고른 기기와 시간이 남는다.
          Offstage(offstage: !immediate, child: general),
          if (_visited)
            Offstage(
              offstage: immediate,
              child: ControlScheduleTab(
                  key: _schedules, device: widget.device, active: !immediate),
            ),
        ],
      ),
    );
  }
}
