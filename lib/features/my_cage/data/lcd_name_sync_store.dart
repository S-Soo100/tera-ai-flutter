import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:hive/hive.dart';

import '../domain/redesign_management.dart';

/// "이 사육장 행의 LCD를 이 이름 주인에 맞춰야 함" 한 건(2026-12-18 D8).
///
/// 문구가 아니라 주인만 적는다 — 보낼 때 인벤토리에서 최신 이름을 읽는다.
/// [attempts]는 보낸 횟수, [nextAt]은 다음 시도 시각(폰 시계), [lastSent]는
/// 마지막으로 보낸 이름이다(이름이 바뀌면 간격을 처음으로 돌리는 기준).
@immutable
class LcdNameSyncEntry {
  const LcdNameSyncEntry(
      {required this.owner, this.attempts = 0, this.nextAt, this.lastSent});

  final LcdNameOwner owner;
  final int attempts;
  final DateTime? nextAt;
  final String? lastSent;

  String encode() => jsonEncode(<String, Object?>{
        'owner': owner.encode(),
        'attempts': attempts,
        'nextAt': nextAt?.toIso8601String(),
        'lastSent': lastSent,
      });

  /// 깨진 값(JSON 아님·주인 해석 불가·타입 불일치)은 null — 없는 것으로 본다.
  static LcdNameSyncEntry? decode(Object? raw) {
    if (raw is! String || raw.isEmpty) return null;
    final Object? json;
    try {
      json = jsonDecode(raw);
    } on FormatException {
      return null;
    }
    if (json is! Map<String, dynamic>) return null;
    final ownerRaw = json['owner'];
    final attempts = json['attempts'];
    final nextAtRaw = json['nextAt'];
    final lastSent = json['lastSent'];
    if (ownerRaw is! String) return null;
    final owner = LcdNameOwner.decode(ownerRaw);
    if (owner == null) return null;
    if (attempts is! int || attempts < 0) return null;
    if (lastSent != null && lastSent is! String) return null;
    DateTime? nextAt;
    if (nextAtRaw != null) {
      if (nextAtRaw is! String) return null;
      nextAt = DateTime.tryParse(nextAtRaw);
      if (nextAt == null) return null;
    }
    return LcdNameSyncEntry(
        owner: owner,
        attempts: attempts,
        nextAt: nextAt,
        lastSent: lastSent as String?);
  }

  @override
  bool operator ==(Object other) =>
      other is LcdNameSyncEntry &&
      other.owner == owner &&
      other.attempts == attempts &&
      other.nextAt == nextAt &&
      other.lastSent == lastSent;

  @override
  int get hashCode => Object.hash(owner, attempts, nextAt, lastSent);
}

/// 이 폰에만 있는 LCD 이름 맞추기 대기열(계정·사육장 행 id별).
abstract class LcdNameSyncStore {
  LcdNameSyncEntry? load(String account, String deviceRowId);
  Future<void> save(String account, String deviceRowId, LcdNameSyncEntry entry);
  Future<void> remove(String account, String deviceRowId);

  /// 이 계정의 사육장 행 id → 항목. 깨진 항목은 빠진다.
  Map<String, LcdNameSyncEntry> entries(String account);

  /// 로그아웃 때 모든 계정의 대기열을 지운다(CLAUDE.md 3층 계정 격리 ③).
  Future<void> clearAll();
}

/// Hive `app_settings` 박스의 `lcd_name_sync_<계정>_<사육장 행 id>` 키.
/// 박스는 `main.dart`가 연다 — 안 열려 있으면 아무것도 하지 않는다.
class HiveLcdNameSyncStore implements LcdNameSyncStore {
  const HiveLcdNameSyncStore();

  static const boxName = 'app_settings';
  static const _prefix = 'lcd_name_sync_';

  static String keyFor(String account, String deviceRowId) =>
      '$_prefix${account}_$deviceRowId';

  Box<dynamic>? get _box => Hive.isBoxOpen(boxName) ? Hive.box(boxName) : null;

  @override
  LcdNameSyncEntry? load(String account, String deviceRowId) =>
      LcdNameSyncEntry.decode(_box?.get(keyFor(account, deviceRowId)));

  @override
  Future<void> save(
      String account, String deviceRowId, LcdNameSyncEntry entry) async {
    await _box?.put(keyFor(account, deviceRowId), entry.encode());
  }

  @override
  Future<void> remove(String account, String deviceRowId) async {
    await _box?.delete(keyFor(account, deviceRowId));
  }

  @override
  Map<String, LcdNameSyncEntry> entries(String account) {
    final box = _box;
    if (box == null) return const {};
    final head = '$_prefix${account}_';
    final result = <String, LcdNameSyncEntry>{};
    for (final key in box.keys) {
      if (key is! String || !key.startsWith(head)) continue;
      final deviceRowId = key.substring(head.length);
      if (deviceRowId.isEmpty) continue;
      final entry = LcdNameSyncEntry.decode(box.get(key));
      if (entry != null) result[deviceRowId] = entry;
    }
    return result;
  }

  @override
  Future<void> clearAll() async {
    final box = _box;
    if (box == null) return;
    await box.deleteAll(
        box.keys.where((k) => k is String && k.startsWith(_prefix)).toList());
  }
}
