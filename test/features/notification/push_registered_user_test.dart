import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:vivanaut/core/supabase/supabase_provider.dart';
import 'package:vivanaut/features/home/data/schedule_notification_sync.dart';
import 'package:vivanaut/features/home/presentation/schedule_providers.dart';
import 'package:vivanaut/features/notification/data/push_messaging_service.dart';
import 'package:vivanaut/features/notification/data/push_preferences.dart';
import 'package:vivanaut/features/notification/domain/push_lifecycle_controller.dart';
import 'package:vivanaut/features/notification/presentation/push_providers.dart';
import 'package:vivanaut/features/profile/presentation/profile_providers.dart';

import 'push_lifecycle_controller_test.dart';

class _Sync extends Fake implements ScheduleNotificationSync {
  int cancels = 0;
  @override
  Future<void> cancelSchedules() async => cancels++;
}

/// 이 폰이 서버 푸시를 받는가(`push_registered_user`) — 확실할 때만 남긴다.
void main() {
  late FakePushMessaging messaging;
  late RecordingPushDevices devices;
  late MemoryPushPreferences preferences;
  late PushLifecycleController controller;
  late List<String?> notified;

  setUp(() {
    messaging = FakePushMessaging();
    devices = RecordingPushDevices();
    preferences = MemoryPushPreferences();
    notified = [];
    controller = PushLifecycleController(
      messaging: messaging,
      devices: devices,
      preferences: preferences,
      appVersion: () async => '1+1',
      locale: () => 'ko',
      findNotification: (_, __) async => null,
      markRead: (_) async {},
      display: (_) async {},
      navigate: (_) {},
      permissionChanged: (_) {},
      reportError: (_) {},
      onRegistered: () => notified.add(preferences.registered),
    );
  });
  tearDown(() async {
    await controller.dispose();
    await messaging.close();
  });

  test('등록에 성공하면 계정을 남기고, 성공할 때마다 알린다', () async {
    await controller.setUser('a');
    expect(preferences.registered, 'a');
    await controller.synchronize();
    // 알릴 때는 이미 기록돼 있어야 한다.
    expect(notified, ['a', 'a']);
  });

  final failures = <String, void Function()>{
    '서버 등록 실패': () => devices.failRegistration = true,
    '조건이 안 맞아 등록하지 않음': () => devices.accepts = false,
    '토큰 없음': () => messaging.pendingToken = Completer()..complete(null),
    '빈 토큰': () => messaging.pendingToken = Completer()..complete(''),
    '토큰 조회 실패': () => messaging.pendingToken = Completer()
      ..future.ignore()
      ..completeError(StateError('offline')),
    '권한 없음': () => messaging.permission = PushPermission.denied,
  };
  for (final MapEntry(key: name, value: arrange) in failures.entries) {
    test('$name: 옛 기록을 지우고 알리지 않는다', () async {
      preferences.registered = 'a';
      arrange();
      await controller.setUser('a');
      expect(preferences.registered, isNull);
      expect(notified, isEmpty);
    });
  }

  test('등록 응답을 기다리는 사이 계정이 바뀌면 옛 계정으로 남기지 않는다', () async {
    final gate = devices.pendingRegistration = Completer<void>();
    final first = controller.setUser('a');
    await pumpEventQueue();
    final second = controller.setUser('b');
    await pumpEventQueue();
    devices.pendingRegistration = null;
    gate.complete();
    await Future.wait([first, second]);
    expect(preferences.records, isNot(contains('a')));
    expect(preferences.registered, 'b');
    expect(notified, ['b']);
  });

  test('등록 응답을 기다리는 사이 로그아웃하면 남기지 않는다', () async {
    final gate = devices.pendingRegistration = Completer<void>();
    final registration = controller.setUser('a');
    await pumpEventQueue();
    final logout = controller.logout(() async {});
    gate.complete();
    await Future.wait([registration, logout]);
    expect(preferences.records, isNot(contains('a')));
    expect(preferences.registered, isNull);
    expect(notified, isEmpty);
  });

  test('로그아웃·강제 세션 종료는 토큰 삭제가 실패해도 기록을 지운다', () async {
    messaging.failDelete = true;
    await controller.setUser('a');
    await controller.logout(() async {});
    expect(preferences.registered, isNull);
    await controller.setUser('a');
    expect(preferences.registered, 'a');
    await controller.setUser(null);
    expect(preferences.registered, isNull);
  });

  test('Hive에 남아 앱을 다시 켜도 읽고, null이면 지운다', () async {
    final dir = await Directory.systemTemp.createTemp('push_registered_test');
    Hive.init(dir.path);
    addTearDown(() async {
      await Hive.close();
      await dir.delete(recursive: true);
    });
    // 박스가 닫혀 있으면 모르는 것 — 로컬 알림을 끄지 않는다.
    expect(HivePushPreferences().registeredUser(), isNull);
    final box = await Hive.openBox<dynamic>('app_settings');
    await HivePushPreferences().setRegisteredUser('a');
    expect(box.get('push_registered_user'), 'a');
    expect(HivePushPreferences().registeredUser(), 'a');
    await HivePushPreferences().setRegisteredUser(null);
    expect(box.containsKey('push_registered_user'), isFalse);
  });

  test('provider: 등록에 성공하면 걸린 예약 알림을 내린다', () async {
    final sync = _Sync();
    final container = ProviderContainer(overrides: [
      supabaseClientProvider.overrideWithValue(SupabaseClient(
          'http://localhost', 'test',
          authOptions: const AuthClientOptions(autoRefreshToken: false))),
      pushMessagingProvider.overrideWithValue(messaging),
      pushDevicesProvider.overrideWithValue(devices),
      pushPreferencesProvider.overrideWithValue(preferences),
      appVersionProvider.overrideWith((ref) async => '1+1'),
      scheduleNotificationSyncProvider.overrideWithValue(sync),
    ]);
    addTearDown(container.dispose);
    await container.read(pushLifecycleControllerProvider).setUser('a');
    expect(sync.cancels, 1);
  });
}
