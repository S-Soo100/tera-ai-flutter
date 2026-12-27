/// flutter_local_notifications 공용 코어 — 팬 타이머·예약 알림이 나눠 쓴다.
///
/// 초기화·권한·스케줄 모드 판단을 한 곳에 둔다. 소비처를 늘릴 때 플러그인
/// 초기화를 복붙하면 iOS 권한 요청 시점이 화면마다 달라진다 — 반드시 여기를
/// 경유할 것.
library;

import 'package:flutter/foundation.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import '../../features/notification/data/push_preferences.dart';
import '../../features/notification/domain/push_consent_flow.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

class LocalNotifications {
  LocalNotifications._();

  static final LocalNotifications instance = LocalNotifications._();

  final FlutterLocalNotificationsPlugin plugin =
      FlutterLocalNotificationsPlugin();
  bool _pluginReady = false;
  Future<void>? _pluginInitializing;
  bool _timezoneReady = false;
  Future<void>? _timezoneLoading;
  bool _initialTapDelivered = false;
  void Function(String payload)? onTap;

  /// 이 폰에 걸어 둔 로컬 알림(예약 시각·팬 타이머)을 모두 내린다. 로그아웃
  /// 뒤에도 이전 계정 기기의 예약 알림이 매일 울렸다(2026-09-25 점검).
  Future<void> cancelAll() async {
    await ensurePluginReady();
    await plugin.cancelAll();
  }

  /// **예약용** 초기화 — 플러그인 + 시간대 DB. 시각 예약(`zonedSchedule`)과
  /// `tz.local`을 쓰는 곳은 이것을 부른다. 알림을 한 번도 예약하지 않는
  /// 사용자는 시간대 DB 파싱 비용을 내지 않는다.
  Future<void> ensureInitialized() async {
    await ensurePluginReady();
    await _ensureTimezone();
  }

  /// 플러그인만 — 알림 탭 콜백·앱 실행 정보·즉시 표시·전체 취소용. 앱이
  /// 백그라운드에 있다가 알림을 누르면 이 프로세스에서 초기화된 적이 있어야
  /// 탭이 전달되므로 앱 시작 때 부른다(`PushLifecycleObserver`). 시간대 DB는
  /// 읽지 않는다(코드 리뷰 2026-11-18 — 시작 비용).
  Future<void> ensurePluginReady() {
    if (_pluginReady) return Future.value();
    return _pluginInitializing ??=
        _initializePlugin().whenComplete(() => _pluginInitializing = null);
  }

  Future<void> _ensureTimezone() {
    if (_timezoneReady) return Future.value();
    return _timezoneLoading ??=
        _loadTimezone().whenComplete(() => _timezoneLoading = null);
  }

  Future<void> _loadTimezone() async {
    tzdata.initializeTimeZones();
    try {
      // 시각 반복 알림(daily 09:15 등)은 tz.local의 벽시계 성분으로 반복된다
      // — 실제 기기 시간대를 심어야 한다. 실패해도 치명적이지 않아 삼킨다:
      // 한국은 DST가 없어 UTC 기본값으로도 첫 발화 절대시각 기준의 반복이
      // 같은 벽시계 시각에 떨어진다.
      final info = await FlutterTimezone.getLocalTimezone();
      tz.setLocalLocation(tz.getLocation(info.identifier));
    } catch (e) {
      debugPrint('[local-notif] timezone detect failed, using default: $e');
    }
    _timezoneReady = true;
  }

