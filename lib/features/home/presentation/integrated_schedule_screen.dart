import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/glass_palette.dart';
import '../../../shared/widgets/figma_icon.dart';
import '../../../shared/widgets/skeleton_loading.dart';
import '../../my_cage/domain/actuator_state.dart';
import '../../my_cage/presentation/management_colors.dart';
import '../../my_cage/presentation/supabase_module_providers.dart';
import '../../my_cage/presentation/widgets/management_widgets.dart';
import '../domain/schedule_batch.dart';
import '../domain/schedule_device.dart';
import 'all_schedules_provider.dart';
import 'home_control_providers.dart';
import 'home_set_providers.dart';
import 'schedule_flow.dart';
import 'widgets/control/schedule_edit_form.dart';
import 'widgets/control/schedule_list_parts.dart';
import 'widgets/schedule_device_badge.dart';
import 'widgets/schedule_editor_sheet.dart' show ScheduleEditorLayout;

/// 기기 예약 설정(통합제어, Figma `2481:8733`) — 칩 [일괄 예약]은 2대 이상에
/// 똑같이 걸린 예약, 사육장 칩은 그 사육장의 예약 모두다. 네 기능이 시작
/// 시각순으로 섞인다.
///
/// 칩은 이 화면만의 선택이라 홈이 보는 사육장을 바꾸지 않는다. 반대로 떠 있는 동안
/// 홈의 선택이 바뀌면(예약 알림을 누름) 그 사육장을 보인다.
class IntegratedScheduleScreen extends ConsumerStatefulWidget {
  const IntegratedScheduleScreen({super.key, this.bulk = false, this.deviceId});

  /// [일괄 예약]으로 연다. 사육 모듈이 한 대면 그 사육장으로 연다.
  final bool bulk;

  /// 이 사육장으로 연다. 없거나 내 기기가 아니면 현재 사육장이다.
  final String? deviceId;

  static const addKey = Key('integrated_schedule_add');
  static const deleteModeKey = Key('integrated_schedule_delete_mode');
  static const deleteSelectedKey = Key('integrated_schedule_delete_selected');
  static const emptyKey = Key('integrated_schedule_empty');

  /// [deviceId]가 null이면 [일괄 예약] 칩.
  static Key chipKey(String? deviceId) =>
      Key('schedule_chip_${deviceId ?? 'bulk'}');

  @override
  ConsumerState<IntegratedScheduleScreen> createState() =>
      _IntegratedScheduleScreenState();
}

