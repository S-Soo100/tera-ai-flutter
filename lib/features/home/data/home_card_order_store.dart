import 'package:hive/hive.dart';

/// 카드 홈의 카드 순서(카드 id). 계정마다 따로 기억한다. 이 폰의 설정이라 서버에는
/// 올리지 않는다.
abstract class HomeCardOrderStore {
  /// 저장한 순서가 없으면 빈 목록.
  List<String> load(String userId);

  Future<void> save(String userId, List<String> ids);

  /// 로그아웃 뒤 모든 계정의 순서를 지운다(CLAUDE.md 3층 계정 격리 ③).
  Future<void> clearAll();
}

/// Hive `app_settings` 박스의 `home_card_order_<계정 id>` 키. 박스가 안 열려 있으면
/// 기억 없이 동작한다(`HiveHomeSelectionStore`와 같은 방식).
class HiveHomeCardOrderStore implements HomeCardOrderStore {
  const HiveHomeCardOrderStore();

  static const boxName = 'app_settings';
  static const _prefix = 'home_card_order_';
  static String keyFor(String userId) => '$_prefix$userId';

  Box<dynamic>? get _box => Hive.isBoxOpen(boxName) ? Hive.box(boxName) : null;

  @override
  List<String> load(String userId) {
    final value = _box?.get(keyFor(userId));
    return value is List
        ? [
            for (final id in value)
              if (id is String && id.isNotEmpty) id
          ]
        : const [];
  }

  @override
  Future<void> save(String userId, List<String> ids) async =>
      _box?.put(keyFor(userId), ids);

  @override
  Future<void> clearAll() async {
    final box = _box;
    if (box == null) return;
    await box.deleteAll(box.keys
        .where((k) => k is String && k.startsWith(_prefix))
        .toList());
  }
}
