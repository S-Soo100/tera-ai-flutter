// UX-06 (2026-10-01): 휴대폰 글자 크기 설정이 앱에 반영된다(AppTextScaler =
// 1.0(Figma) × 시스템, 최대 2.0). 주요 화면을 시스템 배율 1.0·1.3·최대(2.0 상한)로
// 그려 넘침(RenderFlex overflow 등)이 없는지 본다. 393×852·Pretendard 기준.
import 'dart:convert';
import 'dart:io';

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:vivanaut/features/my_cage/presentation/camera_live_fullscreen_screen.dart';
import 'package:vivanaut/features/my_cage/presentation/sys_health_controllers.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vivanaut/core/config/feature_flags.dart';
import 'package:vivanaut/core/theme/app_text_scaler.dart';
import 'package:vivanaut/core/theme/app_theme.dart';
import 'package:vivanaut/features/auth/data/login_prefs_repository.dart';
import 'package:vivanaut/features/auth/presentation/email_verification_screen.dart';
import 'package:vivanaut/features/auth/presentation/login_screen.dart';
import 'package:vivanaut/features/auth/presentation/password_reset_screen.dart';
import 'package:vivanaut/features/auth/presentation/signup_screen.dart';
import 'package:vivanaut/features/community/presentation/clip_select_screen.dart';
import 'package:vivanaut/features/community/presentation/compose_screen.dart';
import 'package:vivanaut/features/home/domain/env_realtime_values.dart';
import 'package:vivanaut/features/home/domain/home_card.dart';
import 'package:vivanaut/features/home/domain/schedule.dart';
import 'package:vivanaut/features/home/domain/schedule_batch.dart';
import 'package:vivanaut/features/home/domain/schedule_device.dart';
import 'package:vivanaut/features/home/domain/schedule_last_run.dart';
import 'package:vivanaut/features/home/presentation/home_card_providers.dart';
import 'package:vivanaut/features/home/presentation/home_order_screen.dart';
import 'package:vivanaut/features/home/presentation/home_set_providers.dart';
import 'package:vivanaut/features/home/presentation/integrated_schedule_screen.dart';
import 'package:vivanaut/features/home/presentation/schedule_target_screen.dart';
import 'package:vivanaut/features/home/presentation/widgets/control/control_parts.dart';
import 'package:vivanaut/features/home/presentation/widgets/control/control_schedule_tab.dart';
import 'package:vivanaut/features/home/presentation/widgets/control/control_sheet.dart';
import 'package:vivanaut/features/home/presentation/widgets/control/control_stepper.dart';
import 'package:vivanaut/features/home/presentation/widgets/control_feedback.dart';
import 'package:vivanaut/features/home/presentation/widgets/control/device_picker_page.dart';
import 'package:vivanaut/features/home/presentation/widgets/control/schedule_group_card.dart';
import 'package:vivanaut/features/home/presentation/widgets/device_control_sheet.dart';
import 'package:vivanaut/features/home/presentation/widgets/device_sheet_parts.dart';
import 'package:vivanaut/features/home/presentation/widgets/home_card_view.dart';
import 'package:vivanaut/features/home/presentation/widgets/schedule_editor_sheet.dart';
import 'package:vivanaut/features/my_cage/domain/actuator_state.dart';
import 'package:vivanaut/features/my_cage/data/camera_exceptions.dart';
import 'package:vivanaut/features/my_cage/domain/favorite_clip.dart';
import 'package:vivanaut/features/my_cage/presentation/my_cage_providers.dart';
import 'package:vivanaut/features/my_pets/presentation/my_cre_activity_screen.dart';
import 'package:vivanaut/features/my_pets/presentation/my_pets_providers.dart';
import 'package:vivanaut/features/profile/presentation/password_change_screen.dart';
import 'package:vivanaut/shared/widgets/offline_banner.dart';
import 'package:vivanaut/shared/widgets/viva_modal.dart';
import 'package:vivanaut/features/app_update/data/app_release_policy_repository.dart';
import 'package:vivanaut/features/app_update/data/update_dismissal_store.dart';
import 'package:vivanaut/features/app_update/domain/update_policy.dart';
import 'package:vivanaut/features/app_update/presentation/app_update_providers.dart';
import 'package:vivanaut/features/app_update/presentation/update_required_screen.dart';

import 'package:vivanaut/core/router/tab_branches.dart';
import 'package:vivanaut/features/auth/presentation/auth_providers.dart';
import 'package:vivanaut/features/home/domain/enclosure_set.dart';
import 'package:vivanaut/features/home/domain/running_timer.dart';
import 'package:vivanaut/features/home/presentation/home_control_providers.dart';
import 'package:vivanaut/features/home/presentation/home_screen.dart';
import 'package:vivanaut/features/home/presentation/env_detail_providers.dart';
import 'package:vivanaut/features/home/presentation/widgets/running_timer_chip.dart';
import 'package:vivanaut/features/my_cage/domain/device.dart';
import 'package:vivanaut/features/my_cage/domain/enclosure.dart';
import 'package:vivanaut/features/my_cage/domain/telemetry_reading.dart';
import 'package:vivanaut/features/my_cage/domain/live_limit.dart';
import 'package:vivanaut/features/my_cage/presentation/widgets/link_confirm_screen.dart';
import 'package:vivanaut/features/my_cage/presentation/widgets/live_control_rows.dart';
import 'package:vivanaut/features/my_cage/domain/terra_camera.dart';
import 'package:vivanaut/features/my_cage/presentation/supabase_module_providers.dart';
import 'package:vivanaut/features/my_cage/presentation/webrtc_live_controller.dart';
import 'package:vivanaut/features/my_cage/presentation/widgets/webrtc_live_view.dart';
import 'package:vivanaut/shared/domain/env_extremes.dart';
import 'package:vivanaut/shared/widgets/figma_icon.dart';
import 'package:vivanaut/shared/widgets/glass_dock.dart';

import 'package:vivanaut/features/home/presentation/env_detail_screen.dart';
import 'package:vivanaut/features/home/presentation/env_range_setting_screen.dart';
import 'package:vivanaut/features/home/presentation/temp_humid_setting_screen.dart';
import 'package:vivanaut/features/home/presentation/temp_offset_screen.dart';
import 'package:vivanaut/features/home/domain/env_report.dart';
import 'package:vivanaut/features/home/presentation/widgets/env_report_cards.dart';
import 'package:vivanaut/shared/domain/week_range.dart';
import 'package:vivanaut/features/home/presentation/widgets/env_alert_card.dart';
import 'package:vivanaut/features/home/presentation/widgets/env_range_bar.dart';
import 'package:vivanaut/features/profile/data/notification_preferences_repository.dart';
import 'package:vivanaut/features/profile/presentation/notification_settings_screen.dart';
import 'package:vivanaut/shared/widgets/viva_stepper.dart';

import 'package:vivanaut/features/my_cage/domain/lcd_screen_state.dart';
import 'package:vivanaut/features/my_cage/presentation/lcd_photo_crop_screen.dart';
import 'package:vivanaut/features/my_cage/presentation/lcd_quiet_time_screen.dart';
import 'package:vivanaut/features/my_cage/presentation/lcd_saver_screen.dart';
import 'package:vivanaut/features/my_cage/presentation/lcd_settings_screen.dart';

import 'package:vivanaut/features/my_cage/domain/device_add_flow.dart';
import 'package:vivanaut/features/my_cage/presentation/device_add_flow_controller.dart';
import 'package:vivanaut/features/my_cage/presentation/device_add_flow_screen.dart';
import 'package:vivanaut/features/my_cage/data/redesign_group_repository.dart';
import 'package:vivanaut/features/my_cage/domain/redesign_management.dart';
import 'package:vivanaut/features/my_cage/presentation/device_detail_screen.dart';
import 'package:vivanaut/features/my_cage/presentation/device_management_controller.dart';
import 'package:vivanaut/features/my_cage/presentation/pairing_pet_selection_screen.dart';
import 'package:vivanaut/features/my_pets/data/pet_repository.dart';
import 'package:vivanaut/features/my_pets/domain/pet.dart';
import 'package:vivanaut/features/my_pets/domain/pet_form_state.dart';
import 'package:vivanaut/features/my_pets/presentation/widgets/pet_form_screen.dart';

