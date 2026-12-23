// 카드 홈 테스트 공용 데이터.
import 'package:vivanaut/features/home/data/home_card_order_store.dart';
import 'package:vivanaut/features/home/data/home_selection_store.dart';
import 'package:vivanaut/features/home/presentation/home_card_providers.dart';
import 'package:vivanaut/features/my_cage/domain/device.dart';
import 'package:vivanaut/features/my_cage/domain/enclosure.dart';
import 'package:vivanaut/features/my_cage/domain/terra_camera.dart';
import 'package:vivanaut/features/my_pets/data/pet_repository.dart';
import 'package:vivanaut/features/my_pets/domain/pet.dart';

/// [day]는 등록일(2026년 1월).
Device cardDevice(String id, {required int day, String? group, String? name}) =>
    Device(
        id: id,
        ownerId: null,
        enclosureId: group,
        name: name ?? '$id 사육장',
        isOnline: true,
        lastSeenAt: null,
        createdAt: DateTime.utc(2026, 1, day));

Enclosure cardGroup(String id, String name, {required int day}) =>
    Enclosure(id: id, name: name, createdAt: DateTime.utc(2026, 1, day));

TerraCamera cardCamera(String id,
        {required int day,
        String? group,
        String? name,
        DateTime? seen,
        bool online = true}) =>
    TerraCamera(
        id: id,
        cameraId: 'p4cam-$id',
        name: name ?? id,
        isOnline: online,
        lastSeenAt: seen,
        enclosureId: group,
        createdAt: DateTime.utc(2026, 1, day));

class MemoryOrderStore implements HomeCardOrderStore {
  final values = <String, List<String>>{};
  @override
  List<String> load(String userId) => values[userId] ?? const [];
  @override
  Future<void> save(String userId, List<String> ids) async =>
      values[userId] = ids;
  @override
  Future<void> clearAll() async => values.clear();
}

class MemorySelectionStore implements HomeSelectionStore {
  final values = <String, String?>{};
  @override
  String? load(String userId) => values[userId];
  @override
  Future<void> save(String userId, String? deviceId) async =>
      values[userId] = deviceId;
  @override
  Future<void> clearAll() async => values.clear();
}

class FixedOrder extends HomeCardOrder {
  FixedOrder(this.saved);
  final List<String> saved;
  @override
  List<String> build() => saved;
}

class NoPets extends PetRepository {
  @override
  Future<void> clearPets() async {}
  @override
  List<Pet> getAllPets() => const [];
}