class _IntegratedScheduleScreenState
    extends ConsumerState<IntegratedScheduleScreen> {
  late bool _bulk = widget.bulk;
  late String? _cage = widget.deviceId;

  /// 삭제 모드를 켠 칩. 다른 칩을 보고 있으면 삭제 모드가 아니다.
  Key? _deletingIn;

  /// 고른 예약의 행 id. 줄이 아니라 행으로 들고 있어, 그 사이 목록이 새로 와
  /// 줄이 합쳐지거나 갈라져도 고르지 않은 예약을 지우지 않는다.
  final _selected = <String>{};

  /// 고른 예약을 지우는 중.
  bool _deleting = false;

  static Iterable<String> _ids(ScheduleGroupRow row) =>
      row.byDevice.values.map((r) => scheduleHead(r).id);

  bool _isSelected(ScheduleGroupRow row) => _ids(row).every(_selected.contains);

  void _select(ScheduleGroupRow row) => setState(() => _isSelected(row)
      ? _selected.removeAll(_ids(row))
      : _selected.addAll(_ids(row)));

  void _endDeleteMode() => setState(() {
        _deletingIn = null;
        _selected.clear();
      });

  /// [cage]가 null이면 [일괄 예약].
  void _show(String? cage) {
    _endDeleteMode();
    setState(() {
      _bulk = cage == null;
      _cage = cage;
    });
  }

  /// 지금 볼 사육장. 아직 모르면 null.
  String? _resolveCage(Map<String, String> names) {
    if (names.length == 1) return names.keys.single;
    if (names.containsKey(_cage)) return _cage;
    final current = ref.watch(currentDeviceIdProvider).valueOrNull;
    // 붙들어 둔다 — 홈의 기기 순서가 바뀌어도 보던 사육장이 바뀌지 않게.
    return names.containsKey(current) ? _cage = current : null;
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(selectedHomeDeviceIdProvider, (_, id) {
      if (id != null) _show(id);
    });
    final glass = context.glass;
    final bottom = MediaQuery.paddingOf(context).bottom;
    final async = ref.watch(allSchedulesProvider);
    final names = watchCageNames(ref);
    final bulk = _bulk && names.length != 1;
    final cage = bulk ? null : _resolveCage(names);
    final chip = IntegratedScheduleScreen.chipKey(cage);
    final deleteMode = _deletingIn == chip;

    final all = async.valueOrNull;
    // 사육 모듈이 없으면 읽을 것도 없다.
    final known = all != null &&
        (names.isEmpty ||
            ((bulk || cage != null) && schedulesKnown(all, cage)));
    final rows = known ? _rows(all, cage, bulk: bulk) : <ScheduleGroupRow>[];
    final chosen = [if (deleteMode) ...rows.where(_isSelected)];

    return PopScope(
      canPop: !deleteMode,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _endDeleteMode();
      },
      child: Scaffold(
        backgroundColor: glass.surfaceTint,
        body: Stack(children: [
          SafeArea(
            bottom: false,
            child: Column(children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: ManagementTopBar(
                  title: 'routine_screen_title'.tr(),
                  onBack: deleteMode
                      ? _endDeleteMode
                      : () => Navigator.of(context).maybePop(),
                  trailing: IconButton(
                    key: IntegratedScheduleScreen.deleteModeKey,
                    padding: EdgeInsets.zero,
                    constraints:
                        const BoxConstraints.tightFor(width: 44, height: 44),
                    tooltip: 'routine_delete_title'.tr(),
                    onPressed: rows.isEmpty
                        ? null
                        : deleteMode
                            ? _endDeleteMode
                            : () => setState(() {
                                  _selected.clear();
                                  _deletingIn = chip;
                                }),
                    icon: FigmaIcon.tinted(FigmaIcons.trash,
                        size: 44,
                        color: rows.isEmpty
                            ? glass.deviceOff
                            : glass.textSecondary),
                  ),
                ),
              ),
              if (names.length > 1)
                _Chips(
                    names: names,
                    selected: cage,
                    bulkSelected: bulk,
                    onSelect: _show),
              Expanded(
                child: SingleChildScrollView(
                  key: ValueKey(chip),
                  // 떠 있는 버튼(56, 세이프 66 위)에 마지막 줄이 가리지 않게.
                  padding:
                      EdgeInsets.fromLTRB(12, 16, 12, bottom + 66 + 56 + 16),
                  child: _list(async, rows, names, cage,
                      bulk: bulk, known: known, deleteMode: deleteMode),
                ),
              ),
            ]),
          ),
          if (deleteMode ? chosen.isNotEmpty : known)
            Positioned(
              left: 12,
              right: 12,
              bottom: bottom + 66,
              child: deleteMode
                  ? ManagementButton(
                      key: IntegratedScheduleScreen.deleteSelectedKey,
                      red: true,
                      label:
                          'routine_delete_count'.tr(args: ['${chosen.length}']),
                      onPressed:
                          _deleting ? null : () => _deleteRows(chosen, names))
                  : _addButton(cage, bulk: bulk),
            ),
        ]),
      ),
    );
  }

  /// 릴레이 히터 예약은 새 화면에 없다(R25). 동작을 모르는 옛 예약은 사육장 칩에서만
  /// 보인다 — 무엇과도 같다고 할 수 없어 일괄 줄이 되지 않는다.
  List<ScheduleGroupRow> _rows(AllSchedules all, String? cage,
          {required bool bulk}) =>
      [
        for (final row in groupSchedules({
          for (final MapEntry(key: id, value: list) in all.byDevice.entries)
            if (bulk || id == cage)
              id: [
                for (final s in list)
                  if (ScheduleDevice.of(s.action) != ScheduleDevice.heater) s
              ]
        }))
          if (!bulk || row.isBatch) row
      ];

  Widget _list(AsyncValue<AllSchedules> async, List<ScheduleGroupRow> rows,
      Map<String, String> names, String? cage,
      {required bool bulk, required bool known, required bool deleteMode}) {
    final all = async.valueOrNull;
    if (!known) {
      final undecided = names.isNotEmpty && !bulk && cage == null;
      if (async.isLoading || undecided) {
        return const SkeletonListLoading(itemCount: 3);
      }
      return ScheduleRetryRow(
          scheduleLoadFailedText(
              cage != null ? {cage} : all?.failed ?? names.keys.toSet(), names),
          onRetry: () => retrySchedules(ref));
    }
    final failed = bulk ? all!.failed : const <String>{};
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (i, row) in rows.indexed) ...[
          if (i > 0) const SizedBox(height: 8),
          ScheduleRowCard(
            key: ValueKey(scheduleHead(row.representative).id),
            row: row,
            bulk: bulk,
            names: names,
            selected: deleteMode ? _isSelected(row) : null,
            onSelect: _deleting ? null : () => _select(row),
            onToggle: (v) =>
                toggleScheduleFlow(context, row: row, enabled: v, names: names),
            onEdit: () => _openEditor(context, cage, row: row),
          ),
        ],
        if (failed.isNotEmpty)
          ScheduleRetryRow(scheduleLoadFailedText(failed, names),
              onRetry: async.isLoading ? null : () => retrySchedules(ref))
        else if (rows.isEmpty)
          _EmptyBox(bulk: cage == null),
      ],
    );
  }

  // ── 추가·수정 ──

  Widget _addButton(String? cage, {required bool bulk}) {
    final devices = [
      for (final d in ScheduleDevice.pickable)
        if (bulk
            ? watchUsableIds(ref, d).isNotEmpty
            : cage != null && _mayHave(cage, d))
          d
    ];
    return ManagementButton(
      key: IntegratedScheduleScreen.addKey,
      label: 'routine_add'.tr(),
      onPressed: devices.isEmpty
          ? null
          : () => Navigator.of(context).push<Object>(MaterialPageRoute(
              builder: (_) => ScheduleDevicePickerScreen(
                  devices: devices,
                  onPick: (context, device) =>
                      _openEditor(context, cage, device: device)))),
    );
  }

  /// 없는 것이 확실한 기능만 뺀다. 상태를 모르는 기기는 막지 않는다.
  bool _mayHave(String cage, ScheduleDevice device) {
    if (device == ScheduleDevice.cool &&
        !ref.watch(heaterAvailableForProvider(cage))) {
      return false;
    }
    final state = ref.watch(telemetryStreamProvider(cage).select((t) {
      final v = t.valueOrNull;
      return switch (device) {
        ScheduleDevice.fan => v?.fan,
        ScheduleDevice.mist => v?.relay,
        ScheduleDevice.cool => v?.fan2,
        ScheduleDevice.led => v?.led,
        ScheduleDevice.heater => null,
      };
    }));
    return state != ActuatorState.unavailable;
  }

  /// 저장하거나 지웠으면 true. 뒤로가면 null이라 기능 선택으로 돌아간다.
  static Future<bool?> _openEditor(BuildContext context, String? cage,
          {ScheduleDevice? device, ScheduleGroupRow? row}) =>
      Navigator.of(context).push<bool>(MaterialPageRoute(
          builder: (_) =>
              ScheduleEditScreen(deviceId: cage, device: device, row: row)));

  // ── 삭제 ──

  Future<void> _deleteRows(
      List<ScheduleGroupRow> rows, Map<String, String> names) async {
    final chip = _deletingIn;
    setState(() => _deleting = true);
    final done = await removeScheduleFlow(context, rows: rows, names: names);
    if (!mounted) return;
    setState(() => _deleting = false);
    if (done && _deletingIn == chip) _endDeleteMode();
  }
}