  Future<void> _initializePlugin() async {
    await plugin.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings('@mipmap/ic_launcher'),
        // 권한은 기동 시가 아니라 첫 예약 직전에 요청한다 — 맥락 없는 권한
        // 팝업은 거부율만 높인다.
        iOS: DarwinInitializationSettings(
          requestAlertPermission: false,
          requestBadgePermission: false,
          requestSoundPermission: false,
        ),
      ),
      onDidReceiveNotificationResponse: (response) {
        final payload = response.payload;
        if (payload != null && payload.isNotEmpty) onTap?.call(payload);
      },
    );
    final android = plugin.resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin>();
    await android?.createNotificationChannel(AndroidNotificationChannel(
      'vivanaut_default',
      'push_channel_default_name'.tr(),
      description: 'push_channel_default_description'.tr(),
      importance: Importance.defaultImportance,
    ));
    await android?.createNotificationChannel(AndroidNotificationChannel(
      'vivanaut_safety',
      'push_channel_safety_name'.tr(),
      description: 'push_channel_safety_description'.tr(),
      importance: Importance.high,
    ));
    // 서버가 보내는 예약 결과 푸시도 이 채널을 쓴다. 폰이 예약 알림을 건 적이
    // 없어도 채널이 있어야 한다.
    await android?.createNotificationChannel(AndroidNotificationChannel(
      'schedule',
      'notif_channel_schedule_name'.tr(),
      description: 'notif_channel_schedule_desc'.tr(),
      importance: Importance.high,
    ));
    _pluginReady = true;
  }

  Future<void> deliverInitialTap() async {
    if (_initialTapDelivered || onTap == null) return;
    await ensurePluginReady();
    final launch = await plugin.getNotificationAppLaunchDetails();
    if (_initialTapDelivered) return;
    _initialTapDelivered = true;
    final payload = launch?.notificationResponse?.payload;
    if (launch?.didNotificationLaunchApp == true &&
        payload != null &&
        payload.isNotEmpty) {
      onTap?.call(payload);
    }
  }

  Future<void> showRemote(
      {required int id,
      required String title,
      required String body,
      required bool safety,
      bool schedule = false,
      required String payload}) async {
    await ensurePluginReady();
    final (channelId, channelName) = schedule
        ? ('schedule', 'notif_channel_schedule_name')
        : safety
            ? ('vivanaut_safety', 'push_channel_safety_name')
            : ('vivanaut_default', 'push_channel_default_name');
    final high = safety || schedule;
    await plugin.show(
      id: id,
      title: title,
      body: body,
      payload: payload,
      notificationDetails: NotificationDetails(
          android: AndroidNotificationDetails(
        channelId,
        channelName.tr(),
        importance: high ? Importance.high : Importance.defaultImportance,
        priority: high ? Priority.high : Priority.defaultPriority,
      )),
    );
  }

  /// 거부돼도 던지지 않는다 — 예약 자체는 걸어두고, OS가 표시만 막는다.
  /// 사용자가 나중에 설정에서 허용하면 그때부터 울린다.
  Future<void> requestPermission() async {
    await plugin
        .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin>()
        ?.requestNotificationsPermission();
    await plugin
        .resolvePlatformSpecificImplementation<
            IOSFlutterLocalNotificationsPlugin>()
        ?.requestPermissions(alert: true, sound: true);
  }

  /// 사육장 알림 프리팝업을 이미 거쳤으면 OS 권한 창을 다시 띄우지 않는다 —
  /// 프리팝업에서 '받지 않기'를 고른 뒤에도 예약 화면·팬 타이머가 OS 창을
  /// 바로 띄웠다(2026-09-25 점검). 허용했다면 이미 권한이 있다. 아직 안
  /// 물은 사용자(프리팝업 전 등록)는 예전처럼 묻는다.
  /// 물었는지는 프리팝업과 같은 저장소([PushPreferences])로 본다 — 키 규칙을
  /// 여기서 따로 적으면 한쪽만 바뀌었을 때 조용히 어긋난다.
  Future<void> requestPermissionUnlessPrompted(
      {PushPreferences? preferences}) async {
    final prefs = preferences ?? HivePushPreferences();
    if (prefs.promptAsked(PushTopic.device.name)) return;
    await requestPermission();
  }

  /// SCHEDULE_EXACT_ALARM은 Android 14+에서 기본 거부다. 설정 화면으로
  /// 내모는 대신 inexact로 물러선다 — 몇 분 늦은 알림이 설정 강요보다 낫다.
  Future<AndroidScheduleMode> scheduleMode() async {
    final android = plugin.resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin>();
    final canExact = await android?.canScheduleExactNotifications() ?? false;
    return canExact
        ? AndroidScheduleMode.exactAllowWhileIdle
        : AndroidScheduleMode.inexactAllowWhileIdle;
  }
}
