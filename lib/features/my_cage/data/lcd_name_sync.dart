import 'package:clock/clock.dart';
import 'package:flutter/foundation.dart' show debugPrint;

import '../domain/device.dart';
import '../domain/lcd_screen_state.dart';
import '../domain/redesign_management.dart';
import 'lcd_name_sync_store.dart';

typedef _InventoryLoader = Future<ManagementInventory> Function();

/// 이름을 바꾼 뒤 사육 모듈 LCD를 그 이름에 맞춘다(2026-12-18 D3·D7·D8).
///
/// 이름은 먼저 서버에 저장되고, 여기서는 이 폰의 대기열([LcdNameSyncStore])에
/// "이 사육장 행 LCD를 이 주인 이름에 맞춰야 함"을 적은 뒤 기기가 받을 수
/// 있을 때 **그 시점의 최신 이름**을 보낸다. 서버 확정 문구
/// (`devices.lcd_text`)가 이름과 같아지면 지운다.
///
/// 판정(한 항목) — 서버 조회가 가벼운 것부터 한다(2026-12-18 리뷰: 대기
/// 항목마다 30초마다 인벤토리 전체를 읽던 것을 고침):
/// 1. 계정 없음(로그아웃·둘러보기) → 아무 함수도 부르지 않는다
/// 2. [LcdNameSyncEntry.nextAt]이 지금보다 뒤 → 건너뜀(조회 없음). 이 폰에서
///    이름을 바꾸면 [request]가 항목을 새로 써서 바로 처리된다
/// 3. 기기 행 없음·해제됨·LCD 없는 허브 → 지움(기기 한 행 조회)
/// 4. 꺼짐 → 그대로 둠(인벤토리를 읽지 않는다)
/// 5. 인벤토리의 지금 주인 ≠ 적힌 주인(빼기·그룹 삭제·이동)이거나 이름이
///    비어 있음 → 지움
/// 6. 확정 문구 == 이름(양쪽 trim) → 지움
/// 7. 보냄 → attempts+1(이름이 [LcdNameSyncEntry.lastSent]와 다르면 1부터),
///    다음 시도 = 지금 + [retryInterval]. 보내기 실패도 같다
///
/// 인벤토리·기기 조회가 실패하면 항목을 그대로 둔다. 어떤 공개 메서드도
/// 예외를 밖으로 내지 않는다.
class LcdNameSync {
  LcdNameSync({
    required LcdNameSyncStore store,
    required String? Function() account,
    required Future<DeviceLinkStatus?> Function(String deviceRowId) probe,
    required Future<void> Function(String deviceRowId, String text) send,
    required Future<ManagementInventory> Function() inventory,
    DateTime Function()? now,
  })  : _store = store,
        _account = account,
        _probe = probe,
        _send = send,
        _inventory = inventory,
        _now = now ?? (() => clock.now());

  final LcdNameSyncStore _store;
  final String? Function() _account;
  final Future<DeviceLinkStatus?> Function(String deviceRowId) _probe;
  final Future<void> Function(String deviceRowId, String text) _send;
  final Future<ManagementInventory> Function() _inventory;
  final DateTime Function() _now;

  bool _runningAll = false;
  final Set<String> _running = {};
  final Set<String> _rerun = {};

  /// 보낸 횟수 [attempts](1 이상) 뒤 다음 시도까지: 1·2·4·8·16분, 이후 30분.
  static Duration retryInterval(int attempts) => attempts >= 6
      ? const Duration(minutes: 30)
      : Duration(minutes: 1 << (attempts < 1 ? 0 : attempts - 1));

  /// 현재 계정의 대기 항목이 있는지(처리기 타이머용).
  bool get hasPending {
    try {
      final account = _account();
      return account != null && _store.entries(account).isNotEmpty;
    } catch (e) {
      debugPrint('[lcd-name-sync] hasPending failed: $e');
      return false;
    }
  }

