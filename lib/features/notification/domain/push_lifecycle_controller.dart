import 'dart:async';
import '../data/push_device_repository.dart';
import '../data/push_messaging_service.dart';
import '../data/push_preferences.dart';
import 'app_notification.dart';
import 'notification_route.dart';

/// Serializes registration and logout; stale async completions cannot re-enable
/// a signed-out installation or show another account's notification.
class PushLifecycleController {
  PushLifecycleController(
      {required this.messaging,
      required this.devices,
      required this.preferences,
      required this.appVersion,
      required this.locale,
      required this.findNotification,
      required this.markRead,
      required this.display,
      required this.navigate,
      required this.permissionChanged,
      required this.reportError,
      this.prepareOpen,
      this.clearLocalNotifications,
      this.onRegistered});

  final PushMessagingPort messaging;
  final PushDevicePort devices;
  final PushPreferences preferences;
  final Future<String> Function() appVersion;
  final String Function() locale;
  final Future<AppNotification?> Function(String, String) findNotification;
  final Future<void> Function(String) markRead;
  final Future<void> Function(PushMessage) display;
  final void Function(String) navigate;
  final void Function(PushPermission) permissionChanged;
  final void Function(String) reportError;

  /// 알림 화면으로 이동한 **뒤에** 기다리지 않고 부른다 — 온습도 이탈 알림이면
  /// 그 사육장으로 홈 세트를 옮긴다(2026-11-02). 기기 목록 조회(최대 수 초)가
  /// 이동을 늦추지 않게 하려는 것이고, 온습도 상세는 홈 세트를 지켜보므로
  /// 옮겨지는 순간 그 사육장으로 바뀐다. 실패는 보고만 한다.
  final Future<void> Function(AppNotification)? prepareOpen;

  /// 로그아웃 뒤 이 폰의 로컬 알림을 내린다 — 예약·팬 타이머 알림은 기기(계정)
  /// 몫이라 다음 계정에 남으면 안 된다(2026-09-25).
  final Future<void> Function()? clearLocalNotifications;

  /// 서버 등록에 성공할 때마다 부른다. 이때는 등록 기록
  /// ([PushPreferences.registeredUser])이 이미 남아 있다.
  final void Function()? onRegistered;

  final _subscriptions = <StreamSubscription<Object?>>[];
  final _displayed = <String>{};
  final _opened = <String>{};
  Future<void> _registrations = Future.value();
  Future<void>? _transportDeletion;
  String? _userId;
  int _generation = 0;
  bool _disposed = false;
  bool _started = false;
  bool _loggingOut = false;
  bool _logoutInProgress = false;
  PushMessage? _pendingTap;

  Future<void> start() async {
    if (_started || _disposed || !messaging.supported) return;
    _started = true;
    _subscriptions.addAll([
      messaging.onTokenRefresh.listen(
          (token) => unawaited(synchronize(token: token)),
          onError: (Object _) => reportError('token_stream')),
      messaging.onMessage.listen(
          (message) =>
              unawaited(_guard(() => foreground(message), 'foreground')),
          onError: (Object _) => reportError('message_stream')),
      messaging.onMessageOpenedApp.listen(
          (message) => unawaited(_guard(() => open(message), 'tap')),
          onError: (Object _) => reportError('tap_stream')),
    ]);
    await _guard(() async {
      final initial = await messaging.getInitialMessage();
      if (initial != null) await open(initial);
    }, 'initial_message');
  }

  Future<void> setUser(String? userId) async {
    if (_disposed) return;
    final previousUserId = _userId;
    if (_userId != userId) {
      _generation++;
      final generation = _generation;
      _displayed.clear();
      _opened.clear();
      _userId = userId;
      if (previousUserId != null && !_logoutInProgress) {
        // Auth can disappear or switch accounts with a coalesced null event.
        // The old session cannot deactivate remotely; always rotate transport.
        _loggingOut = true;
        _pendingTap = null;
        await _deleteTransport();
        if (userId == null) return;
      }
      if (userId != null && !_logoutInProgress) {
        await _transportDeletion;
        if (_disposed || _generation != generation || _logoutInProgress) return;
        _loggingOut = false;
      }
    }
    await synchronize();
    final pending = _pendingTap;
    if (pending != null && _userId != null) {
      _pendingTap = null;
      await _guard(() => open(pending), 'pending_tap');
    }
  }

  bool _current(String userId, int generation) =>
      !_disposed &&
      !_loggingOut &&
      _userId == userId &&
      _generation == generation;

  Future<void> synchronize({String? token}) {
    final userId = _userId;
    final generation = _generation;
    if (userId == null ||
        !_current(userId, generation) ||
        !messaging.supported) {
      return Future.value();
    }
    return _registrations = _registrations.then((_) => _guard(() async {
          if (!_current(userId, generation)) return;
          var registered = false;
          try {
            registered = await _register(userId, generation, token);
          } finally {
            // 확인하지 못했으면 지운다. 알림이 아예 없는 것보다 잠깐 두 번
            // 오는 쪽이 낫다. 계정이 바뀌었으면 토큰을 지우는 쪽이 정리한다.
            if (_current(userId, generation)) {
              await preferences.setRegisteredUser(registered ? userId : null);
            }
          }
          if (registered && _current(userId, generation)) onRegistered?.call();
        }, 'registration'));
  }