import 'package:go_router/go_router.dart';
import 'package:vivanaut/features/demo/domain/demo_media.dart';
import 'package:vivanaut/features/demo/presentation/demo_clip_collection_screen.dart';
import 'package:vivanaut/features/demo/presentation/demo_env_detail_screen.dart';
import 'package:vivanaut/features/demo/presentation/demo_home_tab.dart';
import 'package:vivanaut/features/demo/presentation/demo_shell.dart';
import 'package:vivanaut/features/demo/presentation/widgets/demo_control_grid.dart';
import 'package:vivanaut/features/demo/presentation/widgets/demo_control_sheet.dart';
import 'package:vivanaut/features/demo/presentation/widgets/demo_env_summary_card.dart';
import 'package:vivanaut/features/demo/presentation/widgets/demo_post_card.dart';
import 'package:vivanaut/features/home/presentation/widgets/env_day_chart.dart';
import 'package:vivanaut/features/home/presentation/widgets/week_range_chart.dart';

import '../features/home/control/bulk_sheet_fixtures.dart';
import '../features/home/control/schedule_sheet_fixtures.dart'
    show ScheduleWorld;
import '../features/home/control_sheet_fixtures.dart';
import '../features/home/card_home_fixtures.dart'
    show CardHome, pumpCardHome, waitFor;
import '../features/home/home_card_fixtures.dart' show FixedOrder, cardCamera;
import '../features/home/schedule_fixtures.dart';
import '../features/my_cage/device_add_flow_screen_test.dart' show Controller;
import '../features/my_cage/network_manage_screen_fixtures.dart';
import '../features/my_cage/lcd_fixtures.dart';
import '../features/demo/support/tap_all.dart'
    show buildDemoTestRouter, tapDemoDock;
import '../features/home/env_v4_screen_fixtures.dart';
import '../helpers/inert_live_controller.dart';
import '../helpers/fake_lcd_name_sync.dart';

class _Strings extends AssetLoader {
  const _Strings();
  @override
  Future<Map<String, dynamic>> load(String p, Locale l) async =>
      jsonDecode(File('assets/l10n/ko.json').readAsStringSync())
          as Map<String, dynamic>;
}

class _UpdatePolicyRepo implements AppReleasePolicyRepository {
  @override
  Future<UpdatePolicy?> fetch(String platform) async => const UpdatePolicy(
      minBuild: 530,
      latestBuild: 530,
      latestVersion: '0.181.0',
      storeUrl:
          'https://play.google.com/store/apps/details?id=com.vivanaut.app');
}

class _NoDismissals implements UpdateDismissalStore {
  @override
  int? load() => null;
  @override
  Future<void> save(int build) async {}
}

class _Prefs implements LoginPrefsRepository {
  @override
  String? lastEmail = 'vivanaut@gmail.com';
  @override
  bool autoLogin = true;
  @override
  Future<void> save({required String email, required bool autoLogin}) async {}
}

final _draft = ComposeDraft(FavoriteClip(
    clipId: 'c1',
    cameraId: 'cam',
    startedAt: DateTime(2026, 9, 30),
    durationSec: 12,
    filePath: '',
    sizeBytes: 0,
    favoritedAt: DateTime(2026, 9, 30),
    ownerId: 'u'));

class _NoPets extends PetRepository {
  @override
  Future<void> clearPets() async {}
  @override
  List<Pet> getAllPets() => [];
}

/// 연결 화면은 내용이 넘치면 스크롤한다 — 끝까지 내렸을 때 [last]가 버튼 영역
/// 뒤에 가리지 않아야 한다.
Future<void> _expectAboveFooter(
    WidgetTester tester, Finder last, Finder footer) async {
  // 버튼 영역은 스크롤되지 않으니 맨 위쪽을 잡아 끈다.
  await tester.dragFrom(
      Offset(tester.view.physicalSize.width / 2, 90), const Offset(0, -3000));
  await tester.pumpAndSettle();
  expect(tester.getRect(last).bottom,
      lessThanOrEqualTo(tester.getRect(footer).top));
}

/// Figma 화면 크기.
const _figmaSize = Size(393, 852);

/// 지원하는 가장 작은 화면.
const _smallSize = Size(320, 640);

Future<void> _pump(WidgetTester tester, double system, Widget home,
    {List<Override> overrides = const [],
    bool settle = true,
    Size size = _figmaSize}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(ProviderScope(
      overrides: overrides,
      child: EasyLocalization(
          supportedLocales: const [Locale('ko')],
          startLocale: const Locale('ko'),
          path: 'assets/l10n',
          assetLoader: const _Strings(),
          child: Builder(
              builder: (c) => MaterialApp(
                  theme: AppTheme.light,
                  locale: c.locale,
                  supportedLocales: c.supportedLocales,
                  localizationsDelegates: c.localizationDelegates,
                  // lib/app.dart와 같은 조립 — 시스템 배율에 앱 기준(1.0)을 곱한다.
                  builder: (context, child) => MediaQuery(
                      data: MediaQuery.of(context).copyWith(
                          padding: const EdgeInsets.only(top: 62, bottom: 34),
                          textScaler: AppTextScaler(TextScaler.linear(system))),
                      child: child!),
                  home: home)))));
  if (settle) {
    await tester.pumpAndSettle();
  } else {
    // 끝나지 않는 반짝임(불러오는 중) — 몇 프레임만 흘린다.
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }
}

/// 둘러보기(데모) 시각 고정 — test/features/demo/demo_home_test.dart와 같다.
final _demoNow = DateTime(2026, 12, 17, 15, 10);

/// 둘러보기를 실제 데모 라우트([buildDemoTestRouter] → `buildDemoRoute()`)로
/// [location]에서 띄운다. 조립·배율·인셋은 [_pump]와 같다.
Future<void> _pumpDemo(WidgetTester tester, double system, String location,
    {bool integrated = false, Size size = _figmaSize}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final GoRouter router = buildDemoTestRouter(initialLocation: location);
  addTearDown(router.dispose);
  await tester.pumpWidget(ProviderScope(
      overrides: [
        demoClockProvider.overrideWithValue(() => _demoNow),
        integratedControlProvider.overrideWithValue(integrated),
      ],
      child: EasyLocalization(
          supportedLocales: const [Locale('ko')],
          startLocale: const Locale('ko'),
          path: 'assets/l10n',
          assetLoader: const _Strings(),
          child: Builder(
              builder: (c) => MaterialApp.router(
                  theme: AppTheme.light,
                  locale: c.locale,
                  supportedLocales: c.supportedLocales,
                  localizationsDelegates: c.localizationDelegates,
                  builder: (context, child) => MediaQuery(
                      data: MediaQuery.of(context).copyWith(
                          padding: const EdgeInsets.only(top: 62, bottom: 34),
                          textScaler: AppTextScaler(TextScaler.linear(system))),
                      child: child!),
                  routerConfig: router)))));
  await tester.pumpAndSettle();
}

/// 보이는(onstage) 세로 스크롤을 끝까지 조금씩 내린다 — 지연 목록의 항목도
/// 모두 한 번씩 그려진다.
Future<void> _scrollDemoToEnd(WidgetTester tester) async {
  final scrollable = find
      .byWidgetPredicate((w) =>
          w is Scrollable &&
          axisDirectionToAxis(w.axisDirection) == Axis.vertical)
      .first;
  for (var i = 0; i < 30; i++) {
    final position = tester.state<ScrollableState>(scrollable).position;
    if (position.pixels >= position.maxScrollExtent) return;
    await tester.drag(scrollable, const Offset(0, -300));
    await tester.pumpAndSettle();
  }
  fail('스크롤 끝에 닿지 못했다');
}

