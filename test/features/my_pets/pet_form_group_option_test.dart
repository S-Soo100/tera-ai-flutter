import 'package:flutter_test/flutter_test.dart';
import 'package:vivanaut/features/home/domain/enclosure_set.dart';
import 'package:vivanaut/features/my_cage/domain/device.dart';
import 'package:vivanaut/features/my_cage/domain/enclosure.dart';
import 'package:vivanaut/features/my_cage/domain/redesign_management.dart';
import 'package:vivanaut/features/my_cage/domain/terra_camera.dart';
import 'package:vivanaut/features/my_pets/presentation/pet_form_route.dart';

/// 도마뱀 등록 화면의 그룹 카드 — 같은 그룹의 사육장·카메라가 실제로 짝
/// 연결(cameras.device_id → 인벤토리 pairedId)돼 있을 때만 허브모듈 한 기기다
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
  ManagementInventory inventory({required bool paired}) =>
      ManagementInventory(groups: const [], items: [
        ManagementItem(
            key: const ManagementKey(kind: ManagementKind.device, id: 'd'),
            name: '허브모듈 1',
            groupId: 'g',
            pairedId: paired ? 'c' : null),
        ManagementItem(
            key: const ManagementKey(kind: ManagementKind.camera, id: 'c'),
            name: '허브모듈 1',
            groupId: 'g',
            pairedId: paired ? 'd' : null),
      ]);

  test('짝 연결된 사육장 + 카메라가 같은 그룹이면 허브모듈 한 기기', () {
    final option = petFormGroupOption(
        group, 1, set(d: device(hub: true), c: camera),
        inventory: inventory(paired: true));
    expect(option.hasHub, isTrue);
    expect(option.hubName, '허브모듈 1');
    expect(option.hasDevice, isTrue);
    expect(option.hasCamera, isTrue);
    expect(option.number, 1);
  });

  test('허브 표지(capabilities.hub)가 있어도 짝 연결이 없으면 두 기기', () {
    final option = petFormGroupOption(
        group, 1, set(d: device(hub: true), c: camera),
        inventory: inventory(paired: false));
    expect(option.hasHub, isFalse);
    expect(option.hubName, isNull);
  });

  test('인벤토리를 아직 못 읽었으면 두 기기', () {
    final option =
        petFormGroupOption(group, 1, set(d: device(hub: true), c: camera));
    expect(option.hasHub, isFalse);
  });

  test('nano 사육장 + 카메라는 지금처럼 두 기기', () {
    final option = petFormGroupOption(group, 2, set(d: device(), c: camera),
        inventory: inventory(paired: false));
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