/// [일괄 예약]과 사육장 칩 — 44, r16, 좌우 16, 사이 8. 고른 칩을 보이는 곳으로
/// 데려온다.
class _Chips extends StatefulWidget {
  const _Chips({
    required this.names,
    required this.selected,
    required this.bulkSelected,
    required this.onSelect,
  });

  final Map<String, String> names;
  final String? selected;
  final bool bulkSelected;

  /// null이면 [일괄 예약].
  final ValueChanged<String?> onSelect;

  @override
  State<_Chips> createState() => _ChipsState();
}

class _ChipsState extends State<_Chips> {
  final _selectedKey = GlobalKey();

  @override
  void initState() {
    super.initState();
    _reveal(Duration.zero);
  }

  @override
  void didUpdateWidget(_Chips old) {
    super.didUpdateWidget(old);
    if (old.selected != widget.selected ||
        old.bulkSelected != widget.bulkSelected) {
      // 처음으로 사육장이 정해진 것이면 움직이는 모습을 보이지 않는다.
      final first = old.selected == null && !old.bulkSelected;
      _reveal(first ? Duration.zero : const Duration(milliseconds: 250));
    }
  }

  void _reveal(Duration duration) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final chip = _selectedKey.currentContext;
      if (!mounted || chip == null) return;
      Scrollable.ensureVisible(chip,
          alignment: 0.5, duration: duration, curve: Curves.easeOut);
    });
  }

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.fromLTRB(12, 16, 12, 0),
        child: Row(children: [
          _chip(null, 'schedule_chip_bulk'.tr(), widget.bulkSelected),
          for (final MapEntry(key: id, value: name)
              in widget.names.entries) ...[
            const SizedBox(width: 8),
            _chip(id, name, !widget.bulkSelected && id == widget.selected),
          ],
        ]),
      );

  Widget _chip(String? id, String label, bool selected) {
    final glass = context.glass;
    final chip = Semantics(
      button: true,
      selected: selected,
      child: Material(
        key: IntegratedScheduleScreen.chipKey(id),
        color: selected ? glass.textPrimary : glass.surfaceHeader,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: selected ? null : () => widget.onSelect(id),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 44),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Center(
                widthFactor: 1,
                heightFactor: 1,
                child: Text(label,
                    maxLines: 1,
                    style: managementStyle(context,
                        weight: selected ? FontWeight.w700 : FontWeight.w600,
                        color: selected
                            ? ManagementColors.buttonForeground(context)
                            : glass.textSecondary)),
              ),
            ),
          ),
        ),
      ),
    );
    return selected ? KeyedSubtree(key: _selectedKey, child: chip) : chip;
  }
}

