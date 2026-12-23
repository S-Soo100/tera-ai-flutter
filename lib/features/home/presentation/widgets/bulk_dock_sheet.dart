import 'dart:async';
import 'dart:math' as math;

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/theme/glass_palette.dart';
import '../../../../shared/widgets/figma_icon.dart';
import '../../../../shared/widgets/viva_shadow.dart';
import '../../../my_cage/presentation/widgets/clip_toast.dart';
import '../../../my_cage/presentation/widgets/management_widgets.dart';
import '../../domain/schedule_device.dart';
import '../home_card_providers.dart';
import 'control/bulk_general_tab.dart';
import 'control/control_sheet.dart';

/// 카드 홈 아래에 늘 떠 있는 일괄 제어 시트(Figma 2303:19441 펼침 / 2303:19829
/// 접힘). 밀거나 제목·손잡이를 눌러 접고 편다. 칩 필터와 상관없이 전체 사육장이다.
class BulkDockSheet extends ConsumerStatefulWidget {
  const BulkDockSheet({super.key, required this.onSchedules});

  final VoidCallback onSchedules;

  static const sheetKey = Key('bulk_dock_sheet');
  static const toggleKey = Key('bulk_dock_toggle');
  static const scheduleKey = Key('bulk_dock_schedule');
  static Key tileKey(ScheduleDevice d) => ValueKey('bulk_dock_${d.name}');

  @override
  ConsumerState<BulkDockSheet> createState() => _BulkDockSheetState();
}

class _BulkDockSheetState extends ConsumerState<BulkDockSheet>
    with SingleTickerProviderStateMixin {
  /// 이보다 빠르게 튕기면 간 거리와 상관없이 그쪽으로 간다.
  static const _flingVelocity = 300.0;

  final _tiles = GlobalKey();
  late final _open = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 250),
      value: ref.read(bulkDockExpandedProvider) ? 1 : 0);

  @override
  void dispose() {
    _open.dispose();
    super.dispose();
  }

  void _settle(bool expanded) {
    ref.read(bulkDockExpandedProvider.notifier).state = expanded;
    unawaited(_open.animateTo(expanded ? 1 : 0, curve: Curves.easeOut));
  }

  void _onDrag(DragUpdateDetails d) {
    final height = _tiles.currentContext?.size?.height ?? 0;
    if (height > 0) _open.value -= d.delta.dy / height;
  }

  void _onDragEnd(DragEndDetails d) {
    final v = d.velocity.pixelsPerSecond.dy;
    _settle(v.abs() > _flingVelocity ? v < 0 : _open.value > .5);
  }

  @override
  Widget build(BuildContext context) {
    final glass = context.glass;
    final expanded = ref.watch(bulkDockExpandedProvider);
    final bottom = math.max(24.0, MediaQuery.paddingOf(context).bottom);
    return GestureDetector(
      onVerticalDragUpdate: _onDrag,
      onVerticalDragEnd: _onDragEnd,
      child: DecoratedBox(
        key: BulkDockSheet.sheetKey,
        decoration: BoxDecoration(
          color: glass.surfaceTint,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
          boxShadow: [
            BoxShadow(
                color: glass.menuShadow.withValues(alpha: .4),
                offset: const Offset(0, -4),
                blurRadius: kVivaFloatingShadowBlur),
          ],
        ),
        child: Material(
          type: MaterialType.transparency,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            _header(context, expanded),
            AnimatedBuilder(
              animation: _open,
              child: Padding(
                key: _tiles,
                padding: const EdgeInsets.fromLTRB(24, 16, 24, 0),
                child: const _Tiles(),
              ),
              builder: (_, child) => ExcludeSemantics(
                excluding: _open.value == 0,
                child: ExcludeFocus(
                  excluding: _open.value == 0,
                  child: ClipRect(
                    child: Align(
                        alignment: Alignment.topCenter,
                        heightFactor: _open.value,
                        child: child),
                  ),
                ),
              ),
            ),
            SizedBox(height: bottom),
          ]),
        ),
      ),
    );
  }

  Widget _header(BuildContext context, bool expanded) {
    final glass = context.glass;
    return Stack(children: [
      Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
        Expanded(
          child: Semantics(
            button: true,
            expanded: expanded,
            child: GestureDetector(
              key: BulkDockSheet.toggleKey,
              behavior: HitTestBehavior.opaque,
              onTap: () => _settle(!expanded),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(28, 24, 8, 0),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text('home_dock_title'.tr(),
                      style: managementStyle(context,
                          size: 18, weight: FontWeight.w600)),
                ),
              ),
            ),
          ),
        ),
        Semantics(
          button: true,
          child: InkWell(
            key: BulkDockSheet.scheduleKey,
            onTap: widget.onSchedules,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 24, 28, 1),
              child: Row(children: [
                Text('home_dock_schedules'.tr(),
                    style:
                        managementStyle(context, color: glass.bodySecondary)),
                const SizedBox(width: 4),
                FigmaIcon.tinted(FigmaIcons.arrowNext,
                    size: 18, color: glass.textTertiary),
              ]),
            ),
          ),
        ),
      ]),
      Positioned(
        top: 6,
        left: 0,
        right: 0,
        child: IgnorePointer(
          child: Center(
            child: Container(
              width: 58,
              height: 4,
              decoration: BoxDecoration(
                  color: glass.deviceOff,
                  borderRadius: BorderRadius.circular(2)),
            ),
          ),
        ),
      ),
    ]);
  }
}

