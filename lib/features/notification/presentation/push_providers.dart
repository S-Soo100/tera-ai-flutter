import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/router/app_router.dart';
import '../../../core/router/router_top_path.dart';
import '../../../core/supabase/supabase_provider.dart';
import '../../app_update/presentation/app_update_providers.dart';
import '../../../shared/services/local_notifications.dart';
import '../../home/data/home_card_order_store.dart';
import '../../home/data/home_selection_store.dart';
import '../../home/presentation/home_set_providers.dart';
import '../../home/presentation/schedule_providers.dart';
import '../../my_cage/data/device_wifi_name_store.dart';
import '../../my_cage/data/lcd_name_sync_store.dart';
import '../../my_cage/data/lcd_quiet_store.dart';
import '../../my_cage/data/lcd_text_store.dart';
import '../../profile/presentation/profile_providers.dart';
import '../data/push_device_repository.dart';
import '../data/push_messaging_service.dart';
import '../data/push_preferences.dart';
import '../domain/app_notification.dart';
import '../domain/notification_open_target.dart';
import '../domain/push_lifecycle_controller.dart';
import 'notification_providers.dart';

final pushMessagingProvider =
    Provider<PushMessagingPort>((ref) => PushMessagingService());
final pushPreferencesProvider =
    Provider<PushPreferences>((ref) => HivePushPreferences());
final pushPermissionProvider =
    StateProvider<PushPermission>((ref) => PushPermission.unavailable);
final pushPermissionBusyProvider = StateProvider<bool>((ref) => false);
final pushDevicesProvider = Provider<PushDevicePort>((ref) {
  final client = ref.watch(supabaseClientProvider);
  return PushDeviceRepository(
      currentUserId: () => client.auth.currentUser?.id,
      rpc: (name, params) async {
        await client.rpc(name, params: params);
      });
});

/// 알림 탭이 홈 선택을 옮겨도 되는 내 사육장 기기 id들 — 푸시 탭·로컬 알림
/// 탭이 같은 목록(홈 세트)을 본다. 테스트는 이 provider를 바꿔 끼운다.
final notificationDeviceIdsProvider =
    Provider<Future<Iterable<String>> Function()>(
        (ref) => () async => (await ref.read(homeDeviceSetsProvider.future))
            .map((set) => set.device?.id)
            .whereType<String>());

final pushLifecycleControllerProvider =
    Provider<PushLifecycleController>((ref) {
  final notifications = ref.watch(notificationRepositoryProvider);
  final core = LocalNotifications.instance;
  final scheduleAlarms = ref.watch(scheduleNotificationSyncProvider);
  final controller = PushLifecycleController(
    messaging: ref.watch(pushMessagingProvider),
    devices: ref.watch(pushDevicesProvider),
    preferences: ref.watch(pushPreferencesProvider),
    appVersion: () => ref.read(appVersionProvider.future),
    locale: () => 'ko',
    findNotification: (id, userId) =>
        notifications.findById(id, userId).timeout(const Duration(seconds: 10)),
    markRead: notifications.markRead,
    display: (message) => core.showRemote(
      // Negative IDs never cancel/replace the existing positive fan timer IDs.
      id: -1 - (message.notificationId.hashCode & 0x3fffffff),
      title: message.title, body: message.body,
      safety: usesSafetyChannel(message.kind),
      schedule: usesScheduleChannel(message.kind),
      payload: jsonEncode({
        'notification_id': message.notificationId,
        'kind': message.kind,
        'route': message.route
      }),
    ),
    // 로그아웃 뒤 로컬 정리 — 예약 알림과 기기별 Wi-Fi 이름(집·사무실
    // 네트워크 이름이라 계정 데이터로 본다, CLAUDE.md 3층 계정 격리 ③),
    // 기기별 LCD 문구·화면 꺼짐 예약 시간, 홈에서 마지막으로 본 사육장과 카드 순서.
    clearLocalNotifications: () async {
      // 돌던 예약 알림 동기화가 끝나기를 기다린다. 그냥 지우면 그 동기화가
      // 이전 계정의 알림을 마저 건다.
      await scheduleAlarms.cancelSchedules();
      await core.cancelAll();
      await const HiveDeviceWifiNameStore().clearAll();
      await const HiveLcdTextStore().clearAll();
      await const HiveLcdQuietStore().clearAll();
      await const HiveLcdNameSyncStore().clearAll();
      await const HiveHomeSelectionStore().clearAll();
      await const HiveHomeCardOrderStore().clearAll();
    },
    // 이제 예약 결과를 서버가 알린다. 등록 전에 폰이 걸어 둔 예약 알림을 내린다.
    onRegistered: () => unawaited(scheduleAlarms.cancelSchedules()),
    prepareOpen: (item) => selectNotificationDevice(item.targetDeviceId,
        myDeviceIds: ref.read(notificationDeviceIdsProvider),
        select: (id) =>
            ref.read(selectedHomeDeviceIdProvider.notifier).state = id),
    navigate: (route) {
      final router = ref.read(routerProvider);
      // 강제 업데이트 중이면 옮기지 않고, 이미 그 화면(실제 맨 위)이면 다시
      // 열지 않는다 — 주소는 push한 화면을 반영하지 않는다.
      if (shouldOpenFromNotification(router, route,
          updateRequired: ref.read(updateRequiredProvider))) {
        unawaited(router.push<void>(route));
      }
    },
    permissionChanged: (permission) =>
        ref.read(pushPermissionProvider.notifier).state = permission,
    reportError: (code) => debugPrint('[push] $code failed'),
  );
  ref.onDispose(() => unawaited(controller.dispose()));
  return controller;
});

Future<void> requestPushPermission(WidgetRef ref, {bool retry = false}) async {
  if (ref.read(pushPermissionBusyProvider)) return;
  final busy = ref.read(pushPermissionBusyProvider.notifier);
  final controller = ref.read(pushLifecycleControllerProvider);
  busy.state = true;
  try {
    await controller.requestPermission(retry: retry);
  } finally {
    busy.state = false;
  }
}