/// 빈 목록 — 지금 예약 화면과 같은 흰 상자(Figma 1106:7142). 글자를 키우면
/// 상자가 늘어난다.
class _EmptyBox extends StatelessWidget {
  const _EmptyBox({required this.bulk});

  /// 여러 사육장에 걸린 예약만 보는 중 — 사육장마다 따로 둔 예약은 있을 수 있다.
  final bool bulk;

  @override
  Widget build(BuildContext context) => Container(
        key: IntegratedScheduleScreen.emptyKey,
        constraints: const BoxConstraints(minHeight: 64),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        alignment: Alignment.centerLeft,
        decoration: BoxDecoration(
            color: context.glass.surfaceHeader,
            borderRadius: BorderRadius.circular(12)),
        child: Text((bulk ? 'bulk_schedule_empty' : 'routine_schedule_empty').tr(),
            style: managementStyle(context, color: context.glass.textTertiary)
                .copyWith(height: 28 / 16)),
      );
}

/// 예약 편집 전체 화면(Figma `2379:11597` 전체 / `2379:12090` 일부). 저장하거나
/// 지우면 true로 닫힌다.
class ScheduleEditScreen extends StatelessWidget {
  const ScheduleEditScreen(
      {super.key, required this.deviceId, this.device, this.row});

  /// null이면 일괄.
  final String? deviceId;

  /// 새 예약의 기능. 수정이면 [row].
  final ScheduleDevice? device;
  final ScheduleGroupRow? row;

  static const saveKey = Key('integrated_schedule_save');
  static const deleteKey = Key('integrated_schedule_delete');

  String _title() {
    final row = this.row;
    final device = row == null ? this.device : scheduleRowDevice(row);
    return 'routine_device_title_fmt'.tr(args: [
      (device?.nameKey ?? scheduleHead(row!.representative).action.displayKey)
          .tr()
    ]);
  }

  /// 저장이 끝난 사이 다른 화면이 위에 떴거나 이미 닫히는 중일 수 있다 — 엉뚱한
  /// 화면을 닫지 않는다.
  static void _close(BuildContext context) {
    final route = ModalRoute.of(context);
    if (route == null || !route.isActive) return;
    if (route.isCurrent) {
      Navigator.pop(context, true);
    } else {
      Navigator.of(context).removeRoute(route);
    }
  }

  @override
  Widget build(BuildContext context) {
    final glass = context.glass;
    final bottom = MediaQuery.paddingOf(context).bottom;
    final isEdit = row != null;
    return Scaffold(
      backgroundColor: glass.surfaceTint,
      body: SafeArea(
        bottom: false,
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: ManagementTopBar(
                title: _title(), onBack: () => Navigator.pop(context)),
          ),
          Expanded(
            child: ScheduleEditForm(
              device: device,
              row: row,
              deviceId: deviceId,
              layout: ScheduleEditorLayout.screen,
              onDone: () => _close(context),
              builder: (context, body, onSave, onDelete) => SizedBox.expand(
                child: Stack(children: [
                  SingleChildScrollView(
                    padding: EdgeInsets.fromLTRB(
                        12, 12, 12, bottom + (isEdit ? 122 : 66) + 56 + 24),
                    child: body,
                  ),
                  Positioned(
                    left: 12,
                    right: 12,
                    bottom: bottom + (isEdit ? 10 : 66),
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      ManagementButton(
                          key: saveKey,
                          label: 'routine_editor_save'.tr(),
                          onPressed: onSave),
                      if (isEdit)
                        SizedBox(
                          height: 56,
                          width: double.infinity,
                          child: TextButton(
                            key: deleteKey,
                            onPressed: onDelete,
                            style: TextButton.styleFrom(
                                foregroundColor: glass.navSelected,
                                textStyle: managementStyle(context,
                                        size: 18, weight: FontWeight.w600)
                                    .copyWith(height: 28 / 18)),
                            child: Text('routine_delete_title'.tr()),
                          ),
                        ),
                    ]),
                  ),
                ]),
              ),
            ),
          ),
        ]),
      ),
    );
  }
}