/// 타일 2x2(168.5×72, 사이 8). 글자를 키우면 높이가 늘어난다.
class _Tiles extends StatelessWidget {
  const _Tiles();

  static const _gap = 8.0;

  @override
  Widget build(BuildContext context) {
    final scaler = MediaQuery.textScalerOf(context);
    final height =
        math.max(72.0, (scaler.scale(16) + scaler.scale(14)) * 1.2 + 4 + 16);
    const devices = ScheduleDevice.pickable;
    return Column(children: [
      for (var i = 0; i < devices.length; i += 2) ...[
        if (i > 0) const SizedBox(height: _gap),
        SizedBox(
          height: height,
          child: Row(children: [
            Expanded(child: _Tile(devices[i])),
            const SizedBox(width: _gap),
            Expanded(child: _Tile(devices[i + 1])),
          ]),
        ),
      ],
    ]);
  }
}

class _Tile extends ConsumerWidget {
  _Tile(this.device) : super(key: BulkDockSheet.tileKey(device));

  final ScheduleDevice device;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final glass = context.glass;
    final (:on, :total, :checking) = ref.watch(bulkDockCountProvider(device));
    final status = total == 0
        ? 'device_state_disabled'.tr()
        : checking
            ? 'control_checking'.tr()
            : on == 0
                ? 'home_dock_all_off'.tr()
                : on == total
                    ? 'home_dock_all_on'.tr()
                    : 'home_dock_some_on'.tr(args: ['$on', '$total']);
    return Semantics(
      button: true,
      child: Material(
        color: glass.surfaceHeader,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: total == 0
              ? () => showFeatureUnavailableToast(context)
              : () => openControlSheet(context, ref,
                  scope: const ControlScope.bulk(), device: device),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(children: [
              FigmaIcon.metric(deviceGlyph(device, on: on > 0), size: 40),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _fit(Text(bulkDeviceName(device),
                        maxLines: 1,
                        style:
                            managementStyle(context, weight: FontWeight.w600))),
                    const SizedBox(height: 4),
                    _fit(Text(status,
                        maxLines: 1,
                        style: managementStyle(context,
                            size: 14,
                            color: on > 0
                                ? glass.textSecondary
                                : glass.textTertiary))),
                  ],
                ),
              ),
            ]),
          ),
        ),
      ),
    );
  }

  /// 좁은 칸에서 "…"로 잘리지 않게 넘칠 때만 줄인다.
  static Widget _fit(Widget text) => FittedBox(
      fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: text);
}

/// 기능의 40px 아이콘. 켜짐 색과 꺼짐 색이 그림에 들어 있다.
String deviceGlyph(ScheduleDevice device, {required bool on}) =>
    switch (device) {
      ScheduleDevice.fan => on ? FigmaIcons.fanOn : FigmaIcons.fanOff,
      ScheduleDevice.mist => on ? FigmaIcons.mistOn : FigmaIcons.mistOff,
      ScheduleDevice.cool ||
      ScheduleDevice.heater =>
        on ? FigmaIcons.heatOn : FigmaIcons.heatOff,
      ScheduleDevice.led => on ? FigmaIcons.ledOn : FigmaIcons.ledOff,
    };