void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await EasyLocalization.ensureInitialized();
    final fonts = FontLoader('Pretendard');
    for (final w in ['Regular', 'Medium', 'SemiBold', 'Bold']) {
      fonts.addFont(rootBundle.load('assets/fonts/Pretendard-$w.otf'));
    }
    await fonts.load();
  });

  test('배율 = 1.0(Figma) × 시스템, 최대 2.0', () {
    expect(
        const AppTextScaler(TextScaler.noScaling).scale(10), closeTo(10, 1e-9));
    expect(const AppTextScaler(TextScaler.linear(1.3)).scale(10),
        closeTo(13, 1e-9));
    expect(const AppTextScaler(TextScaler.linear(3)).scale(10), 20);
  });

  // 시스템 1.0(=Figma 그대로), 1.3, 2.0(=상한).
  for (final system in [1.0, 1.3, 2.0]) {
    group('시스템 글자 $system배', () {
      testWidgets('홈 — 라이브·온습도·제어 타일·탭바', (tester) async {
        final sets = [
          EnclosureSet(
              enclosure: Enclosure(
                  id: 'g', name: '사육 환경 1', createdAt: DateTime.utc(2026)),
              device: const Device(
                  id: 'd',
                  ownerId: 'u',
                  enclosureId: 'g',
                  name: '사육장 1',
                  hardwareId: 'viva-iot-0001',
                  isOnline: true,
                  lastSeenAt: null),
              camera: TerraCamera(
                  id: 'c',
                  cameraId: 'p4cam',
                  name: '카메라 1',
                  isOnline: true,
                  enclosureId: 'g',
                  createdAt: DateTime.utc(2026)),
              pet: null)
        ];
        await _pump(
            tester,
            system,
            Scaffold(
                extendBody: true,
                body: const HomeScreen(),
                bottomNavigationBar: GlassDock(items: [
                  for (var i = 0; i < 4; i++)
                    GlassDockItem(
                        iconAsset: kHomeTabIconAssets[i],
                        label: kHomeTabLabelKeys[i].tr())
                ], currentIndex: 0, onSelected: (_) {})),
            overrides: [
              currentUserProvider.overrideWithValue(null),
              homeDeviceSetsProvider.overrideWith((ref) async => sets),
              currentDeviceIdProvider.overrideWith((ref) async => 'd'),
              moduleOnlineProvider('d').overrideWithValue(true),
              telemetryStreamProvider.overrideWith((ref, id) => Stream.value(
                  TelemetryReading(
                      deviceId: id,
                      tA: 32,
                      hA: 60,
                      aOk: true,
                      tB: null,
                      hB: null,
                      bOk: false,
                      relay: ActuatorState.off,
                      fan: ActuatorState.on,
                      fan2: ActuatorState.on,
                      led: ActuatorState.on,
                      ledBrightness: 50,
                      heaterState: ActuatorState.off,
                      heaterLocked: false,
                      ts: DateTime.now()))),
              homeTodayExtremesProvider.overrideWith((ref) async =>
                  const EnvExtremes(
                      tempMin: 27, tempMax: 36, humidMin: 27, humidMax: 70)),
              runningTimersProvider
                  .overrideWith((ref) async => const <RunningTimer>[]),
              webrtcLiveControllerProvider
                  .overrideWith((ref, id) => InertLiveController(ref, id)),
            ]);
        await tester.runAsync(() async {
          await Future<void>.delayed(const Duration(milliseconds: 100));
        });
        await tester.pumpAndSettle();
        await tester.drag(
            find.byType(SingleChildScrollView).first, const Offset(0, -400));
        await tester.pumpAndSettle();
      });

      testWidgets('로그인', (tester) async {
        await _pump(tester, system, const LoginScreen(),
            overrides: [loginPrefsProvider.overrideWithValue(_Prefs())]);
        expect(find.byKey(const ValueKey('login-submit')), findsOneWidget);
        expect(find.byKey(const ValueKey('login-forgot-password')),
            findsOneWidget);
      });

      testWidgets('회원가입', (tester) async {
        await _pump(tester, system, const SignupScreen());
      });

      testWidgets('이메일 인증', (tester) async {
        await _pump(
            tester, system, const EmailVerificationScreen(email: 'a@b.co'));
      });

      testWidgets('비밀번호 재설정', (tester) async {
        await _pump(
            tester, system, const PasswordResetScreen(initialEmail: 'a@b.co'));
      });

      testWidgets('비밀번호 변경', (tester) async {
        await _pump(tester, system, const PasswordChangeScreen());
      });

      testWidgets('강제 업데이트 — 버전·한 줄 안내', (tester) async {
        final update = AppUpdateNotifier(
            repository: _UpdatePolicyRepo(),
            dismissals: _NoDismissals(),
            readBuildInfo: () async => const AppBuildInfo(
                packageName: kUpdateTargetPackage,
                buildNumber: '1',
                platform: TargetPlatform.android));
        await update.check();
        await _pump(tester, system, const UpdateRequiredScreen(), overrides: [
          appUpdateProvider.overrideWith((ref) => update),
          updateNoticeProvider.overrideWith((ref) => 'app_update_store_failed'),
        ]);
        expect(find.byKey(UpdateRequiredScreen.noticeKey), findsOneWidget);
        expect(find.byKey(UpdateRequiredScreen.recheckKey), findsOneWidget);
      });

      testWidgets('마이크레 — 개체 없음·조회 실패', (tester) async {
        for (final load in [PetListLoad.ready, PetListLoad.failed]) {
          await _pump(
              tester,
              system,
              MyCreActivityScreen(
                header: const SizedBox(height: 56),
                userId: null,
                pet: null,
                petLoad: load,
                hasCameraConnection: false,
                assignments: const [],
                onAddPet: () {},
              ));
        }
      });

      testWidgets('글쓰기', (tester) async {
        await _pump(tester, system, ComposeScreen(draft: _draft), overrides: [
          enclosureSetsProvider.overrideWith((ref) async => const []),
          motionThumbnailProvider.overrideWith((ref, id) async => null),
        ]);
      });

      testWidgets('환기팬 제어 시트', (tester) async {
        await _pump(
            tester,
            system,
            const Scaffold(
                body: Align(
                    alignment: Alignment.bottomCenter,
                    child: DeviceControlSheet(
                        deviceId: kTestDeviceId,
                        device: ScheduleDevice.fan,
                        initialTab: DeviceControlTab.immediate))),
            overrides: controlOverrides(
                sent: [], telemetry: reading(fan: ActuatorState.off)));
      });

      // 자동 환기·분무 토글(계획 2026-11-05 Task 4, 출시 스위치 켠 화면) —
      // 설명 두 줄이 1.3배·상한에서 넘치지 않는다(Review Focus 4).
      for (final device in [ScheduleDevice.fan, ScheduleDevice.mist]) {
        testWidgets('${device.name} 제어 시트 · 자동 토글', (tester) async {
          await _pump(
              tester,
              system,
              Scaffold(
                  body: Align(
                      alignment: Alignment.bottomCenter,
                      child: DeviceControlSheet(
                          deviceId: kTestDeviceId,
                          device: device,
                          initialTab: DeviceControlTab.immediate))),
              overrides: controlOverrides(
                  sent: [],
                  telemetry: reading(fan: ActuatorState.off),
                  autoEnvReleased: true));
          expect(
              find.byKey(device == ScheduleDevice.fan
                  ? DeviceControlSheet.autoVentKey
                  : DeviceControlSheet.autoMistKey),
              findsOneWidget);
        });
      }

      _integratedControlTests(system, _figmaSize);

      testWidgets('확인 모달·오프라인 안내', (tester) async {
        await _pump(
            tester,
            system,
            Scaffold(
                body: Stack(children: [
              Builder(
                  builder: (c) => Center(
                      child: TextButton(
                          onPressed: () => showVivaModal(c,
                              message: '작성 중인 글이 있어요',
                              detail: '나가면 입력한 내용이 사라져요.',
                              cancelLabel: '계속 작성',
                              confirmLabel: '나가기'),
                          child: const Text('open')))),
              Positioned(
                  left: 0,
                  right: 0,
                  top: 0,
                  child: OfflineBanner(onRetry: () {})),
            ])));
        await tester.tap(find.text('open'));
        await tester.pumpAndSettle();
        expect(find.text('나가기'), findsOneWidget);
      });

      // v4 온습도 설정 묶음(Figma 1635:6166) — 온습도 설정(보정 켜짐 −2, S06).
      testWidgets('온습도 설정', (tester) async {
        await _pump(tester, system,
            const TempHumidSettingScreen(deviceId: kEnvV4DeviceId),
            overrides: envV4SettingOverrides());
        expect(
            find.byKey(TempHumidSettingScreen.offsetValueKey), findsOneWidget);
        await tester.drag(
            find.byType(SingleChildScrollView).first, const Offset(0, -600));
        await tester.pumpAndSettle();
      });

      // 보정값 설정(S16) — 저장값 빼기 2.0.
      testWidgets('보정값 설정', (tester) async {
        await _pump(
            tester, system, const TempOffsetScreen(deviceId: kEnvV4DeviceId),
            overrides: envV4OffsetOverrides());
        expect(find.byKey(TempOffsetScreen.sliderKey), findsOneWidget);
        await tester.drag(
            find.byType(SingleChildScrollView).first, const Offset(0, -600));
        await tester.pumpAndSettle();
      });

      // 적정 온도·습도 — 바꾼 뒤(S10: 저장 + 변경 사항 취소)까지.
      for (final kind in EnvRangeKind.values) {
        testWidgets('적정 범위 설정 ${kind.name}', (tester) async {
          await _pump(tester, system,
              EnvRangeSettingScreen(deviceId: kEnvV4DeviceId, kind: kind),
              overrides: envV4SettingOverrides());
          await tester.tap(find.descendant(
              of: find.byKey(EnvRangeSettingScreen.minStepperKey),
              matching: find.byKey(VivaStepper.decreaseKey)));
          await tester.pumpAndSettle();
          expect(find.byKey(EnvRangeSettingScreen.discardKey), findsOneWidget);
          await tester.drag(
              find.byType(SingleChildScrollView).first, const Offset(0, -600));
          await tester.pumpAndSettle();
        });
      }

      // 온습도 상세 — 범위 바 2줄 + 실시간 이탈 카드 2줄(A10).
      testWidgets('온습도 상세 — 범위 바·이탈 카드', (tester) async {
        await _pump(tester, system, const EnvDetailScreen(),
            overrides: envV4DetailOverrides());
        expect(find.byKey(EnvRangeBar.trackKey), findsNWidgets(2));
        await tester.scrollUntilVisible(find.byKey(EnvAlertCard.cardKey), 200,
            scrollable: find.byType(Scrollable).first);
        await tester.pumpAndSettle();
      });

      // 그래프 안내 팝업(Figma 2668:27862).
      testWidgets('온습도 상세 — 그래프 안내', (tester) async {
        await _pump(tester, system, const EnvDetailScreen(),
            overrides: envV4DetailOverrides());
        await tester.tap(find.byKey(EnvDetailScreen.infoKey));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('viva_modal_detail')), findsOneWidget);
        await tester.tap(find.byKey(const Key('viva_modal_confirm')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('viva_modal_surface')), findsNothing);
      });

      // 실시간 카드 세 줄 — 온도·습도·습기 사이클(A26·A36, 설명 두 줄).
      testWidgets('온습도 상세 — 이탈 카드 세 줄', (tester) async {
        await _pump(tester, system, const EnvDetailScreen(),
            overrides: envV4DetailOverrides(alerts: envV4CycleAlerts));
        await tester.scrollUntilVisible(find.byKey(EnvAlertCard.cardKey), 200,
            scrollable: find.byType(Scrollable).first);
        await tester.pumpAndSettle();
        await tester.drag(find.byType(Scrollable).first, const Offset(0, -400));
        await tester.pumpAndSettle();
      });

      // 지난 날 일일 분석 — 구간 캡션 + 온도 2줄·습도 1줄 카드(A14·A15).
      testWidgets('온습도 상세 — 지난 날 일일 분석', (tester) async {
        final yesterday = DateTime.now().subtract(const Duration(days: 1));
        await _pump(tester, system, const EnvDetailScreen(),
            overrides: envV4DetailOverrides(
                reports: FakeEnvReportRepository(
                    daily: envV4DailyReport(yesterday))));
        await tester.tap(find.byKey(EnvDetailScreen.dayPrevKey));
        await tester.pumpAndSettle();
        await tester.scrollUntilVisible(
            find.byKey(EnvDetailScreen.dailyReportCaptionKey), 200,
            scrollable: find.byType(Scrollable).first);
        await tester.pumpAndSettle();
        final d = DateTime(yesterday.year, yesterday.month, yesterday.day);
        final n = DateTime(d.year, d.month, d.day + 1);
        expect(
            find.text(
                '${d.month}/${d.day} 08:00 ~ ${n.month}/${n.day} 08:00 분석'),
            findsOneWidget);
        await tester.scrollUntilVisible(
            find.byKey(EnvDailyReportCard.cardKey), 200,
            scrollable: find.byType(Scrollable).first);
        await tester.pumpAndSettle();
      });

      // 지난주 주간 분석 — 온도 카드 + 습도 안내·카드(A19·A20).
      testWidgets('온습도 상세 — 지난주 주간 분석', (tester) async {
        final monday = WeekRange.containing(DateTime.now()).previous.monday;
        await _pump(tester, system, const EnvDetailScreen(),
            overrides: envV4DetailOverrides(
                reports: FakeEnvReportRepository(
                    weekly: envV4WeeklyReport(monday))));
        await tester.tap(find.byKey(EnvDetailScreen.segmentWeeklyKey));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(EnvDetailScreen.weekPrevKey));
        await tester.pumpAndSettle();
        await tester.scrollUntilVisible(
            find.byKey(EnvWeeklyReportSection.cardKey(EnvReportElement.humid)),
            200,
            scrollable: find.byType(Scrollable).first);
        await tester.pumpAndSettle();
      });

      // 알림 설정 — 온습도 이탈 알림 이동 행(S39).
      testWidgets('알림 설정', (tester) async {
        await _pump(tester, system, const NotificationSettingsScreen(),
            overrides: [
              currentDeviceIdProvider.overrideWith((ref) async => 'd1'),
              notificationPreferencesRepositoryProvider
                  .overrideWithValue(_MemNotifPrefs()),
            ]);
        expect(
            find.byKey(NotificationSettingsScreen.envAlertKey), findsOneWidget);
      });

      // 모듈 화면 설정(Figma 1659:5964) — 글자가 가장 많은 상태: 예약 켜짐 +
      // 예약 시간 안 안내 + 오프라인 안내 + 긴 문구. 구 펌웨어는 업데이트 안내.
      for (final support in [LcdSupport.supported, LcdSupport.needsUpdate]) {
        testWidgets('모듈 화면 설정 ${support.name}', (tester) async {
          final rows = CommandRows();
          addTearDown(rows.close);
          await _pump(
              tester, system, const LcdSettingsScreen(deviceId: kLcdDevice),
              overrides: lcdOverrides(
                  repo: FakeLcdRepo(),
                  rows: rows,
                  link: Stream.value(lcdLink(
                      support: support,
                      quiet: LcdQuietWindow.defaults,
                      imageKey: 'k1')),
                  online: false,
                  now: DateTime.utc(2026, 11, 3, 14),
                  devices: const [
                    Device(
                        id: kLcdDevice,
                        ownerId: 'u1',
                        enclosureId: null,
                        name: '사육장 1',
                        hardwareId: '일이삼사오육칠팔구십일이삼사오육칠팔구십',
                        isOnline: false,
                        lastSeenAt: null),
                  ]));
          expect(find.byKey(LcdSettingsScreen.quietNoteKey), findsOneWidget);
          await tester.drag(
              find.byType(SingleChildScrollView).first, const Offset(0, -600));
          await tester.pumpAndSettle();
        });
      }

      // 화면 꺼짐 시간(Figma 1659:6267) — 오프라인 안내까지.
      testWidgets('화면 꺼짐 시간', (tester) async {
        final rows = CommandRows();
        addTearDown(rows.close);
        await _pump(
            tester, system, const LcdQuietTimeScreen(deviceId: kLcdDevice),
            overrides: lcdOverrides(
                repo: FakeLcdRepo(),
                rows: rows,
                link: Stream.value(lcdLink(quiet: LcdQuietWindow.defaults)),
                online: false,
                now: DateTime.utc(2026, 11, 3, 3)));
        expect(find.byKey(LcdQuietTimeScreen.doneKey), findsOneWidget);
        expect(find.byKey(LcdQuietTimeScreen.offlineNoteKey), findsOneWidget);
        await tester.drag(
            find.byType(SingleChildScrollView).first, const Offset(0, -600));
        await tester.pumpAndSettle();
      });

      // 순환 사진 설정(Figma 1659:6396 / 1660:6700) — 글자가 가장 많은
      // 상태: 사진 없음(사진 먼저 안내) + 오프라인 안내 + 칸 밖 값("1분 30초").
      // 사진 있음은 연필·미리보기 자리까지.
      for (final imageKey in [null, 'k1']) {
        testWidgets('순환 사진 설정 ${imageKey ?? '사진 없음'}', (tester) async {
          final rows = CommandRows();
          addTearDown(rows.close);
          await _pump(
              tester, system, const LcdSaverScreen(deviceId: kLcdDevice),
              overrides: lcdOverrides(
                  repo: FakeLcdRepo(),
                  rows: rows,
                  link: Stream.value(lcdLink(
                      imageKey: imageKey,
                      saver: LcdSaverSettings.defaults
                          .copyWith(enabled: true, imageSec: 90))),
                  online: false));
          expect(find.byKey(LcdSaverScreen.doneKey), findsOneWidget);
          expect(find.byKey(LcdSaverScreen.offlineNoteKey), findsOneWidget);
          await tester.drag(
              find.byType(SingleChildScrollView).first, const Offset(0, -600));
          await tester.pumpAndSettle();
        });
      }

      // 사진 자르기(Figma 밖 — 공통 헤더·CTA만). 사진은 isolate에서 읽으니
      // 불러오는 중(반짝임) 모양으로 본다.
      testWidgets('사진 자르기', (tester) async {
        await _pump(
            tester,
            system,
            LcdPhotoCropScreen(
                source: img.encodeJpg(img.Image(width: 50, height: 40))),
            settle: false);
        expect(find.text('사진 자르기'), findsOneWidget);
        expect(find.byKey(LcdPhotoCropScreen.doneKey), findsOneWidget);
      });

      // 네트워크 관리(Figma 1913:6570·7778) — 목록(이름·hw_id / Wi-Fi 이름·dBm·
      // 연결 없음), 완료 화면, 기기별 결과 8갈래 중 넷.
      for (final (name, state) in [
        (
          '목록',
          nmScan(selected: {
            nmCamera.physicalId: nmCamera,
            nmDevice.physicalId: nmDevice
          })
        ),
        (
          '완료',
          nmResults({
            nmCamera.physicalId:
                nmUpdated(nmCamera, 'c4', CameraReconnect.online),
          })
        ),
        ('결과', nmMixedResults()),
      ]) {
        testWidgets('네트워크 관리 — $name', (tester) async {
          await _pump(
              tester,
              system,
              const DeviceAddFlowScreen(
                  flowKey: 'nm', networkManage: NetworkManageRequest()),
              overrides: [
                deviceAddAccountProvider.overrideWithValue('a'),
                deviceWifiNameStoreProvider.overrideWithValue(NmWifiNames()),
                deviceAddFlowProvider('nm')
                    .overrideWith((ref) => Controller(state)),
              ]);
          expect(
              find.text(switch (name) {
                '완료' => '네트워크 연결 완료',
                _ => '네트워크 관리',
              }),
              findsOneWidget);
        });
      }

      // 기기·도마뱀 연결(2026-12-24, Figma 섹션 2619:23089).
      for (final (size, count) in [
        (_figmaSize, 1),
        (_figmaSize, 3),
        (_smallSize, 1),
        (_smallSize, 3),
      ]) {
        testWidgets('기기→도마뱀 고르기 $count마리 · ${size.width}', (tester) async {
          final now = DateTime(2026, 12, 24);
          await _pump(tester, system,
              const PairingPetSelectionScreen(groupId: 'g'),
              size: size,
              overrides: [
                managementInventoryProvider
                    .overrideWith((ref) async => ManagementInventory(groups: [
                          const ManagementGroup(id: 'g', name: '사육 환경 1')
                        ], items: [
                          for (var i = 0; i < count; i++)
                            ManagementItem(
                                key: ManagementKey(
                                    kind: ManagementKind.pet, id: 'p$i'),
                                name: i == 0 ? '크레 이름' : '열 글자를 꽉 채움'),
                        ])),
                fakeLcdNameSyncOverride(),
                redesignGroupRepositoryProvider.overrideWith((ref) =>
                    RedesignGroupRepository(
                        loadRows: (_) async => [],
                        rpc: (_, __) async => throw const ManagementFailure(
                            'management_save_failed'))),
                pairingPetsProvider.overrideWith((ref) => [
                      for (var i = 0; i < count; i++)
                        Pet(
                            id: 'p$i',
                            name: '크레 이름',
                            speciesId: 'crested-gecko',
                            speciesName: '크레스티드 게코',
                            sex: i == 0 ? 'female' : 'unknown',
                            morph: '아잔틱 릴리 화이트',
                            weight: 21,
                            createdAt: now,
                            updatedAt: now),
                    ]),
              ]);
          final save = find.byKey(const Key('pairing_pet_save'));
          final last = find.byKey(Key('pairing_pet_p${count - 1}'));
          await _expectAboveFooter(tester, last, save);
          // 저장 실패 문구로 버튼 영역이 커져도 가리지 않는다.
          if (count > 1) {
            await tester.tap(last);
            await tester.pumpAndSettle();
          }
          await tester.tap(save);
          await tester.pumpAndSettle();
          final error = find.text('management_save_failed'.tr());
          expect(error, findsOneWidget);
          await _expectAboveFooter(tester, last, error);
          expect(tester.takeException(), isNull);
        });
      }

      for (final (name, groups) in [
        ('등록 완료', const <PetFormGroupOption>[]),
        (
          '도마뱀→기기 한 대',
          const [
            PetFormGroupOption(
                id: 'g0',
                name: '집',
                hasDevice: true,
                hasCamera: true,
                deviceName: '아주아주 긴 우리집 거실 사육장 이름')
          ]
        ),
        (
          '도마뱀→기기 여러 대',
          [
            for (var i = 0; i < 9; i++)
              PetFormGroupOption(
                  id: 'g$i',
                  name: '집 $i',
                  hasDevice: i.isEven,
                  hasCamera: i % 4 != 2,
                  deviceName: '아주아주 긴 우리집 거실 사육장 이름',
                  cameraName: '카메라 $i')
          ]
        ),
      ]) {
        testWidgets(name, (tester) async {
          await _pump(tester, system,
              PetFormScreen(groups: groups, onSave: (_, __) async {}),
              overrides: [
                petListProvider
                    .overrideWith((ref) => PetListNotifier(_NoPets(), null)),
              ]);
          final list = find.byType(Scrollable).first;
          final nameField = find.byKey(const ValueKey('pet-form-name'));
          await tester.dragUntilVisible(nameField, list, const Offset(0, -60));
          await tester.enterText(nameField, '도도');
          await tester.pumpAndSettle();
          final species = find.byKey(const ValueKey('pet-form-species'));
          await tester.dragUntilVisible(species, list, const Offset(0, -60));
          await tester.pumpAndSettle();
          await tester.tap(species);
          await tester.pumpAndSettle();
          await tester.tap(find.text('크레스티드 게코').last);
          await tester.pumpAndSettle();
          await tester.tap(find.byKey(const ValueKey('pet-form-save')));
          await tester.pumpAndSettle();
          expect(find.byType(PetFormScreen), findsNothing);
          if (groups.isEmpty) {
            expect(find.text('도마뱀 추가 완료'), findsOneWidget);
            await _expectAboveFooter(tester, find.text('이어서 기기를 추가해 주세요'),
                find.byKey(const ValueKey('pet-form-done-devices')));
          } else {
            final confirm = find.byKey(const ValueKey('pet-form-link-confirm'));
            await _expectAboveFooter(
                tester,
                groups.length == 1
                    ? find.text('통합 모듈')
                    : find.byKey(
                        ValueKey('link-confirm-row-${groups.length - 1}')),
                confirm);
          }
          expect(tester.takeException(), isNull);
        });
      }

      for (final choose in [false, true]) {
        testWidgets('작은 화면 기기 연결 — ${choose ? '여러 대' : '한 대'}',
            (tester) async {
          await _pump(
              tester,
              system,
              LinkConfirmScreen(
                  centered: true,
                  choose: choose,
                  title: 'pet_form_link_choose_title'.tr(),
                  subtitle: 'pet_form_link_subtitle'.tr(),
                  rows: [
                    for (var i = 0; i < (choose ? 6 : 1); i++)
                      LinkConfirmRow(
                          icon: FigmaIcons.homeGlyph,
                          label: '통합 모듈',
                          name: '거실 사육장 $i'),
                  ],
                  primaryKey: const Key('primary'),
                  primaryLabel: 'pet_form_link_confirm'.tr(),
                  secondaryLabel: 'pairing_pet_later'.tr(),
                  onPrimary: (_) async {}),
              size: _smallSize);
          await _expectAboveFooter(
              tester,
              find.text('거실 사육장 ${choose ? 5 : 0}'),
              find.byKey(const Key('primary')));
          expect(tester.takeException(), isNull);
        });
      }

      // 이름이 '허브…'로 잘리면 어느 기기인지 모른 채 고른다(2026-12-27 리뷰).
      for (final size in [_figmaSize, _smallSize]) {
        testWidgets('기기 고르기 이름이 잘리지 않는다 · ${size.width}', (tester) async {
          await _pump(
              tester,
              system,
              LinkConfirmScreen(
                  centered: true,
                  choose: true,
                  title: 'pet_form_link_choose_title'.tr(),
                  subtitle: 'pet_form_link_subtitle'.tr(),
                  rows: const [
                    LinkConfirmRow(
                        icon: FigmaIcons.homeGlyph,
                        label: '통합 모듈',
                        name: '허브모듈 1'),
                    LinkConfirmRow(
                        icon: FigmaIcons.homeGlyph,
                        label: '통합 모듈',
                        name: '거실 허브모듈 2'),
                  ],
                  primaryLabel: 'pet_form_link_confirm'.tr(),
                  secondaryLabel: 'pairing_pet_later'.tr(),
                  onPrimary: (_) async {}),
              size: size);
          for (final (index, name) in ['허브모듈 1', '거실 허브모듈 2'].indexed) {
            final text = find.text(name);
            expect(
                tester
                    .renderObject<RenderParagraph>(find.descendant(
                        of: text, matching: find.byType(RichText)))
                    .didExceedMaxLines,
                isFalse,
                reason: name);
            final row = tester
                .getRect(find.byKey(ValueKey('link-confirm-row-$index')));
            expect(row.height, greaterThanOrEqualTo(64));
            expect(tester.getRect(text).bottom, lessThanOrEqualTo(row.bottom));
            if (system == 1.0 && size == _figmaSize) expect(row.height, 64);
          }
          expect(tester.takeException(), isNull);
        });
      }

      testWidgets('기기 추가 완료', (tester) async {
        await _pump(tester, system, const DeviceAddFlowScreen(flowKey: 'da'),
            overrides: [
              deviceAddAccountProvider.overrideWithValue('a'),
              deviceAddFlowProvider('da')
                  .overrideWith((ref) => Controller(DeviceAddState(
                          step: DeviceAddStep.results,
                          groupId: 'g',
                          results: {
                            nmCamera.physicalId: DeviceAddResult(
                                candidate: nmCamera,
                                outcome: DeviceAddOutcome.registered,
                                registeredId: 'c1'),
                          }))),
            ]);
        expect(find.text('기기 추가 완료'), findsOneWidget);
        await _expectAboveFooter(
            tester,
            find.text('이 사육 환경에서 지낼 도마뱀을 등록해 주세요'),
            find.byKey(const Key('device_add_pet')));
        expect(tester.takeException(), isNull);
      });

      // 허브모듈 상세(2026-12-03) — '기기 정보' 줄에 태그가 '허브'(2자)에서
      // '허브모듈'(4자)로 늘었다. 아이콘 36 + 제목 + 태그 + hw_id가 한 줄이다.
      testWidgets('허브모듈 상세 — 기기 정보 줄 태그', (tester) async {
        final inventory = ManagementInventory(groups: const [
          ManagementGroup(id: 'g', name: '마뱀이네 집', number: 1)
        ], items: const [
          ManagementItem(
              key: ManagementKey(kind: ManagementKind.device, id: 'd1'),
              name: '허브모듈 10',
              groupId: 'g',
              pairedId: 'c1'),
          ManagementItem(
              key: ManagementKey(kind: ManagementKind.camera, id: 'c1'),
              name: '허브모듈 10',
              groupId: 'g',
              hardwareId: 'FB2_P4_CAM_HUB_ab12',
              isOnline: true,
              pairedId: 'd1'),
        ]);
        await _pump(tester, system,
            const DeviceDetailScreen(kind: ManagementKind.camera, itemId: 'c1'),
            overrides: [
              managementInventoryProvider
                  .overrideWith((ref) async => inventory),
              fakeLcdNameSyncOverride(),
              redesignGroupRepositoryProvider.overrideWith((ref) =>
                  RedesignGroupRepository(
                      loadRows: (_) async => [], rpc: (_, __) async => null)),
              deviceAddAccountProvider.overrideWithValue('a'),
              deviceWifiNameStoreProvider.overrideWithValue(NmWifiNames()),
            ]);
        expect(find.text('기기 정보'), findsOneWidget);
        expect(find.text('허브모듈'), findsOneWidget);
      });

      // 카메라 오프라인 안내(Figma 1525:10689) — 홈·카메라 탭 면(369:271)과
      // 확대 세로 면(4:3). 낮은 면은 안에서 스크롤, 버튼 라벨은 한 줄 축소.
      for (final size in [const Size(369, 271), const Size(369, 276.75)]) {
        testWidgets('라이브 면 — 카메라 오프라인 안내 ${size.height}', (tester) async {
          await _pump(
              tester,
              system,
              Scaffold(
                  body: Center(
                      child: SizedBox.fromSize(
                          size: size,
                          child: const WebRtcLiveView(cameraUuid: 'c')))),
              overrides: [
                camerasProvider.overrideWith((ref) => Stream.value([
                      TerraCamera(
                          id: 'c',
                          cameraId: 'p4cam',
                          name: '카메라 10',
                          isOnline: false,
                          createdAt: DateTime.utc(2026))
                    ])),
                webrtcLiveControllerProvider
                    .overrideWith((ref, id) => OfflineLiveController(ref, id)),
              ]);
          expect(find.text('카메라 재연결'), findsOneWidget);
          expect(find.text('네트워크 변경'), findsOneWidget);
        });
      }

      // 라이브 절전 모드(Figma 2619:28915) — 영상 면은 안내, 제어 줄은 흐리게.
      testWidgets('라이브 확대 — 절전 모드', (tester) async {
        await _pump(
            tester, system, const CameraLiveFullscreenScreen(cameraId: 'c'),
            overrides: [
              currentUserProvider.overrideWithValue(null),
              camerasProvider.overrideWith((ref) => Stream.value([
                    TerraCamera(
                        id: 'c',
                        cameraId: 'p4cam',
                        name: '카메라 10',
                        firmwareVer: 'fb2-p4 0.2.0-20260928',
                        isOnline: true,
                        createdAt: DateTime.utc(2026))
                  ])),
              sysHealthProvider(cameraRebootTarget('c'))
                  .overrideWith((ref) => const Stream.empty()),
              webrtcLiveControllerProvider
                  .overrideWith((ref, id) => _SleepingLive(ref, id)),
            ]);
        expect(find.text('라이브 절전 모드'), findsOneWidget);
        expect(find.byKey(WebRtcLiveView.sleepKey), findsOneWidget);
        // 제어 줄은 누를 수 없다.
        expect(
            tester
                .widget<LiveRotateSwitch>(
                    find.byKey(CameraLiveFullscreenScreen.rotateButtonKey))
                .onChanged,
            isNull);
        expect(
            tester
                .widget<LivePowerSegment>(find.byType(LivePowerSegment))
                .dimmed,
            isTrue);
        if (system == 1.0) {
          // Figma: 안내 두 줄(줄높이 19.6)이 321 폭에 한 줄씩.
          final body = tester.getSize(find.byKey(WebRtcLiveView.sleepBodyKey));
          expect(body.height, closeTo(20, 1));
        }
      });

      // 실시간 녹화 세로 목록(Figma 1523:5049) — 줄 높이 40은 최소, 알약은
      // 200까지 늘어난 뒤 말줄임.
      for (final online in [true, false]) {
        testWidgets('라이브 확대 — 녹화·회전·전원 목록 (온라인 $online)', (tester) async {
          await _pump(
              tester, system, const CameraLiveFullscreenScreen(cameraId: 'c'),
              overrides: [
                currentUserProvider.overrideWithValue(null),
                camerasProvider.overrideWith((ref) => Stream.value([
                      TerraCamera(
                          id: 'c',
                          cameraId: 'p4cam',
                          name: '카메라 10',
                          firmwareVer: 'fb2-p4 0.2.0-20260928',
                          isOnline: online,
                          createdAt: DateTime.utc(2026))
                    ])),
                sysHealthProvider(cameraRebootTarget('c'))
                    .overrideWith((ref) => const Stream.empty()),
                webrtcLiveControllerProvider.overrideWith((ref, id) => online
                    ? _StreamingLive(ref, id)
                    : InertLiveController(ref, id)),
              ]);
          expect(find.text('실시간 녹화'), findsOneWidget);
          expect(find.text('카메라 180° 회전'), findsOneWidget);
          expect(find.text('녹화 시작'), findsOneWidget);
          // 초점 가이드(Figma 1813:8229) — 세 문장이 글자에 맞춰 늘어난다.
          expect(find.text('카메라 초점 가이드'), findsOneWidget);
        });
      }

      // 둘러보기(데모, 계획서 2026-12-17-demo-browse Task 9) — 주요 화면 5개.
      // 실제 데모 라우트·번들 기록을 쓰고, 각 화면을 끝까지 내려 본다.
      testWidgets('둘러보기 홈', (tester) async {
        await _pumpDemo(tester, system, '/demo');
        final card =
            tester.widget<DemoEnvSummaryCard>(find.byType(DemoEnvSummaryCard));
        expect(card.temperature, isNotNull, reason: '번들 기록이 실려야 한다');
        await _scrollDemoToEnd(tester);
        expect(find.byKey(DemoHomeTab.scheduleRowKey), findsOneWidget);
      });

      // 둘러보기 제어 시트(계획서 2026-12-17-demo-control-sheet Task 3) — 타일을
      // 눌러 연 시트 4종(즉시 작동) + 환기팬 예약 작동 탭.
      for (final (name, tile, scheduled) in const [
        ('환기팬', DemoControlGrid.ventFanKey, false),
        ('분무', DemoControlGrid.mistKey, false),
        ('온열 매트', DemoControlGrid.heatMatKey, false),
        ('LED', DemoControlGrid.ledKey, false),
        ('환기팬 예약', DemoControlGrid.ventFanKey, true),
      ]) {
        testWidgets('둘러보기 제어 시트 — $name', (tester) async {
          await _pumpDemo(tester, system, '/demo');
          await tester.ensureVisible(find.byKey(tile));
          await tester.pumpAndSettle();
          await tester.tap(find.byKey(tile));
          await tester.pumpAndSettle();
          expect(find.byKey(DeviceSheetKeys.surface), findsOneWidget);
          if (scheduled) {
            await tester.tap(find.byKey(DeviceSheetKeys.scheduledTab));
            await tester.pumpAndSettle();
            expect(find.byType(ScheduleEditorBody), findsOneWidget);
          }
        });
      }

      testWidgets('둘러보기 온습도 상세 — 일간·주간', (tester) async {
        await _pumpDemo(tester, system, DemoEnvDetailScreen.path);
        expect(find.byType(EnvDayChart), findsOneWidget);
        await _scrollDemoToEnd(tester);
        await tester.tap(find.byKey(DemoEnvDetailScreen.segmentWeeklyKey));
        await tester.pumpAndSettle();
        expect(find.byType(WeekRangeChart), findsNWidgets(2));
        await _scrollDemoToEnd(tester);
      });

      testWidgets('둘러보기 카메라', (tester) async {
        await _pumpDemo(tester, system, '/demo');
        await tapDemoDock(tester, 1);
        expect(find.byKey(DemoCameraTab.clipKey(0)), findsOneWidget);
        // 입구 카드 부제(새 문구 중 가장 긴 '업데이트 정보 없음')도 이 화면에서
        // 그려진다 — 넘치면 위 overflow 검사가 잡는다.
        expect(
            find.descendant(
                of: find.byKey(DemoCameraTab.bookmarkCardKey),
                matching: find.text('crecam_update_unknown'.tr())),
            findsOneWidget);
        await _scrollDemoToEnd(tester);
      });

      // 둘러보기 하이라이트·북마크(계획서 2026-12-17-demo-clips Task 2) —
      // 북마크 카드 머리(날짜 · 오후 h:mm)가 글자 크게에서 넘치지 않는다.
      for (final kind in DemoCollection.values) {
        testWidgets('둘러보기 ${kind.name}', (tester) async {
          await _pumpDemo(
              tester, system, DemoClipCollectionScreen.pathFor(kind));
          expect(
              find.byKey(DemoClipCollectionScreen.cellKey(0)), findsOneWidget);
          await _scrollDemoToEnd(tester);
          // 끝까지 내려 마지막 칸·카드(북마크는 날짜 머리 포함)까지 그렸다.
          final last = kind == DemoCollection.highlights
              ? DemoMedia.highlightVideos.length - 1
              : DemoMedia.bookmarkVideos.length - 1;
          expect(find.byKey(DemoClipCollectionScreen.cellKey(last)),
              findsOneWidget);
        });
      }

      testWidgets('둘러보기 마이크레', (tester) async {
        await _pumpDemo(tester, system, '/demo');
        await tapDemoDock(tester, 2);
        expect(find.byKey(DemoPetsTab.profileKey), findsOneWidget);
        await _scrollDemoToEnd(tester);
      });

      testWidgets('둘러보기 커뮤니티', (tester) async {
        await _pumpDemo(tester, system, '/demo');
        await tapDemoDock(tester, 3);
        expect(find.byKey(DemoPostCard.cardKey(0)), findsOneWidget);
        await _scrollDemoToEnd(tester);
        expect(find.byKey(DemoPostCard.cardKey(3)), findsOneWidget);
      });
    });
  }

  group(
      '작은 화면 320×640 글자 2.0배', () => _integratedControlTests(2.0, _smallSize));
}