  Future<bool> _register(String userId, int generation, String? token) async {
    final permission = await messaging.getPermission();
    if (!_current(userId, generation)) return false;
    permissionChanged(permission);
    if (permission != PushPermission.authorized) return false;
    final currentToken = token ?? await messaging.getToken();
    if (!_current(userId, generation) ||
        currentToken == null ||
        currentToken.isEmpty) {
      return false;
    }
    final installation = await preferences.installationId();
    final version = await appVersion();
    if (!_current(userId, generation)) return false;
    return devices.register(
        userId: userId,
        installationId: installation,
        token: currentToken,
        appVersion: version,
        locale: locale());
  }

  Future<void> requestPermission({bool retry = false}) async {
    if (_userId == null || _loggingOut || !messaging.supported) return;
    await _guard(() async {
      final permission = await messaging.requestPermission();
      if (_disposed) return;
      permissionChanged(permission);
      if (permission == PushPermission.authorized) {
        await synchronize();
      } else if (retry && permission == PushPermission.denied) {
        await messaging.openSettings();
      }
    }, 'permission');
  }

  Future<void> logout(Future<void> Function() signOut) async {
    _logoutInProgress = true;
    _loggingOut = true;
    _generation++;
    _pendingTap = null;
    try {
      await _registrations;
      await _guard(() async {
        if (messaging.supported) {
          await devices.deactivate(await preferences.installationId());
        }
      }, 'deactivation');
      await _deleteTransport();
      await signOut();
      _userId = null;
      final clear = clearLocalNotifications;
      if (clear != null) await _guard(clear, 'local_notifications');
    } catch (_) {
      // Failed signout leaves the session authenticated; allow a later retry.
      _loggingOut = false;
      rethrow;
    } finally {
      _logoutInProgress = false;
    }
  }

  /// 토큰 삭제가 실패해도 등록 기록은 지운다.
  Future<void> _deleteTransport() =>
      _transportDeletion ??= _registrations.then((_) async {
        await _guard(
            () => preferences.setRegisteredUser(null), 'registration_record');
        await _guard(() async {
          if (messaging.supported) await messaging.deleteToken();
        }, 'transport_deletion');
      }).whenComplete(() => _transportDeletion = null);

  Future<void> foreground(PushMessage message) async {
    final userId = _userId;
    final generation = _generation;
    if (userId == null ||
        !_current(userId, generation) ||
        message.notificationId.isEmpty) {
      return;
    }
    final key = message.notificationId;
    if (!_displayed.add(key)) return;
    var delivered = false;
    try {
      final item = await findNotification(message.notificationId, userId);
      if (item == null ||
          item.userId != userId ||
          !_current(userId, generation)) {
        return;
      }
      if (await messaging.getPermission() != PushPermission.authorized ||
          !_current(userId, generation)) {
        return;
      }
      await display(PushMessage(
          messageId: message.messageId,
          notificationId: item.id,
          kind: item.kind,
          route: item.safeRoute,
          title: item.title,
          body: item.body));
      delivered = true;
      _bound(_displayed);
    } finally {
      if (!delivered && generation == _generation) _displayed.remove(key);
    }
  }

  Future<void> open(PushMessage message) async {
    if (_disposed || _loggingOut || message.notificationId.isEmpty) return;
    final userId = _userId;
    if (userId == null) {
      _pendingTap = message;
      return;
    }
    final generation = _generation;
    if (!_opened.add(message.notificationId)) return;
    var opened = false;
    try {
      final item = await findNotification(message.notificationId, userId);
      if (item == null ||
          item.userId != userId ||
          !_current(userId, generation)) {
        return;
      }
      await markRead(item.id);
      if (!_current(userId, generation)) return;
      // Both the payload and the current DB record must permit this destination.
      final route = knownNotificationKinds.contains(message.kind)
          ? sanitizeNotificationRoute(message.route)
          : '/notifications';
      final destination = route == item.safeRoute ? route : '/notifications';
      navigate(destination);
      opened = true;
      _bound(_opened);
      final prepare = prepareOpen;
      if (prepare != null && destination != '/notifications') {
        unawaited(_guard(() => prepare(item), 'open_target'));
      }
    } finally {
      if (!opened && generation == _generation) {
        _opened.remove(message.notificationId);
      }
    }
  }

  void _bound(Set<String> ids) {
    if (ids.length > 128) ids.remove(ids.first);
  }

  Future<void> _guard(Future<void> Function() action, String code) async {
    try {
      await action();
    } catch (_) {
      if (!_disposed) reportError(code);
    }
  }

  Future<void> dispose() async {
    _disposed = true;
    _generation++;
    for (final subscription in _subscriptions) {
      await subscription.cancel();
    }
    _subscriptions.clear();
  }
}
