// 마이 페이지 계열 Figma 좌표 검증 (1142:8860 / 1134:7760 / 1142:8361 / 1142:9613).
import 'dart:convert';
import 'dart:io';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../notification/push_lifecycle_controller_test.dart'
    show FakePushMessaging, MemoryPushPreferences, RecordingPushDevices;
import 'package:vivanaut/features/notification/domain/push_lifecycle_controller.dart';
import 'package:vivanaut/features/notification/presentation/push_providers.dart';
import 'package:vivanaut/features/notification/data/push_messaging_service.dart';
import 'package:vivanaut/core/theme/app_theme.dart';
import 'package:vivanaut/features/auth/presentation/auth_providers.dart';
import 'package:vivanaut/features/community/presentation/community_providers.dart';
import 'package:vivanaut/features/notification/presentation/notification_providers.dart';
import 'package:vivanaut/features/profile/data/notification_preferences_repository.dart';
import 'package:vivanaut/features/profile/domain/user_profile.dart';
import 'package:vivanaut/features/profile/presentation/account_screen.dart';
import 'package:vivanaut/features/profile/presentation/notification_settings_screen.dart';
import 'package:vivanaut/features/profile/presentation/password_change_screen.dart';
import 'package:vivanaut/features/profile/presentation/profile_providers.dart';
import 'package:vivanaut/features/profile/presentation/community_profile_screen.dart';
import 'package:vivanaut/features/profile/presentation/profile_screen.dart';
import 'package:vivanaut/shared/widgets/figma_icon.dart';
import 'package:vivanaut/features/profile/presentation/withdraw_screen.dart';
import 'package:vivanaut/features/home/presentation/home_control_providers.dart';
import 'package:vivanaut/shared/providers/external_url_launcher.dart';
import 'package:vivanaut/features/my_cage/presentation/widgets/management_widgets.dart'
    show ManagementTopBar;
import 'package:vivanaut/features/home/presentation/routine_settings_screen.dart'
    show ScheduleSwitch;

class _Strings extends AssetLoader {
  const _Strings();
  @override
  Future<Map<String, dynamic>> load(String p, Locale l) async =>
      jsonDecode(File('assets/l10n/ko.json').readAsStringSync())
          as Map<String, dynamic>;
}

class _Profile extends ProfileNotifier {
  _Profile(this.profile);
  final UserProfile? profile;
  @override
  Future<UserProfile?> build() async => profile;
}

class _MemPrefs implements NotificationPreferencesRepository {
  NotificationPrefs prefs = const NotificationPrefs();
  @override
  NotificationPrefs load() => prefs;
  @override
  Future<void> save(NotificationPrefs p) async => prefs = p;
}

List<Override> overrides({UserProfile? profile, int blocked = 0}) => [
      currentUserProvider.overrideWith((ref) => null),
      profileNotifierProvider.overrideWith(() => _Profile(profile)),
      appVersionProvider.overrideWith((ref) async => '0.90.3+173'),
      blockedProfilesProvider.overrideWith((ref) async => [
            for (var i = 0; i < blocked; i++)
              (id: 'u$i', name: '닉네임', avatarUrl: null)
          ]),
      unreadNotificationCountProvider.overrideWithValue(0),
      notificationPreferencesRepositoryProvider.overrideWithValue(_MemPrefs()),
      // 알림 설정의 온습도 이탈 알림 이동 행(S39)이 홈 세트 기기를 읽는다.
      currentDeviceIdProvider.overrideWith((ref) async => 'd1'),
    ];

Widget app(Widget home, List<Override> ov) => ProviderScope(
    overrides: ov,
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
                // 실기기처럼 키보드가 열리면 하단 안전영역(34)은 0으로 보고된다.
                builder: (c, child) => MediaQuery(
                    data: MediaQuery.of(c).copyWith(
                        padding: EdgeInsets.only(
                            top: 62,
                            bottom: MediaQuery.of(c).viewInsets.bottom > 0
                                ? 0
                                : 34)),
                    child: child!),
                home: home))));