class _StreamingRenderer extends RTCVideoRenderer {
  @override
  Future<void> initialize() async {}
  @override
  set srcObject(MediaStream? stream) {}
  @override
  // ignore: must_call_super
  Future<void> dispose() async {}
}

class _StreamingLive extends WebRtcLiveController {
  _StreamingLive(super.ref, super.cameraUuid) {
    state = WebRtcLiveState(
        phase: WebRtcLivePhase.streaming, renderer: _StreamingRenderer());
  }
}

class _SleepingLive extends WebRtcLiveController {
  _SleepingLive(super.ref, super.cameraUuid) {
    state = WebRtcLiveState(
        phase: WebRtcLivePhase.limited,
        limit: LiveLimit(LiveLimitKind.cooldown,
            until: DateTime.now().add(const Duration(minutes: 3))));
  }
}

class _MemNotifPrefs implements NotificationPreferencesRepository {
  NotificationPrefs prefs = const NotificationPrefs();
  @override
  NotificationPrefs load() => prefs;
  @override
  Future<void> save(NotificationPrefs p) async => prefs = p;
}

/// 통합제어의 새 화면 전부.
void _integratedControlTests(double system, Size size) {
  // 통합제어 일괄 시트와 {실행 기기 선택}(계획 2026-12-22 Task 5).
  for (final device in [
    ScheduleDevice.fan,
    ScheduleDevice.led,
    ScheduleDevice.cool,
    ScheduleDevice.mist,
  ]) {
    testWidgets('${device.name} 일괄 제어 시트·실행 기기 선택', (tester) async {
      final w = BulkWorld(['a', 'b', 'c', 'd'])
        ..autoEnv = true
        ..names['a'] = '아주아주 긴 사육장 이름'
        ..link['d'] = ModuleLink.offline;
      if (device != ScheduleDevice.mist) {
        for (final id in ['a', 'b']) {
          w.timer(id, device, const Duration(hours: 12),
              const Duration(hours: 11, minutes: 50),
              run: 'r1');
        }
      }
      await _pump(
          tester,
          system,
          Scaffold(
              body: Align(
                  alignment: Alignment.bottomCenter,
                  child: BulkControlSheet(device: device))),
          size: size,
          overrides: w.overrides);
      if (device == ScheduleDevice.mist) return;
      expect(find.byType(ControlNavRow), findsOneWidget);
      await tester.ensureVisible(find.byType(ControlNavRow));
      await tester.tap(find.byType(ControlNavRow));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byType(DevicePickerPage), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });
  }

  for (final device in [
    ScheduleDevice.fan,
    ScheduleDevice.led,
    ScheduleDevice.cool,
    ScheduleDevice.mist,
  ]) {
    testWidgets('${device.name} 개별 제어 시트', (tester) async {
      final w = BulkWorld(['a'])..autoEnv = true;
      if (device != ScheduleDevice.mist) {
        w.timer('a', device, const Duration(hours: 12),
            const Duration(hours: 11, minutes: 50));
      }
      await _pump(
          tester,
          system,
          Scaffold(
              body: Align(
                  alignment: Alignment.bottomCenter,
                  child: ControlSheet(
                      scope: const SingleScope('a', title: '아주아주 긴 사육장 이름입니다'),
                      device: device))),
          size: size,
          overrides: w.overrides);
      expect(find.byType(ControlStepper), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });
  }

  // 둘러보기의 새 시트 — 켠 채(남은 시간·안내 두 줄)와 예약 편집기.
  for (final (name, tile) in const [
    ('환기팬', DemoControlGrid.ventFanKey),
    ('분무', DemoControlGrid.mistKey),
    ('온열 매트', DemoControlGrid.heatMatKey),
    ('LED', DemoControlGrid.ledKey),
  ]) {
    testWidgets('둘러보기 새 제어 시트 — $name', (tester) async {
      await _pumpDemo(tester, system, '/demo', integrated: true, size: size);
      await tester.ensureVisible(find.byKey(tile));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(tile));
      await tester.pumpAndSettle();
      expect(find.byType(DemoControlSheet), findsOneWidget);
      final power = find.byKey(DeviceSheetKeys.powerSwitch);
      if (power.evaluate().isNotEmpty) {
        await tester.tap(find.byKey(ControlStepper.prevKey));
        await tester.pump();
        await tester.ensureVisible(power);
        await tester.tap(power);
        await tester.pump();
        expect(tester.takeException(), isNull);
      }
      ControlFeedback.hideCurrent();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.ensureVisible(find.byKey(DeviceSheetKeys.scheduledTab));
      await tester.tap(find.byKey(DeviceSheetKeys.scheduledTab));
      await tester.pump();
      await tester.tap(find.byKey(DemoControlSheet.addScheduleKey));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byType(ScheduleEditorBody), findsOneWidget);
      await tester.ensureVisible(find.byKey(DemoControlSheet.saveScheduleKey));
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });
  }

  // 통합제어 예약(계획 2026-12-22 Task 6).
  testWidgets('예약 기기 선택', (tester) async {
    await _pump(
        tester,
        system,
        ScheduleTargetScreen(options: const [
          ScheduleTargetOption(id: 'a', name: '아주아주 긴 사육장 이름입니다'),
          ScheduleTargetOption(id: 'b', name: '거실', unread: true),
          ScheduleTargetOption(
              id: 'c',
              name: '안방',
              overlaps: ['16:35~17:30 · 화 수 목 금 토 일', '20:00~21:00 · 매일']),
        ], selected: const {
          'a',
          'c'
        }, onChanged: (_) {}),
        size: size);
    expect(find.byType(DevicePickerRow), findsNWidgets(3));
  });

  for (final bulk in [true, false]) {
    testWidgets('${bulk ? '일괄' : '개별'} 제어 시트 예약 탭·편집', (tester) async {
      final w = ScheduleWorld()
        ..bulk.names['a'] = '아주아주 긴 사육장 이름'
        ..server.unreadable.add('c');
      w.server
        ..addSpan('a', '16:35', '21:30', days: [1, 2, 3, 4, 5, 6])
        ..addSpan('b', '16:35', '21:30', days: [1, 2, 3, 4, 5, 6]);
      await _pump(
          tester,
          system,
          Scaffold(
              body: Align(
                  alignment: Alignment.bottomCenter,
                  child: bulk
                      ? const BulkControlSheet(
                          device: ScheduleDevice.fan,
                          initialTab: DeviceControlTab.scheduled)
                      : const ControlSheet(
                          scope: SingleScope('a', title: '아주아주 긴 사육장 이름'),
                          device: ScheduleDevice.fan,
                          initialTab: DeviceControlTab.scheduled))),
          size: size,
          overrides: w.overrides);
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byType(ScheduleGroupCard), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.tap(find.byKey(ScheduleGroupCard.titleKey));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byType(ScheduleEditorBody), findsOneWidget);
      await tester.ensureVisible(find.byKey(ControlScheduleTab.deleteKey));
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });
  }

  // 통합제어 예약 전체 화면(계획 2026-12-22 Task 7).
  for (final bulk in [true, false]) {
    testWidgets('기기 예약 설정(${bulk ? '일괄' : '사육장'}) 목록·삭제 모드·편집', (tester) async {
      final w = ScheduleWorld()
        ..bulk.names['a'] = '아주아주 긴 사육장 이름'
        ..server.unreadable.add('c');
      for (final id in ['a', 'b']) {
        w.server
          ..addSpan(id, '16:35', '21:30', days: [1, 2, 3, 4, 5, 6])
          ..addSpan(id, '08:00', '20:30', device: 'cool', tag: 'm$id');
      }
      await _pump(tester, system,
          IntegratedScheduleScreen(bulk: bulk, deviceId: bulk ? null : 'a'),
          size: size, overrides: w.overrides);
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byType(ScheduleGroupCard), findsNWidgets(2));
      expect(tester.takeException(), isNull);
      await tester.tap(find.byKey(IntegratedScheduleScreen.deleteModeKey));
      await tester.pump();
      await tester.tap(find.byKey(ScheduleGroupCard.titleKey).first);
      await tester.pump();
      expect(find.byKey(IntegratedScheduleScreen.deleteSelectedKey),
          findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.binding.handlePopRoute();
      await tester.pump();
      await tester.tap(find.byKey(ScheduleGroupCard.titleKey).first);
      await tester.pumpAndSettle();
      expect(find.byType(ScheduleEditScreen), findsOneWidget);
      await tester.ensureVisible(find.byKey(ScheduleEditorBody.targetsKey));
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });
  }

  testWidgets('카드 홈 — 기기 순서 변경', (tester) async {
    await _pump(tester, system, const HomeOrderScreen(),
        size: size,
        overrides: [
          homeCardOrderProvider.overrideWith(() => FixedOrder(const [])),
          homeCardsProvider.overrideWithValue(const AsyncData([
            HomeCard(
                id: 'a',
                kind: HomeCardKind.integrated,
                name: '아주아주 긴 사육장 이름입니다 정말로 길어요'),
            HomeCard(id: 'b', kind: HomeCardKind.cageOnly, name: '거실'),
            HomeCard(id: 'c', kind: HomeCardKind.camOnly, name: '안방'),
          ])),
        ]);
    expect(find.byType(ReorderableDragStartListener), findsNWidgets(3));
    expect(tester.takeException(), isNull);
  });

  testWidgets('카드 홈 — 카드 3종·일괄 제어 시트 펼침', (tester) async {
    final h = CardHome();
    final at = DateTime.utc(2026, 12, 23);
    h.paired['a'] = cardCamera('cam-a', day: 1);
    h.alone.add(cardCamera('cam', day: 2, name: '아주아주 긴 카메라 이름입니다 정말로 길어요'));
    // 글자가 가장 많은 상태 — 오래된 값 안내, 다른 기기에서 시청 중.
    h.env['a'] = CardHome.envOf(32.1, 60,
        freshness: EnvFreshness.offline, age: const Duration(hours: 5), at: at);
    h.live.refuse['cam-a'] = const LiveInUseException();
    await pumpCardHome(tester, h, size: size, scale: system, bottom: 34);
    await waitFor(tester, 2500);
    expect(find.byType(HomeCardView), findsNWidgets(6));
    expect(find.byType(OutlinedButton), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('일괄 예약 카드·예약 편집', (tester) async {
    List<Schedule> span(String id) => [
          fixtureSchedule(
              id: '$id-on', action: ScheduleAction.fanOn, pairId: id),
          fixtureSchedule(
              id: '$id-off',
              action: ScheduleAction.fanOff,
              hour: 15,
              minute: 30,
              enabled: false,
              pairId: id),
        ];
    const names = {'a': '아주아주 긴 사육장 이름', 'b': '레오파드 사육장'};
    await _pump(
        tester,
        system,
        Scaffold(
            body: SingleChildScrollView(
                padding: const EdgeInsets.all(24),
                child: Column(children: [
                  ScheduleGroupCard.bulk(
                      row: groupSchedules({'a': span('a'), 'b': span('b')})
                          .single,
                      names: names,
                      isAll: false,
                      runs: {
                        'a-on': ScheduleLastRun(
                            issuedAt: DateTime(2026, 12, 1),
                            status: 'no_ack',
                            result: null)
                      },
                      onToggle: (_) {},
                      onTap: () {}),
                  ScheduleEditorBody(
                      device: ScheduleDevice.cool,
                      matSpan: true,
                      layout: ScheduleEditorLayout.sheet,
                      targets: ScheduleEditorTargets(
                          names: names.values.toList(),
                          isAll: true,
                          onTap: () {}),
                      onChanged: (_) {}),
                ]))),
        size: size);
    await tester.tap(find.byKey(ScheduleGroupCard.detailsKey));
    await tester.pumpAndSettle();
    expect(find.byType(ScheduleTargetNames), findsNWidgets(2));
  });
}
