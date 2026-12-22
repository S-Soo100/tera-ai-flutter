import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:vivanaut/features/my_cage/data/lcd_name_sync.dart';
import 'package:vivanaut/features/my_cage/domain/redesign_management.dart';
import 'package:vivanaut/features/my_cage/presentation/lcd_name_sync_providers.dart';

/// [LcdNameSync] 대역 — 서버·Hive를 타지 않고 `request` 호출만 기록한다.
///
/// 그룹 편집·기기 상세·등록 후 도마뱀 선택 화면은 `lcdNameSyncProvider`를
/// watch한다. 실제 provider는 Supabase를 부르므로 위젯 테스트는
/// [fakeLcdNameSyncOverride]로 이것을 넣는다.
class FakeLcdNameSync implements LcdNameSync {
  final requests = <(String, LcdNameOwner)>[];

  @override
  Future<void> request(String deviceRowId, LcdNameOwner owner) async =>
      requests.add((deviceRowId, owner));

  @override
  bool get hasPending => false;

  @override
  Future<void> runAll() async {}

  @override
  Future<void> runOne(String deviceRowId) async {}
}

Override fakeLcdNameSyncOverride([FakeLcdNameSync? sync]) {
  final fake = sync ?? FakeLcdNameSync();
  return lcdNameSyncProvider.overrideWith((ref) => fake);
}