Future<void> pump(WidgetTester tester, Widget home, List<Override> ov) async {
  tester.view.physicalSize = const Size(393, 852);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(app(home, ov));
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await EasyLocalization.ensureInitialized();
  });

  testWidgets('마이 페이지 — 제목·카드·행 좌표', (tester) async {
    await pump(tester, const ProfileScreen(), overrides(blocked: 2));
    final title = tester.getRect(find.text('마이 페이지'));
    expect(title.center.dx, closeTo(196.5, 1));
    expect(title.top, closeTo(74.5, 1));
    expect(tester.getRect(find.text('커뮤니티 설정')).topLeft, const Offset(24, 122));
    final card = tester.getRect(find.byKey(ProfileScreen.profileCardKey));
    expect(card, const Rect.fromLTWH(12, 149, 369, 76));
    expect(find.text('자동생성닉네임'), findsOneWidget);
    expect(find.text('사육 경험 정보를 추가해 주세요'), findsOneWidget);
    final blocked = tester.getRect(find.byKey(ProfileScreen.blockedRowKey));
    expect(blocked, const Rect.fromLTWH(12, 233, 369, 64));
    expect(find.text('2명'), findsOneWidget);
    expect(tester.getRect(find.text('앱 설정')).topLeft, const Offset(24, 321));
    expect(tester.getRect(find.byKey(ProfileScreen.notificationsRowKey)),
        const Rect.fromLTWH(12, 348, 369, 64));
    expect(tester.getRect(find.byKey(ProfileScreen.accountRowKey)),
        const Rect.fromLTWH(12, 420, 369, 64));
    expect(tester.getRect(find.byKey(ProfileScreen.versionRowKey)),
        const Rect.fromLTWH(12, 492, 369, 64));
    expect(find.text('0.90.3 (173)'), findsOneWidget);
    // 원본에 없는 행은 그 아래.
    expect(tester.getRect(find.byKey(ProfileScreen.inboxRowKey)).top,
        greaterThan(556));
  });

  testWidgets('프로필 카드 — 사육 경험은 이름 아랫줄에 등급만(Figma 1142:8936)', (tester) async {
    await pump(
        tester,
        const ProfileScreen(),
        overrides(
            profile: UserProfile(
                id: 'u',
                displayName: '레이 토마토',
                experience: 'beginner',
                createdAt: DateTime(2026),
                updatedAt: DateTime(2026))));
    expect(find.text('레이 토마토'), findsOneWidget);
    expect(find.text('입문자'), findsOneWidget);
    expect(find.text('1년 미만'), findsNothing);
    final level = tester.widget<Text>(find.text('입문자')).style!;
    expect(level.fontSize, 14);
    expect(level.fontWeight, FontWeight.w500);
    expect(tester.getRect(find.text('입문자')).left,
        tester.getRect(find.text('레이 토마토')).left);
  });

  testWidgets('커뮤니티 프로필 — 고른 경험의 체크는 24칸 안 15×11 (Figma 1142:9369)',
      (tester) async {
    await pump(
        tester,
        const CommunityProfileScreen(),
        overrides(
            profile: UserProfile(
                id: 'u',
                displayName: '레이토마토',
                experience: 'expert',
                createdAt: DateTime(2026),
                updatedAt: DateTime(2026))));
    final cell = find.byKey(CommunityProfileScreen.experienceKey('expert'));
    final check = tester.getRect(find.descendant(
        of: cell,
        matching: find.byWidgetPredicate(
            (w) => w is FigmaIcon && w.name == 'redesign_v2/check')));
    expect(check.size, const Size(15, 11));
    final label = tester
        .getRect(find.descendant(of: cell, matching: find.byType(Column)));
    expect(label.left - check.center.dx, 16); // 24칸 절반 12 + 간격 4
  });

  testWidgets('내 계정 — 행 122/194, 로그아웃 CTA 696', (tester) async {
    await pump(tester, const AccountScreen(), overrides());
    expect(tester.getRect(find.byKey(AccountScreen.passwordRowKey)),
        const Rect.fromLTWH(12, 122, 369, 64));
    expect(tester.getRect(find.byKey(AccountScreen.withdrawRowKey)),
        const Rect.fromLTWH(12, 194, 369, 64));
    expect(tester.getRect(find.byKey(AccountScreen.logoutKey)),
        const Rect.fromLTWH(12, 696, 369, 56));
  });

  testWidgets('회원 탈퇴 — 문구 y122, CTA 696', (tester) async {
    await pump(tester, const WithdrawScreen(), overrides());
    expect(tester.getRect(find.text('회원 탈퇴를 진행하시겠습니까?')).top, closeTo(122, 1));
    // 서버는 소프트 삭제 + 30일 안 실제 삭제(2026-11-17 사용자 결정) — "즉시 삭제"로 말하지 않는다.
    expect(find.textContaining('30일 안에 모두 삭제'), findsOneWidget);
    expect(tester.getRect(find.byKey(WithdrawScreen.submitKey)),
        const Rect.fromLTWH(12, 696, 369, 56));
  });

  testWidgets('개인정보처리방침 행 — 버전 정보 바로 아래, 탭하면 외부 브라우저로 /privacy',
      (tester) async {
    final opened = <Uri>[];
    await pump(tester, const ProfileScreen(), [
      ...overrides(),
      externalUrlLauncherProvider.overrideWithValue((uri) async {
        opened.add(uri);
        return true;
      }),
    ]);
    final row = tester.getRect(find.byKey(ProfileScreen.privacyRowKey));
    expect(row, const Rect.fromLTWH(12, 564, 369, 64));
    expect(find.text('개인정보처리방침'), findsOneWidget);
    await tester.tap(find.byKey(ProfileScreen.privacyRowKey));
    await tester.pumpAndSettle();
    expect(opened, [Uri.parse('https://www.vivanaut.co.kr/privacy')]);
  });

  testWidgets('회원 탈퇴 — 웹 계정 삭제 요청 링크', (tester) async {
    final opened = <Uri>[];
    await pump(tester, const WithdrawScreen(), [
      ...overrides(),
      externalUrlLauncherProvider.overrideWithValue((uri) async {
        opened.add(uri);
        return true;
      }),
    ]);
    await tester.tap(find.byKey(WithdrawScreen.webDeletionLinkKey));
    await tester.pumpAndSettle();
    expect(opened, [Uri.parse('https://www.vivanaut.co.kr/account-deletion')]);
  });

  testWidgets('링크를 열지 못하면 주소를 안내한다', (tester) async {
    await pump(tester, const ProfileScreen(), [
      ...overrides(),
      externalUrlLauncherProvider.overrideWithValue((uri) async => false),
    ]);
    await tester.tap(find.byKey(ProfileScreen.privacyRowKey));
    await tester.pump();
    expect(find.textContaining('https://www.vivanaut.co.kr/privacy'),
        findsOneWidget);
  });

  testWidgets('비밀번호 변경 — 필드 153/289/409, 세 칸 채워야 CTA, 규칙 미충족 안내',
      (tester) async {
    await pump(tester, const PasswordChangeScreen(), overrides());
    expect(tester.getRect(find.byKey(PasswordChangeScreen.currentKey)).top,
        closeTo(153, 1));
    expect(tester.getRect(find.byKey(PasswordChangeScreen.newKey)).top,
        closeTo(289, 1));
    expect(tester.getRect(find.byKey(PasswordChangeScreen.confirmKey)).top,
        closeTo(409, 1));
    FilledButton cta() => tester.widget<FilledButton>(find.descendant(
        of: find.byKey(PasswordChangeScreen.submitKey),
        matching: find.byType(FilledButton)));
    expect(cta().onPressed, isNull);
    await tester.enterText(find.byKey(PasswordChangeScreen.currentKey), 'old');
    await tester.enterText(
        find.byKey(PasswordChangeScreen.newKey), '1235113213');
    await tester.enterText(
        find.byKey(PasswordChangeScreen.confirmKey), '1235113213');
    await tester.pump();
    expect(cta().onPressed, isNotNull);
    await tester.tap(find.byKey(PasswordChangeScreen.submitKey));
    await tester.pumpAndSettle();
    // 힌트 2 + 오류 안내 2.
    expect(find.text('영문+숫자+특수문자 6자~12자'), findsNWidgets(4));
    expect(PasswordChangeScreen.meetsRule('sdf45412ds@'), isTrue);
    expect(PasswordChangeScreen.meetsRule('1235113213'), isFalse);
    expect(PasswordChangeScreen.meetsRule('a1!'), isFalse);
  });

  testWidgets('작은 폰 키보드 — CTA는 키보드 위 12, 포커스한 칸은 CTA에 안 가린다', (tester) async {
    await pump(tester, const PasswordChangeScreen(), overrides());
    tester.view.physicalSize = const Size(375, 667);
    tester.view.viewInsets = const FakeViewPadding(bottom: 300);
    await tester.pumpAndSettle();
    final cta = tester.getRect(find.byKey(PasswordChangeScreen.submitKey));
    expect(cta.bottom, closeTo(667 - 300 - 12, 0.5));
    final topBar = tester.getRect(find.byType(ManagementTopBar));
    for (final key in [
      PasswordChangeScreen.currentKey,
      PasswordChangeScreen.newKey,
      PasswordChangeScreen.confirmKey,
    ]) {
      await tester.showKeyboard(find.byKey(key));
      await tester.pumpAndSettle();
      final field = tester.getRect(find.byKey(key));
      expect(field.bottom, lessThanOrEqualTo(cta.top), reason: '$key');
      expect(field.top, greaterThanOrEqualTo(topBar.bottom), reason: '$key');
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('알림 설정 — 토글 저장, 마케팅 동의 일자', (tester) async {
    await pump(tester, const NotificationSettingsScreen(), overrides());
    expect(tester.getRect(find.text('기능 설정')).top, closeTo(118.5, 1));
    // 부제는 줄바꿈 없이 한 줄(좁으면 축소) — 행은 원본 72 그대로.
    final row =
        tester.getRect(find.byKey(NotificationSettingsScreen.highlightKey));
    expect(row.topLeft, const Offset(12, 145.5));
    expect(row.width, 369);
    expect(row.height, closeTo(72, 0.5));
    await tester.tap(find.descendant(
        of: find.byKey(NotificationSettingsScreen.marketingKey),
        matching: find.byType(ScheduleSwitch)));
    await tester.pumpAndSettle();
    expect(find.textContaining('수신 동의 20'), findsOneWidget);
  });

  testWidgets('알림 설정 부제는 좁은 폰에서도 줄바꿈되지 않는다', (tester) async {
    await pump(tester, const NotificationSettingsScreen(), overrides());
    tester.view.physicalSize = const Size(320, 852);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpAndSettle();
    for (final key in [
      NotificationSettingsScreen.highlightKey,
      NotificationSettingsScreen.marketingKey,
    ]) {
      final lines = find.descendant(
          of: find.byKey(key),
          matching: find.descendant(
              of: find.byType(FittedBox), matching: find.byType(Text)));
      expect(lines, findsWidgets);
      for (final e in lines.evaluate()) {
        expect((e.widget as Text).maxLines, 1);
      }
    }
    expect(
        tester.getRect(find.byKey(NotificationSettingsScreen.likeKey)).height,
        closeTo(72, 0.5));
    expect(tester.takeException(), isNull);
  });

  group('기기 알림 꺼짐 안내 (2026-09-18)', () {
    Future<void> pumpWith(WidgetTester tester, PushPermission p) => pump(
        tester,
        const NotificationSettingsScreen(),
        [...overrides(), pushPermissionProvider.overrideWith((ref) => p)]);

    double featureOpacity(WidgetTester tester) => tester
        .widget<Opacity>(
            find.byKey(NotificationSettingsScreen.featureSectionKey))
        .opacity;

    testWidgets('거절 상태 — 안내 + 알림 허용, 기능 토글 흐리게·조작 불가', (tester) async {
      await pumpWith(tester, PushPermission.denied);
      expect(
          find.byKey(NotificationSettingsScreen.systemOffKey), findsOneWidget);
      expect(find.text('기기 알림이 꺼져 있어요'), findsOneWidget);
      expect(find.text('알림 허용'), findsOneWidget, reason: '상태와 무관하게 한 문구');
      expect(find.text('설정 열기'), findsNothing);
      expect(featureOpacity(tester), 0.4);
      expect(
          tester
              .widget<IgnorePointer>(find
                  .descendant(
                      of: find
                          .byKey(NotificationSettingsScreen.featureSectionKey),
                      matching: find.byType(IgnorePointer))
                  .first)
              .ignoring,
          isTrue);
      // 수신 동의는 동의 기록이라 계속 조작 가능.
      await tester.tap(find.descendant(
          of: find.byKey(NotificationSettingsScreen.marketingKey),
          matching: find.byType(ScheduleSwitch)));
      await tester.pumpAndSettle();
      expect(find.textContaining('수신 동의 20'), findsOneWidget);
    });

    testWidgets('아직 안 물음 — 버튼은 알림 허용', (tester) async {
      await pumpWith(tester, PushPermission.notDetermined);
      expect(find.text('알림 허용'), findsOneWidget);
      expect(featureOpacity(tester), 0.4);
    });

    testWidgets('허용됨·iOS(미지원) — 안내 없음, 토글 그대로', (tester) async {
      for (final p in [PushPermission.authorized, PushPermission.unavailable]) {
        await pumpWith(tester, p);
        expect(
            find.byKey(NotificationSettingsScreen.systemOffKey), findsNothing,
            reason: '$p');
        expect(featureOpacity(tester), 1, reason: '$p');
      }
    });
    testWidgets('거절 상태에서 알림 허용 탭 → 권한 재요청, 여전히 거절이면 앱 설정을 연다', (tester) async {
      final messaging = _SettingsCountingMessaging()
        ..permission = PushPermission.denied;
      final controller = PushLifecycleController(
          messaging: messaging,
          devices: RecordingPushDevices(),
          preferences: MemoryPushPreferences(),
          appVersion: () async => '1+1',
          locale: () => 'ko',
          findNotification: (_, __) async => null,
          markRead: (_) async {},
          display: (_) async {},
          navigate: (_) {},
          permissionChanged: (_) {},
          reportError: (_) {});
      await controller.setUser('a');
      addTearDown(controller.dispose);
      addTearDown(messaging.close);
      await pump(tester, const NotificationSettingsScreen(), [
        ...overrides(),
        pushPermissionProvider.overrideWith((ref) => PushPermission.denied),
        pushLifecycleControllerProvider.overrideWithValue(controller),
      ]);
      await tester.tap(find.byKey(const Key('notif_system_off_action')));
      await tester.pumpAndSettle();
      expect(messaging.requests, 1, reason: '먼저 시스템 팝업을 다시 요청');
      expect(messaging.settingsOpened, 1, reason: '막혀 있으면 앱 설정으로');
    });

    testWidgets('알림 허용 탭(아직 안 물음) → 시스템 팝업, 허용되면 설정은 안 연다', (tester) async {
      final messaging = _SettingsCountingMessaging()
        ..permission = PushPermission.authorized;
      final controller = PushLifecycleController(
          messaging: messaging,
          devices: RecordingPushDevices(),
          preferences: MemoryPushPreferences(),
          appVersion: () async => '1+1',
          locale: () => 'ko',
          findNotification: (_, __) async => null,
          markRead: (_) async {},
          display: (_) async {},
          navigate: (_) {},
          permissionChanged: (_) {},
          reportError: (_) {});
      await controller.setUser('a');
      addTearDown(controller.dispose);
      addTearDown(messaging.close);
      await pump(tester, const NotificationSettingsScreen(), [
        ...overrides(),
        pushPermissionProvider
            .overrideWith((ref) => PushPermission.notDetermined),
        pushLifecycleControllerProvider.overrideWithValue(controller),
      ]);
      await tester.tap(find.byKey(const Key('notif_system_off_action')));
      await tester.pumpAndSettle();
      expect(messaging.requests, 1);
      expect(messaging.settingsOpened, 0);
    });
  });
}

class _SettingsCountingMessaging extends FakePushMessaging {
  int settingsOpened = 0;
  @override
  Future<void> openSettings() async => settingsOpened++;
}
