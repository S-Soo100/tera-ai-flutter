import 'package:hive/hive.dart';

import '../../../core/app_installation.dart';

abstract interface class PushPreferences {
  /// 맥락 프리팝업(하이라이트·커뮤니티)을 이미 물었나 — 주제별 1회.
  bool promptAsked(String topic);
  Future<void> markPromptAsked(String topic);
  Future<String> installationId();

  /// 이 폰을 서버 푸시에 등록한 계정. 지금 계정과 같을 때만 "푸시를 받는
  /// 폰"이다. 확인하지 못했으면 null이고, 그때는 폰이 예약 알림을 직접 건다.
  String? registeredUser();
  Future<void> setRegisteredUser(String? userId);
}

class HivePushPreferences implements PushPreferences {
  /// 박스가 안 열려 있으면(위젯 테스트) "이미 물음"으로 본다 — 팝업을 띄우지
  /// 않는 쪽이 안전하다. 앱은 main에서 `app_settings`를 항상 연다.
  Box<dynamic>? get _settings =>
      Hive.isBoxOpen('app_settings') ? Hive.box('app_settings') : null;

  @override
  bool promptAsked(String topic) {
    final box = _settings;
    return box == null || box.get('push_prompt_asked_$topic') == true;
  }

  @override
  Future<void> markPromptAsked(String topic) async =>
      _settings?.put('push_prompt_asked_$topic', true);

  @override
  Future<String> installationId() => appInstallationId();

  static const _registeredUserKey = 'push_registered_user';

  @override
  String? registeredUser() {
    final value = _settings?.get(_registeredUserKey);
    return value is String ? value : null;
  }

  @override
  Future<void> setRegisteredUser(String? userId) async => userId == null
      ? _settings?.delete(_registeredUserKey)
      : _settings?.put(_registeredUserKey, userId);
}
