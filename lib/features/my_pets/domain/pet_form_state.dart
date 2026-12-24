import 'pet.dart';
import 'pet_form_draft.dart';

class PetFormSession {
  PetFormSession({required this.id, this.original, String? initialGroupId})
      : initial = PetFormDraft.fromPet(original)
            .copyWith(groupId: original?.enclosureId ?? initialGroupId);
  final String id;
  final Pet? original;
  final PetFormDraft initial;
}

class PetFormState {
  const PetFormState(
      {required this.draft,
      this.saving = false,
      this.submitted = false,
      this.saved = false,
      this.exitConfirmed = false,
      this.errorKey});
  final PetFormDraft draft;
  final bool saving;
  final bool submitted;
  final bool saved;
  final bool exitConfirmed;
  final String? errorKey;
}

class PetFormGroupOption {
  const PetFormGroupOption(
      {required this.id,
      required this.name,
      this.number,
      this.hasDevice = false,
      this.hasCamera = false,
      this.deviceName,
      this.cameraName,
      this.hasHub = false,
      this.hubName});
  final String id;
  final String name;

  /// 등록 완료 뒤 연결 화면(Figma 2619:23048)에 보이는 기기 이름.
  final String? deviceName, cameraName;

  /// 목록 순서 기반 자동 이름 번호(Figma 1043:3649 AutoName '그룹 N').
  final int? number;

  /// 카드 오른쪽 사육장·카메라 아이콘 표시 여부.
  final bool hasDevice, hasCamera;

  /// 허브모듈(카메라+사육장 한 몸)이 든 그룹 — 사육장·카메라 두 아이콘 대신
  /// 허브모듈 아이콘 하나(2026-12-03). [hasDevice]·
  /// [hasCamera]는 그대로 true다(연결 카드 판단은 바뀌지 않는다).
  final bool hasHub;

  /// 연결 확인 줄에 보일 허브모듈 이름. [hasHub]일 때만.
  final String? hubName;

  /// 연결 줄에서 통합 모듈로 보이는 그룹 — 허브이거나 사육장·카메라가 함께 있다
  /// (따로 샀어도, 2026-12-24 P3).
  bool get isIntegrated => hasHub || (hasDevice && hasCamera);

  /// 연결 줄의 종류 이름표(Figma 2619:23048·23317).
  String get kindLabelKey => isIntegrated
      ? 'home_card_kind_integrated'
      : hasDevice
          ? 'home_card_kind_cage_only'
          : 'home_card_kind_cam_only';

  /// 연결 줄의 기기 이름 — 허브 이름, 사육장이 있으면 사육장, 없으면 카메라.
  String? get linkName => hasHub
      ? hubName
      : hasDevice
          ? deviceName
          : cameraName;
}

/// The handler must persist profile + history-aware assignment as one logical
/// save, safely retrying the same pet ID after a partially completed request.
typedef PetFormSave = Future<void> Function(Pet pet, String? groupId);
