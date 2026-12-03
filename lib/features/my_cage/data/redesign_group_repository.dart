import 'dart:async';

import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../core/network/terra_rest_client.dart';
import 'camera_repository.dart' show isVisibleCameraRow;
import '../domain/redesign_management.dart';

typedef ManagementRowsLoader = Future<List<Map<String, Object?>>> Function(
    String table);
typedef ManagementRpc = Future<Object?> Function(
    String name, Map<String, Object?> params);

/// 기기 등록 해제(소프트 해제) 호출. 2026-09-16 가정 계약 — terra-server
/// `POST /devices/{uuid}/unlink` · `POST /cameras/{uuid}/unlink`, body
/// `{"request_id": uuid}`. 서버가 `unlinked_at`을 찍고 MQTT 계정을 회수하며
/// 원본 기록(영상·텔레메트리·소유권)은 보존한다(회신 2026-09-15 §2.5).
typedef ManagementUnlink = Future<void> Function(
    ManagementKind kind, String id, String requestId);

class ManagementFailure implements Exception {
  const ManagementFailure(this.key);
  final String key;
}

/// Existing tables are readable today. Writes require the separately reviewed
/// atomic redesign RPC contract; missing RPCs never fall back to direct writes.
class RedesignGroupRepository {
  RedesignGroupRepository(
      {required ManagementRowsLoader loadRows,
      required ManagementRpc rpc,
      ManagementUnlink? unlink,
      this.rpcTimeout = const Duration(seconds: 20)})
      : _loadRows = loadRows,
        _rpc = rpc,
        _unlink = unlink;
  factory RedesignGroupRepository.supabase(SupabaseClient client, String userId,
      {TerraRestClient? rest}) {
    void requireOwner() {
      if (client.auth.currentUser?.id != userId) {
        throw const ManagementFailure('management_auth_changed');
      }
    }

    return RedesignGroupRepository(
        loadRows: (table) async {
          requireOwner();
          final rows = await client
              .from(table)
              .select()
              .eq(table == 'pets' ? 'user_id' : 'owner_id', userId);
          requireOwner();
          return rows;
        },
        rpc: (name, params) async {
          requireOwner();
          final Object? result = await client.rpc(name, params: params);
          requireOwner();
          return result;
        },
        unlink: rest == null
            ? null
            : (kind, id, requestId) async {
                requireOwner();
                final segment = switch (kind) {
                  ManagementKind.device => 'devices',
                  ManagementKind.camera => 'cameras',
                  ManagementKind.pet =>
                    throw const ManagementFailure('management_save_failed'),
                };
                await rest.post('/$segment/$id/unlink', {
                  'request_id': requestId,
                });
                requireOwner();
              });
  }
  final ManagementRowsLoader _loadRows;
  final ManagementRpc _rpc;
  final ManagementUnlink? _unlink;

  /// 쓰기 RPC 응답 대기 상한. 서버가 40001을 내면 PostgREST가 그 트랜잭션을
  /// 끝없이 재시도해 응답이 영영 안 온다(2026-09-22 운영에서 확인). 그동안
  /// 버튼이 잠긴 채 멈추지 않도록 끊는다. 서버에선 반영됐을 수도 있으니 실패가
  /// 아니라 '확인 필요'로 알린다 — 같은 request_id로 다시 보내면 멱등이다.
  final Duration rpcTimeout;

