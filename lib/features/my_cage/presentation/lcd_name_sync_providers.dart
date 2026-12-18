import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/lcd_name_sync.dart';
import '../data/lcd_name_sync_store.dart';
import '../data/lcd_repository.dart';
import '../data/redesign_group_repository.dart';
import 'device_management_controller.dart';
import 'supabase_module_providers.dart';
import 'widgets/lcd_setting_tile.dart';

/// 이름을 바꾼 뒤 LCD를 맞추는 대기열 처리기([LcdNameSync]).
///
/// autoDispose인 [redesignGroupRepositoryProvider]를 조합하므로 이것도
/// autoDispose다. 계정은 [lcdTextAccountProvider](계정 id만 감시)를 쓰고,
/// 그룹 저장소가 없으면(로그아웃·둘러보기) 계정 없음으로 본다 — 그때
/// [LcdNameSync]는 서버를 부르지 않는다.
final lcdNameSyncProvider = Provider.autoDispose<LcdNameSync>((ref) {
  final repo = ref.watch(redesignGroupRepositoryProvider);
  final accountId = ref.watch(lcdTextAccountProvider);
  final account = repo == null ? null : accountId;
  final modules = ref.watch(supabaseModuleControlRepositoryProvider);
  final lcd = ref.watch(lcdRepositoryProvider);
  return LcdNameSync(
    store: const HiveLcdNameSyncStore(),
    account: () => account,
    probe: modules.fetchLinkStatus,
    send: lcd.setText,
    inventory: () async {
      if (repo == null) {
        throw const ManagementFailure('management_auth_changed');
      }
      return repo.load();
    },
  );
});
