import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vivanaut/core/config/feature_flags.dart';
import 'package:vivanaut/features/home/presentation/home_control_providers.dart';
import 'package:vivanaut/features/my_cage/domain/device.dart';
import 'package:vivanaut/features/my_cage/presentation/supabase_module_providers.dart';

Future<bool> _available(Map<String, dynamic>? caps, {bool flag = true}) async {
  final c = ProviderContainer(overrides: [
    coolFanEnabledProvider.overrideWithValue(flag),
    currentDeviceIdProvider.overrideWith((ref) async => 'd1'),
    deviceListProvider.overrideWith((ref) async => [
          Device(id: 'd1', ownerId: null, enclosureId: null, name: 't',
              isOnline: true, lastSeenAt: null, capabilities: caps)
        ]),
  ]);
  addTearDown(c.dispose);
  await c.read(currentDeviceIdProvider.future);
  await c.read(deviceListProvider.future);
  return c.read(heaterAvailableProvider);
}

void main() {
  // 관훈님 회신 2026-11-30: 히터(fan2)는 허브만. nano(+카메라)는 비활성화.
  test('허브(capabilities.hub=true)만 히터를 쓸 수 있다', () async {
    expect(await _available({'hub': true}), isTrue);
    expect(await _available({'hub': true, 'fan2_timer_max_ms': 43200000}), isTrue);
  });
  test('nano(hub 없음)·capabilities 없음은 비활성', () async {
    expect(await _available({'led_dimmable': true}), isFalse);
    expect(await _available(null), isFalse);
  });
  test('기능 플래그를 끄면 허브도 비활성', () async {
    expect(await _available({'hub': true}, flag: false), isFalse);
  });
}