  Future<ManagementInventory> load() async {
    final (groups, devices, cameras, pets) = await (
      _loadRows('enclosures'),
      _loadRows('devices'),
      _loadRows('cameras'),
      _loadRows('pets')
    ).wait;
    final sortedGroups = [...groups]..sort((a, b) =>
        (_text(a['created_at']) ?? '').compareTo(_text(b['created_at']) ?? ''));
    // 소프트 해제된 기기(`unlinked_at` 있음)는 뺀다 — 회신 §2.5 "목록 조회에서
    // 해제된 기기를 제외". 컬럼이 아직 없으면 null이라 전부 남는다.
    final visibleDevices =
        devices.where((row) => row['unlinked_at'] == null).toList();
    // 카메라는 다른 계정으로 넘어간 옛 행(`superseded_at`)도 뺀다(2026-11-10).
    final visibleCameras = cameras.where(isVisibleCameraRow).toList();
    // 허브 짝: cameras.device_id(uuid FK → devices.id). devices 행의
    // device_id(하드웨어 문자열)와 이름만 같으니 섞지 않는다. 표시 대상
    // 카메라·기기가 둘 다 있을 때만 맺고, 카메라 둘이 같은 기기를 가리키면
    // 어느 쪽도 맺지 않는다.
    final visibleDeviceIds = {
      for (final row in visibleDevices) _text(row['id'])
    }.whereType<String>().toSet();
    final camerasByDevice = <String, List<String>>{};
    for (final row in visibleCameras) {
      final deviceId = _text(row['device_id']);
      final cameraId = _text(row['id']);
      if (deviceId == null ||
          cameraId == null ||
          !visibleDeviceIds.contains(deviceId)) {
        continue;
      }
      (camerasByDevice[deviceId] ??= []).add(cameraId);
    }
    final cameraOfDevice = <String, String>{
      for (final entry in camerasByDevice.entries)
        if (entry.value.length == 1) entry.key: entry.value.single
    };
    final deviceOfCamera = <String, String>{
      for (final entry in cameraOfDevice.entries) entry.value: entry.key
    };
    ManagementItem item(Map<String, Object?> row, ManagementKind kind) =>
        ManagementItem(
            key: ManagementKey(kind: kind, id: _required(row['id'])),
            name: _text(row['name']) ?? '',
            groupId: _text(row['enclosure_id']),
            hardwareId: _text(
                row[kind == ManagementKind.device ? 'device_id' : 'camera_id']),
            isOnline:
                row['is_online'] is bool ? row['is_online'] as bool : null,
            subtitle: kind == ManagementKind.pet ? _text(row['morph']) : null,
            // 펌웨어가 보고하면 서버가 채울 컬럼(2026-09-28 요청) — 없으면 null.
            wifiName:
                kind == ManagementKind.pet ? null : _text(row['wifi_ssid']),
            pairedId: switch (kind) {
              ManagementKind.device => cameraOfDevice[_text(row['id'])],
              ManagementKind.camera => deviceOfCamera[_text(row['id'])],
              ManagementKind.pet => null,
            });
    return ManagementInventory(groups: [
      for (final row in sortedGroups)
        ManagementGroup(
            id: _required(row['id']),
            name: _required(row['name']),
            number:
                row['group_number'] is int ? row['group_number'] as int : null)
    ], items: [
      for (final row in visibleDevices) item(row, ManagementKind.device),
      for (final row in visibleCameras) item(row, ManagementKind.camera),
      for (final row in pets)
        if (row['deleted_at'] == null) item(row, ManagementKind.pet)
    ]);
  }

  Future<String> saveGroup(GroupEditDraft draft,
      {required String requestId}) async {
    final Object? result = await _call('redesign_save_group_v1', {
      'p_group_id': draft.groupId,
      'p_name': draft.useDefaultName ? null : draft.name.trim(),
      for (final kind in ManagementKind.values)
        'p_${kind.name}_id':
            draft.members.where((key) => key.kind == kind).firstOrNull?.id,
      'p_expected_members': [
        for (final entry in draft.expectedGroups.entries)
          {
            'kind': entry.key.kind.name,
            'id': entry.key.id,
            'group_id': entry.value
          }
      ],
      'p_request_id': requestId,
    });
    if (result is! Map<String, Object?> || result['group_id'] is! String) {
      {
        throw const ManagementFailure('management_save_failed');
      }
    }
    return result['group_id']! as String;
  }

  Future<void> deleteGroup(String groupId, {required String requestId}) async {
    final result = await _call('redesign_delete_group_v1', {
      'p_group_id': groupId,
      'p_request_id': requestId,
    });
    if (result is! Map<String, Object?> ||
        result['group_id'] != groupId ||
        result['deleted'] != true) {
      throw const ManagementFailure('management_save_failed');
    }
  }