  /// 이름 저장 뒤 부른다. 대기열에 새로 적고(간격 처음부터) 한 번 시도한다.
  Future<void> request(String deviceRowId, LcdNameOwner owner) async {
    try {
      final account = _account();
      if (account == null) return;
      await _store.save(account, deviceRowId, LcdNameSyncEntry(owner: owner));
      await runOne(deviceRowId);
    } catch (e) {
      debugPrint('[lcd-name-sync] request failed: $e');
    }
  }

  /// 현재 계정의 모든 항목을 한 번씩 처리한다. 실행 중이면 건너뛴다.
  Future<void> runAll() async {
    if (_runningAll) return;
    _runningAll = true;
    try {
      final account = _account();
      if (account == null) return;
      final ids = _store.entries(account).keys.toList();
      if (ids.isEmpty) return;
      // 한 번 돌 때 인벤토리는 한 번만 읽는다.
      Future<ManagementInventory>? shared;
      Future<ManagementInventory> load() => shared ??= _inventory();
      for (final id in ids) {
        await _guarded(id, load);
      }
    } catch (e) {
      debugPrint('[lcd-name-sync] runAll failed: $e');
    } finally {
      _runningAll = false;
    }
  }

  /// 한 항목을 처리한다. 같은 항목이 처리 중이면 끝난 뒤 한 번 더 돈다.
  Future<void> runOne(String deviceRowId) => _guarded(deviceRowId, _inventory);

  Future<void> _guarded(String id, _InventoryLoader inventory) async {
    if (_running.contains(id)) {
      _rerun.add(id);
      return;
    }
    _running.add(id);
    try {
      var loader = inventory;
      do {
        _rerun.remove(id);
        try {
          await _process(id, loader);
        } catch (e) {
          debugPrint('[lcd-name-sync] $id failed: $e');
        }
        // 다시 돌 땐 그 사이 바뀐 이름을 읽도록 인벤토리를 새로 읽는다.
        loader = _inventory;
      } while (_rerun.contains(id));
    } finally {
      _running.remove(id);
      _rerun.remove(id);
    }
  }

  Future<void> _process(String id, _InventoryLoader inventory) async {
    final account = _account();
    if (account == null) return;
    final entry = _store.load(account, id);
    if (entry == null) return;

    // 다음 시도 시각 전이면 서버를 부르지 않는다.
    final nextAt = entry.nextAt;
    if (nextAt != null && nextAt.isAfter(_now())) return;

    final status = await _probe(id);
    if (_account() != account) return;
    if (status == null || status.lcdSupport == LcdSupport.noLcd) {
      await _write(account, id, entry, null);
      return;
    }
    // 꺼져 있으면 인벤토리(여러 조회)를 읽지 않고 기다린다 — 켜진 걸 보면
    // 그때 주인·이름을 확인한다.
    if (!status.isOnline) return;

    final inv = await inventory();
    if (_account() != account) return;

    final owner = lcdNameOwnerOf(inv, id);
    final name = ownerName(inv, entry.owner)?.trim();
    // 이름이 비어 있으면 LCD를 지우게 되므로 보내지 않는다.
    if (owner != entry.owner || name == null || name.isEmpty) {
      await _write(account, id, entry, null);
      return;
    }
    if (status.lcd.text?.trim() == name) {
      await _write(account, id, entry, null);
      return;
    }

    // 이름이 바뀌었으면 간격을 처음부터.
    final sameName = entry.lastSent?.trim() == name;
    final attempts = (sameName ? entry.attempts : 0) + 1;
    try {
      await _send(id, name);
    } catch (e) {
      debugPrint('[lcd-name-sync] send $id failed: $e');
    }
    if (_account() != account) return;
    await _write(
        account,
        id,
        entry,
        LcdNameSyncEntry(
            owner: entry.owner,
            attempts: attempts,
            nextAt: _now().add(retryInterval(attempts)),
            lastSent: name));
  }

  /// 처리하는 사이 [request]가 항목을 새로 적었으면 덮지 않는다(다시 돌 때 처리).
  Future<void> _write(String account, String id, LcdNameSyncEntry expected,
      LcdNameSyncEntry? next) async {
    if (_store.load(account, id) != expected) return;
    if (next == null) {
      await _store.remove(account, id);
    } else {
      await _store.save(account, id, next);
    }
  }
}
