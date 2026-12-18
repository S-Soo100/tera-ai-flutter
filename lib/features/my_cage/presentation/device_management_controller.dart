import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter/foundation.dart' show VoidCallback;
import 'package:uuid/uuid.dart';
import '../../../core/network/terra_rest_client.dart';
import '../../../core/supabase/supabase_provider.dart';
import '../../auth/presentation/auth_providers.dart';
import '../data/lcd_name_sync.dart';
import '../data/redesign_group_repository.dart';
import '../domain/redesign_management.dart';
import '../../my_pets/presentation/my_pets_providers.dart';
import '../../my_pets/presentation/pet_assignment_providers.dart';
import 'my_cage_providers.dart';
import 'supabase_module_providers.dart';

final redesignGroupRepositoryProvider =
    Provider.autoDispose<RedesignGroupRepository?>((ref) {
  final user = ref.watch(currentUserProvider.select((u) => u?.id));
  if (user == null) return null;
  return RedesignGroupRepository.supabase(
      ref.watch(supabaseClientProvider), user,
      rest: ref.watch(terraRestClientProvider));
});
final managementInventoryProvider =
    FutureProvider.autoDispose<ManagementInventory>((ref) {
  final repo = ref.watch(redesignGroupRepositoryProvider);
  if (repo == null) throw const ManagementFailure('management_auth_changed');
  return repo.load();
});

/// Refresh every dependent tab only after a committed mutation. Failed writes
/// keep the editor draft and the last confirmed inventory intact.
final managementMutationCompletedProvider = Provider<VoidCallback>((ref) => () {
      ref.invalidate(managementInventoryProvider);
      ref.invalidate(enclosuresProvider);
      ref.invalidate(deviceListProvider);
      ref.invalidate(camerasProvider);
      // 조회 상태도 함께 되돌려 재조회 동안 "개체 없음"이 번쩍이지 않게(UX-02).
      ref.invalidate(petListLoadProvider);
      ref.invalidate(petListProvider);
      ref.invalidate(petCameraAssignmentsProvider);
    });

/// Widget-scoped ProviderScope overrides inject initial draft/item. Neither
/// inventory refreshes nor failed writes discard unsaved input.
final groupEditorControllerProvider =
    StateNotifierProvider.autoDispose<GroupEditorController, GroupEditDraft>(
        (ref) => throw StateError(
            'GroupEditorController must be scoped by GroupEditorScreen'));
final deviceEditorControllerProvider =
    StateNotifierProvider.autoDispose<DeviceEditorController, DeviceEditDraft>(
        (ref) => throw StateError(
            'DeviceEditorController must be scoped by DeviceDetailScreen'));

class GroupEditorController extends StateNotifier<GroupEditDraft> {
  GroupEditorController(this._repo, GroupEditDraft draft,
      {required LcdNameSync lcdSync})
      : _lcdSync = lcdSync,
        super(draft);
  final RedesignGroupRepository _repo;
  final LcdNameSync _lcdSync;
  String? _requestId;
  String? _deleteRequestId;
  void name(String value) {
    if (!state.saving) {
      state = state.copy(name: value, useDefaultName: false);
      _requestId = null;
    }
  }

  void select(ManagementItem item, ManagementInventory inventory) {
    if (!state.saving) {
      state = state.select(item, inventory);
      _requestId = null;
    }
  }

  void step(GroupEditorStep value) {
    if (!state.saving) state = state.copy(step: value);
  }

  bool validateName(ManagementInventory inventory) {
    final original = inventory.group(state.groupId)?.name;
    final error = original == state.name
        ? null
        : validateManagementName(
            state.name,
            state.useDefaultName
                ? const <String>[]
                : inventory.groups
                    .where((g) => g.id != state.groupId)
                    .map((g) => g.name));
    state = state.copy(nameErrorKey: error);
    return error == null;
  }

  Future<bool> deleteGroup() async {
    final id = state.groupId;
    if (id == null || state.saving || state.finished) return false;
    state = state.copy(saving: true);
    try {
      await _repo.deleteGroup(id,
          requestId: _deleteRequestId ??= const Uuid().v4());
      if (!mounted) return false;
      state = state.copy(saving: false, finished: true);
      return true;
    } catch (error) {
      if (!mounted) return false;
      state = state.copy(
          saving: false,
          errorKey: error is ManagementFailure
              ? error.key
              : 'management_save_failed');
      return false;
    }
  }