  Future<void> rename(ManagementKey key, String name) async {
    final result = await _call('redesign_rename_item_v1',
        {'p_kind': key.kind.name, 'p_item_id': key.id, 'p_name': name.trim()});
    if (result is! Map<String, Object?> || result['id'] != key.id) {
      {
        throw const ManagementFailure('management_save_failed');
      }
    }
  }

  Future<void> removeMember(ManagementKey key, String groupId,
      {required String requestId}) async {
    final result = await _call('redesign_remove_group_member_v1', {
      'p_kind': key.kind.name,
      'p_item_id': key.id,
      'p_expected_group_id': groupId,
      'p_request_id': requestId
    });
    if (result is! Map<String, Object?> || result['removed'] != true) {
      {
        throw const ManagementFailure('management_save_failed');
      }
    }
  }

  /// 기기 등록 해제 — terra-server REST(소프트 해제)만 쓴다. 직접 DELETE나
  /// 테이블 UPDATE로 우회하지 않는다(hard delete는 기록을 cascade 삭제한다).
  Future<void> unlink(ManagementKey key, {required String requestId}) async {
    final unlink = _unlink;
    if (unlink == null) {
      throw const ManagementFailure('management_server_unsupported');
    }
    try {
      await unlink(key.kind, key.id, requestId);
    } on ManagementFailure {
      rethrow;
    } on TerraRestException catch (error) {
      // 해제 endpoint는 2026-09-16 배포됐다 — 404는 이미 지워졌거나 이 계정 것이
      // 아닌 기기다(서버는 소유권 위반도 404). "서버 미지원"으로 안내하면 틀린다.
      if (error.statusCode == 404) {
        throw const ManagementFailure('management_not_found');
      }
      if (error.statusCode == 405) {
        throw const ManagementFailure('management_server_unsupported');
      }
      if (error.statusCode == 401 || error.statusCode == 403) {
        throw const ManagementFailure('management_auth_changed');
      }
      throw const ManagementFailure('management_save_failed');
    } catch (_) {
      throw const ManagementFailure('management_save_failed');
    }
  }

  Future<Object?> _call(String name, Map<String, Object?> params) async {
    try {
      return await _rpc(name, params).timeout(rpcTimeout);
    } on TimeoutException {
      throw const ManagementFailure('management_save_timeout');
    } on PostgrestException catch (error) {
      if (['PGRST202', '42883', '0A000'].contains(error.code)) {
        {
          throw const ManagementFailure('management_server_unsupported');
        }
      }
      if (error.code == '23505') {
        throw const ManagementFailure('management_name_duplicate');
      }
      // 그룹에 같은 종류 기기 자리가 이미 찼다(서버 방안 2026-11-30). 종류는
      // details `kind=device occupied_by=<uuid>`에서 읽고, 못 읽으면 공용 안내.
      // 일반 PT409보다 먼저 본다.
      if (error.code == 'PT409' && error.message == 'group_slot_taken') {
        final kind = RegExp(r'kind=(device|camera)')
            .firstMatch(_text(error.details) ?? '')
            ?.group(1);
        throw ManagementFailure(kind == null
            ? 'management_slot_taken'
            : 'management_slot_taken_$kind');
      }
      // PT409: 2026-09-22부터의 '구성 변경'. 구 40001은 PostgREST가 무한
      // 재시도해 앱까지 오지 않지만 호환을 위해 같이 읽는다.
      if (error.code == '40001' || error.code == 'PT409') {
        throw const ManagementFailure('management_members_changed');
      }
      if (error.code == '42501') {
        throw const ManagementFailure('management_auth_changed');
      }
      throw const ManagementFailure('management_save_failed');
    }
  }

  static String? _text(Object? value) => value is String ? value : null;
  static String _required(Object? value) {
    if (value is! String || value.isEmpty) {
      throw const FormatException('Invalid management identity');
    }
    return value;
  }
}
