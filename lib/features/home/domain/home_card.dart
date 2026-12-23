import 'package:flutter/foundation.dart';

import '../../my_cage/domain/device.dart';
import '../../my_cage/domain/terra_camera.dart';
import 'device_mode.dart';
import 'enclosure_set.dart';

/// 카드 홈의 카드 종류. [EnclosureSet.mode]와 같은 분류다.
enum HomeCardKind {
  /// 카메라와 사육 모듈("통합 모듈").
  integrated,

  /// 사육 모듈만("사육 모듈").
  cageOnly,

  /// 카메라만("크레캠").
  camOnly,
}

/// 카드 홈의 카드 하나.
@immutable
class HomeCard {
  const HomeCard({
    required this.id,
    required this.kind,
    required this.name,
    this.device,
    this.camera,
  });

  /// 기기 id. 크레캠만 있으면 카메라 id.
  final String id;
  final HomeCardKind kind;
  final String name;
  final Device? device;
  final TerraCamera? camera;

  /// 카메라 생존 신호 시각만 다른 카드는 같은 카드다 — 다르다고 하면 신호가 올
  /// 때마다 목록 전체가 다시 그려진다.
  @override
  bool operator ==(Object other) =>
      other is HomeCard &&
      other.id == id &&
      other.kind == kind &&
      other.name == name &&
      identical(other.device, device) &&
      (identical(other.camera, camera) ||
          (other.camera != null &&
              camera != null &&
              camera!.sameIgnoringHeartbeat(other.camera!)));

  @override
  int get hashCode => Object.hash(id, kind, name);
}

/// 카드 목록(기본 순서). [deviceSets]는 홈의 사육장 순서 그대로이고, 카메라만 있는
/// 카드가 그 뒤에 등록순으로 온다. 카메라만 있는 그룹은 그룹 이름을 쓴다.
List<HomeCard> buildHomeCards({
  required List<EnclosureSet> deviceSets,
  required List<EnclosureSet> groups,
  required List<TerraCamera> cameras,
}) {
  final cages = [
    for (final s in deviceSets)
      if (s.device case final device?)
        HomeCard(
            id: device.id,
            kind: s.mode == DeviceMode.integrated
                ? HomeCardKind.integrated
                : HomeCardKind.cageOnly,
            name: s.homeLabel,
            device: device,
            camera: s.camera)
  ];
  final shown = {
    for (final c in cages)
      if (c.camera != null) c.camera!.id
  };
  final aloneGroups = {
    for (final s in groups)
      if (s.mode == DeviceMode.camOnly) s.camera!.id: s
  };
  final alone = {
    for (final s in aloneGroups.values) s.camera!.id: s.camera!,
    for (final c in cameras) c.id: c,
  }.values.where((c) => !shown.contains(c.id)).toList()
    ..sort((a, b) {
      final byCreated = a.createdAt.compareTo(b.createdAt);
      return byCreated != 0 ? byCreated : a.id.compareTo(b.id);
    });
  return [
    ...cages,
    for (final c in alone)
      HomeCard(
          id: c.id,
          kind: HomeCardKind.camOnly,
          name: aloneGroups[c.id]?.homeLabel ?? c.name,
          camera: c)
  ];
}

/// [items]를 저장한 순서([saved])로 놓는다. 저장한 순서에 없는 것은 원래 순서로
/// 맨 뒤에 오고, 목록에 없는 id는 무시한다.
List<T> applyHomeOrder<T>(
    List<T> items, List<String> saved, String? Function(T) idOf) {
  if (saved.isEmpty) return items;
  final byId = {for (final item in items) idOf(item): item};
  final known = saved.toSet();
  return [
    for (final id in known)
      if (byId[id] case final item?) item,
    for (final item in items)
      if (!known.contains(idOf(item))) item,
  ];
}

List<HomeCard> applyCardOrder(List<HomeCard> cards, List<String> saved) =>
    applyHomeOrder(cards, saved, (c) => c.id);

/// 저장할 순서 — 화면에 보이는 순서([visible])에, [saved]에만 있는 id를 그 앞
/// 항목 뒤에 끼워 남긴다. 카메라 목록을 잠깐 못 읽은 사이 순서를 바꿔도 안 보이던
/// 카드의 자리를 잃지 않는다.
List<String> mergeCardOrder(List<String> visible, List<String> saved) {
  final merged = [...visible];
  for (final (i, id) in saved.indexed) {
    if (merged.contains(id)) continue;
    merged.insert(i == 0 ? 0 : merged.indexOf(saved[i - 1]) + 1, id);
  }
  return merged;
}