  Future<bool> save(ManagementInventory inventory) async {
    if (state.saving || !validateName(inventory)) return false;
    if (state.members.isEmpty) {
      state = state.copy(errorKey: 'management_member_required');
      return false;
    }
    if (ManagementKind.values
        .any((kind) => state.members.where((m) => m.kind == kind).length > 1)) {
      state = state.copy(errorKey: 'management_one_per_kind');
      return false;
    }
    state = state.copy(saving: true);
    final draft = state;
    try {
      final id = await _repo.saveGroup(draft,
          requestId: _requestId ??= const Uuid().v4());
      // 화면을 떠났어도(mounted false) 이름은 저장됐으니 LCD는 맞춘다.
      _queueLcd(draft, inventory, id);
      if (!mounted) return false;
      state = state.copy(saving: false, savedGroupId: id, finished: true);
      return true;
    } catch (error) {
      if (!mounted) return false;
      final key =
          error is ManagementFailure ? error.key : 'management_save_failed';
      state = state.copy(
          saving: false,
          errorKey: key,
          nameErrorKey: key == 'management_name_duplicate' ? key : null);
      return false;
    }
  }

  /// 저장이 LCD에 보이는 이름을 바꿨고 그룹에 사육장 행이 있으면 LCD 맞추기를
  /// 요청한다. 결과를 기다리지 않는다(저장 결과·안내는 그대로, D5·D7).
  void _queueLcd(
      GroupEditDraft draft, ManagementInventory inventory, String groupId) {
    final deviceRowId = lcdDeviceOf(draft.members);
    if (deviceRowId == null || !lcdNameChanges(draft, inventory)) return;
    unawaited(_lcdSync.request(deviceRowId, GroupOwner(groupId)));
  }
}

class DeviceEditorController extends StateNotifier<DeviceEditDraft> {
  DeviceEditorController(this._repo, this.item,
      {required LcdNameSync lcdSync})
      : _lcdSync = lcdSync,
        super(DeviceEditDraft(name: item.name));
  final RedesignGroupRepository _repo;
  final LcdNameSync _lcdSync;
  final ManagementItem item;
  final _requestIds = <String, String>{};
  void renameDraft(String value) {
    if (!state.saving) state = DeviceEditDraft(name: value);
  }

  Future<bool> save(ManagementInventory inventory) async {
    if (state.saving) return false;
    if (state.name == item.name) return true;
    final error = validateManagementName(
        state.name, inventory.deviceNames(excluding: item.key));
    if (error != null) {
      state = DeviceEditDraft(name: state.name, nameErrorKey: error);
      return false;
    }
    return _run(() async {
      await _repo.rename(item.key, state.name);
      _queueLcd();
    });
  }

  /// 그룹 밖 항목만 홈 이름 = LCD 문구다. 그룹 안이면 그룹 이름이 LCD라
  /// 요청하지 않는다. 허브 카메라 행은 짝 사육장 행의 LCD를 맞춘다.
  void _queueLcd() {
    if (item.groupId != null) return;
    final deviceRowId = lcdDeviceForItem(item);
    if (deviceRowId == null) return;
    unawaited(_lcdSync.request(deviceRowId, ItemOwner(item.key)));
  }

  Future<bool> removeFromGroup(String groupId) => _run(() => _repo.removeMember(
      item.key, groupId,
      requestId: _requestIds.putIfAbsent('remove', () => const Uuid().v4())));
  Future<bool> unlink() => _run(() => _repo.unlink(item.key,
      requestId: _requestIds.putIfAbsent('unlink', () => const Uuid().v4())));
  Future<bool> _run(Future<void> Function() operation) async {
    if (state.saving) return false;
    state = DeviceEditDraft(name: state.name, saving: true);
    try {
      await operation();
      if (!mounted) return false;
      state = DeviceEditDraft(name: state.name, finished: true);
      return true;
    } catch (error) {
      if (!mounted) return false;
      final key =
          error is ManagementFailure ? error.key : 'management_save_failed';
      state = DeviceEditDraft(
          name: state.name,
          errorKey: key,
          nameErrorKey: key == 'management_name_duplicate' ? key : null);
      return false;
    }
  }
}
