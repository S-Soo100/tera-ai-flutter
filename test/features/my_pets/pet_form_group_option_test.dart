import 'package:flutter_test/flutter_test.dart';
import 'package:vivanaut/features/home/domain/enclosure_set.dart';
import 'package:vivanaut/features/my_cage/domain/device.dart';
import 'package:vivanaut/features/my_cage/domain/enclosure.dart';
import 'package:vivanaut/features/my_cage/domain/terra_camera.dart';
import 'package:vivanaut/features/my_pets/presentation/pet_form_route.dart';

/// 도마뱀 등록 화면의 그룹 카드 — 이 화면은 짝 id 없이 EnclosureSet만 받는다.
/// 허브 사육장(capabilities.hub) + 카메라가 같은 그룹이면 허브모듈 한 기기다
/// (그룹당 사육장 1·카메라 1, 2026-12-03).
void main() {
  final group =
      Enclosure(id: 'g', name: '마뱀이네 집', createdAt: DateTime.utc(2026));
  Device device({bool hub = false}) => Device(
      id: 'd',
      ownerId: 'u',
      enclosureId: 'g',
      name: '허브모듈 1',
      isOnline: true,
      lastSeenAt: null,
      capabilities: hub ? const {'hub': true} : null);
  final camera = TerraCamera(
      id: 'c',
      cameraId: 'p4',
      name: '허브모듈 1',
      isOnline: true,
      createdAt: DateTime.utc(2026));
  EnclosureSet set({Device? d, TerraCamera? c}) =>
      EnclosureSet(enclosure: group, device: d, camera: c, pet: null);

  test('허브 사육장 + 카메라가 같은 그룹이면 허브모듈 한 기기', () {
    final option =
        petFormGroupOption(group, 1, set(d: device(hub: true), c: camera));
    expect(option.hasHub, isTrue);
    expect(option.hubName, '허브모듈 1');
    expect(option.hasDevice, isTrue);
    expect(option.hasCamera, isTrue);
    expect(option.number, 1);
  });

  test('nano 사육장 + 카메라는 지금처럼 두 기기', () {
    final option = petFormGroupOption(group, 2, set(d: device(), c: camera));
    expect(option.hasHub, isFalse);
    expect(option.hubName, isNull);
    expect(option.hasDevice, isTrue);
    expect(option.hasCamera, isTrue);
  });

  test('카메라 없는 허브 사육장은 허브모듈로 보지 않는다', () {
    final option = petFormGroupOption(group, 1, set(d: device(hub: true)));
    expect(option.hasHub, isFalse);
    expect(option.hasDevice, isTrue);
    expect(option.hasCamera, isFalse);
  });

  test('기기 없는 그룹', () {
    final option = petFormGroupOption(group, 1, null);
    expect(option.hasHub, isFalse);
    expect(option.hasDevice, isFalse);
    expect(option.hasCamera, isFalse);
  });
}
