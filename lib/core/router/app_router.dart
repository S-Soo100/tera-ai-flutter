import 'package:flutter/foundation.dart' show kDebugMode;
import '../../features/dev/presentation/text_spacing_check_screen.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../config/feature_flags.dart';
import '../../features/splash/presentation/splash_screen.dart';
import '../../features/app_update/presentation/app_update_providers.dart';
import '../../features/app_update/presentation/update_required_screen.dart';
import '../../features/home/presentation/home_card_providers.dart';
import '../../features/home/presentation/home_order_screen.dart';
import '../../features/home/presentation/home_screen.dart';
import '../../features/my_pets/presentation/my_pets_screen.dart';
import '../../features/my_cage/presentation/nightly_report_view.dart';
import '../../features/my_pets/presentation/pet_form_route.dart';
import '../../features/my_pets/presentation/pet_detail_screen.dart';
import '../../features/my_cage/presentation/device_management_screen.dart';
import '../../features/my_cage/presentation/device_add_flow_route.dart';
import '../../features/my_cage/presentation/device_detail_screen.dart';
import '../../features/my_cage/presentation/group_editor_screen.dart';
import '../../features/my_cage/presentation/pairing_pet_selection_screen.dart';
import '../../features/my_cage/domain/device_add_flow.dart';
import '../../features/my_cage/domain/redesign_management.dart';
import '../../features/my_cage/presentation/crecam_screen.dart';
import '../../features/my_cage/presentation/clip_selection_providers.dart';
import '../../features/my_cage/presentation/camera_detail_screen.dart';
import '../../features/my_cage/presentation/camera_live_fullscreen_screen.dart';
import '../../features/my_cage/presentation/clip_player_screen.dart';
import '../../features/my_cage/presentation/motion_clip_player_screen.dart';
import '../../features/my_cage/presentation/clip_playlist_player_screen.dart';
import '../../features/my_cage/presentation/bookmarks_screen.dart';
import '../../features/my_cage/domain/player_entry.dart';
import '../../features/my_cage/presentation/highlights_screen.dart';
import '../../features/my_cage/presentation/camera_pairing_screen.dart';
import '../../features/community/presentation/community_screen.dart';
import '../../features/community/presentation/community_player_screen.dart';
import '../../features/community/presentation/clip_select_screen.dart';
import '../../features/community/presentation/compose_screen.dart';
import '../../features/community/presentation/blocked_users_screen.dart';
import '../../features/profile/presentation/account_screen.dart';
import '../../features/profile/presentation/community_profile_screen.dart';
import '../../features/profile/presentation/device_reboot_screen.dart';
import '../../features/profile/presentation/notification_settings_screen.dart';
import '../../features/profile/presentation/password_change_screen.dart';
import '../../features/profile/presentation/withdraw_screen.dart';
import '../../features/community/presentation/user_posts_screen.dart';
import '../../features/error/presentation/error_screen.dart';
import '../../features/auth/presentation/login_screen.dart';
import '../../features/auth/presentation/password_reset_screen.dart';
import '../../features/auth/presentation/signup_screen.dart';
import '../../features/auth/presentation/email_verification_screen.dart';
import '../../features/auth/presentation/auth_providers.dart';
import '../../features/demo/presentation/demo_clip_collection_screen.dart';
import '../../features/demo/presentation/demo_clip_player_screen.dart';
import '../../features/demo/presentation/demo_env_detail_screen.dart';
import '../../features/demo/presentation/demo_shell.dart';
import '../../features/dev/presentation/chart_lab_screen.dart';
import '../../features/dev/design_lab/design_lab_screen.dart';
import '../../features/dev/design_lab/variant_a_shell.dart';
import '../../features/dev/design_lab/variant_b_shell.dart';
import '../../features/profile/presentation/profile_screen.dart';
import '../../features/notification/presentation/notification_center_screen.dart';
import '../../features/my_cage/presentation/env_settings_screen.dart';
import '../../features/home/presentation/integrated_schedule_screen.dart';
import '../../features/home/presentation/routine_settings_screen.dart';
import '../../features/home/presentation/env_detail_screen.dart';
import '../../features/home/presentation/env_range_setting_screen.dart';
import '../../features/home/presentation/temp_humid_setting_screen.dart';
import '../../features/home/presentation/temp_offset_screen.dart';
import '../../features/my_cage/presentation/lcd_photo_crop_screen.dart';
import '../../features/my_cage/presentation/lcd_quiet_time_screen.dart';
import '../../features/my_cage/presentation/lcd_saver_screen.dart';
import '../../features/my_cage/presentation/lcd_settings_screen.dart';
import '../../shared/widgets/glass_dock.dart';
import 'tab_branches.dart';

/// 온습도 설정 묶음(Figma 1635:6166, v4). **최상위 라우트**다 — 온습도 상세의
/// 자식이 아니라서 알림 설정에서 들어와도 뒤로 가기가 알림 설정으로 간다.
/// 대상 기기는 경로의 `:deviceId`로 고정한다(편집 중 홈 세트가 바뀌어도 그 기기).
const kTempHumidSettingPath = '/temp-humid-settings';

/// 온습도 설정 화면 경로.
String tempHumidSettingPath(String deviceId) =>
    '$kTempHumidSettingPath/${Uri.encodeComponent(deviceId)}';

/// 적정 온도·습도 설정 화면 경로(`…/temp`, `…/humid`).
String tempHumidRangePath(String deviceId, EnvRangeKind kind) =>
    '${tempHumidSettingPath(deviceId)}/${kind.name}';

/// 보정값 설정(Figma 1635:5551).
String tempHumidOffsetPath(String deviceId) =>
    '${tempHumidSettingPath(deviceId)}/offset';

/// 온습도 설정 묶음 라우트. 앱 라우터와 화면 테스트가 같은 정의를 쓴다.
GoRoute buildTempHumidSettingRoute() => GoRoute(
      path: '$kTempHumidSettingPath/:deviceId',
      builder: (context, state) =>
          TempHumidSettingScreen(deviceId: state.pathParameters['deviceId']!),
      routes: [
        GoRoute(
          path: 'offset',
          builder: (context, state) =>
              TempOffsetScreen(deviceId: state.pathParameters['deviceId']!),
        ),
        for (final kind in EnvRangeKind.values)
          GoRoute(
            path: kind.name,
            builder: (context, state) => EnvRangeSettingScreen(
                deviceId: state.pathParameters['deviceId']!, kind: kind),
          ),
      ],
    );

/// 모듈 화면 설정(LCD 전원·꺼짐 예약·보호 사진, 2026-11-03). **최상위 라우트**
/// (셸 밖 — 독 없음). 대상 기기는 경로의 `:deviceId`로 고정한다.
const kLcdSettingsPath = '/lcd-settings';

/// 모듈 화면 설정 화면 경로.
String lcdSettingsPath(String deviceId) =>
    '$kLcdSettingsPath/${Uri.encodeComponent(deviceId)}';

/// 화면 꺼짐 시간(Figma 1659:6267).
String lcdQuietTimePath(String deviceId) =>
    '${lcdSettingsPath(deviceId)}/quiet-time';

/// 화면 보호 사진 설정(Figma 1659:6396 / 1660:6700).
String lcdSaverPath(String deviceId) => '${lcdSettingsPath(deviceId)}/saver';

/// 보호 사진 자르기(Figma 밖, D5) — `extra`로 원본 바이트를 받고 결과
/// (`LcdPhotoPick`)를 돌려준다(`showLcdPhotoCrop`).
String lcdPhotoCropPath(String deviceId) => '${lcdSaverPath(deviceId)}/crop';

/// 모듈 화면 설정 라우트. 앱 라우터와 화면 테스트가 같은 정의를 쓴다.
GoRoute buildLcdSettingsRoute() => GoRoute(
      path: '$kLcdSettingsPath/:deviceId',
      builder: (context, state) =>
          LcdSettingsScreen(deviceId: state.pathParameters['deviceId']!),
      routes: [
        GoRoute(
          path: 'quiet-time',
          builder: (context, state) =>
              LcdQuietTimeScreen(deviceId: state.pathParameters['deviceId']!),
        ),
        GoRoute(
          path: 'saver',
          builder: (context, state) =>
              LcdSaverScreen(deviceId: state.pathParameters['deviceId']!),
          routes: [
            GoRoute(
              path: 'crop',
              builder: (context, state) =>
                  LcdPhotoCropScreen.fromExtra(state.extra),
            ),
          ],
        ),
      ],
    );

/// 둘러보기(데모, 2026-12-17) — 로그인 화면 '둘러보기'가 push한다. **최상위
/// 라우트**(실제 4탭 셸 밖)이고 공개 경로다(`kPublicPaths`). 데모 안 이동은
/// 이 아래(`/demo/...`)로만 한다. 앱 라우터와 화면 테스트가 같은 정의를 쓴다.
GoRoute buildDemoRoute() => GoRoute(
      path: '/demo',
      builder: (context, state) => const DemoShell(),
      routes: [
        // 데모 온습도 상세 — 홈 요약 카드가 push한다(DemoEnvDetailScreen.path).
        GoRoute(
          path: 'env',
          builder: (context, state) => const DemoEnvDetailScreen(),
        ),
        // 데모 클립 반복 재생 — 카메라 탭 클립 칸이 push한다
        // (DemoClipPlayerScreen.pathFor). 번호가 범위 밖이면 썸네일 폴백.
        GoRoute(
          path: 'clip/:index',
          builder: (context, state) =>
              DemoClipPlayerScreen.fromParam(state.pathParameters['index']),
        ),
        // 데모 하이라이트·북마크 — 카메라 탭 입구 카드가 push한다
        // (DemoClipCollectionScreen.pathFor). 칸은 위 clip/:index를 연다.
        GoRoute(
          path: 'highlights',
          builder: (context, state) =>
              const DemoClipCollectionScreen(kind: DemoCollection.highlights),
        ),
        GoRoute(
          path: 'bookmarks',
          builder: (context, state) =>
              const DemoClipCollectionScreen(kind: DemoCollection.bookmarks),
        ),
      ],
    );

/// 인증·강제 업데이트 상태 변경 시 redirect만 재평가 (GoRouter 재생성 방지)
class _AuthChangeNotifier extends ChangeNotifier {
  void notify() => notifyListeners();
}

final routerProvider = Provider<GoRouter>((ref) {
  final authNotifier = _AuthChangeNotifier();
  ref.listen(isAuthenticatedProvider, (_, __) {
    authNotifier.notify();
  });
  // 강제 여부가 바뀔 때만 — 권장·확인 시각 변화로는 redirect를 다시 돌리지 않는다.
  ref.listen(appUpdateProvider.select((s) => s.isRequired), (_, __) {
    authNotifier.notify();
  });

  return buildAppRouter(
    isAuthenticated: () => ref.read(isAuthenticatedProvider),
    isUpdateRequired: () => ref.read(appUpdateProvider).isRequired,
    refreshListenable: authNotifier,
  );
});

/// 앱 전체 redirect 규칙. 라우터와 테스트가 같은 함수를 쓴다.
///
/// 1. 스플래시는 앱 시작 시에만 — 간섭 없음(강제여도 시작 흐름은 그대로).
/// 2. 강제 업데이트면 그 밖의 모든 경로 → [kUpdateRequiredPath]. 푸시 탭 이동·
///    딥링크도 여기서 막힌다. 업데이트 화면 자신은 그대로(루프 없음).
/// 3. 강제가 아닌데 업데이트 화면이면 로그인 여부대로 홈·로그인으로. 스플래시로
///    보내지 않는다 — 스플래시는 "앱 시작" 로직(자동 로그인 끔 → 로그아웃)을
///    다시 돌려 실행 중 해제에 쓰던 세션을 끊는다(코드 리뷰 2026-11-18).
/// 4. 그 밖은 기존 인증 규칙.
String? resolveAppRedirect(String path,
    {required bool authenticated, required bool updateRequired}) {
  if (path == '/splash') return null;
  if (updateRequired) {
    return path == kUpdateRequiredPath ? null : kUpdateRequiredPath;
  }
  if (path == kUpdateRequiredPath) return authenticated ? '/home' : '/login';

  final isPublic = kPublicPaths.any(
    (p) => path == p || path.startsWith('$p/'),
  );

  if (!authenticated && !isPublic) {
    return '/login';
  }
  if (authenticated && kSignInPaths.contains(path)) {
    return '/home';
  }
  return null;
}

/// 라우터 조립. `isAuthenticated`·`isUpdateRequired`를 주입받아
/// ProviderContainer 없이도 테스트에서 구성 가능하게 한다.
GoRouter buildAppRouter({
  required bool Function() isAuthenticated,
  bool Function()? isUpdateRequired,
  Listenable? refreshListenable,
}) {
  return GoRouter(
    initialLocation: '/splash',
    refreshListenable: refreshListenable,
    redirect: (context, state) => resolveAppRedirect(state.uri.path,
        authenticated: isAuthenticated(),
        updateRequired: isUpdateRequired?.call() ?? false),
    routes: [
      GoRoute(
        path: '/splash',
        builder: (context, state) => const SplashScreen(),
      ),
      // 강제 업데이트(Figma 밖, 2026-11-16). redirect로만 들어와 스택의 유일한
      // 페이지가 된다 — 뒤로 가기는 앱 종료뿐.
      GoRoute(
        path: kUpdateRequiredPath,
        builder: (context, state) => const UpdateRequiredScreen(),
      ),
      StatefulShellRoute.indexedStack(
        builder: (context, state, navigationShell) {
          return _ScaffoldWithBottomNav(
              navigationShell: navigationShell, path: state.uri.path);
        },
        branches: [
          // Tab 1: Home
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/home',
                builder: (context, state) =>
                    HomeScreen(covered: state.uri.path == kHomeCagePath),
                routes: [
                  // 카드 홈에서 연 사육장 하나의 기존 홈(통합제어). 셸 안이라 독이
                  // 있고, 뒤로가기는 카드 홈이다.
                  GoRoute(
                    path: 'cage',
                    builder: (context, state) => const CageHomeScreen(),
                  ),
                ],
              ),
            ],
          ),
          // Tab 2: 카메라 (기존 CrecamScreen 승격 — 2026-09-02 PRD §2.1)
          // 하위 경로(cameras/clips)는 셸 밖 최상위 라우트다 — 페어링·상세에
          // 독이 뜨면 안 된다(/home/routines 선례).
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: kCameraTabPath,
                builder: (context, state) => const CrecamScreen(),
              ),
            ],
          ),
          // Tab 3: 마이 크레 (My Pets)
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/my-pets',
                builder: (context, state) => const MyPetsScreen(),
                routes: [
                  GoRoute(
                    path: 'manage',
                    builder: (context, state) => const PetManagementRoute(),
                  ),
                  GoRoute(
                    path: 'reports',
                    builder: (context, state) => Scaffold(
                        appBar: AppBar(title: Text('my_pets_tab_report'.tr())),
                        body: const NightlyReportView()),
                  ),
                  GoRoute(
                    path: 'add',
                    builder: (context, state) => const PetFormRoute(),
                  ),
                  // 리포트 카드 → 클립 재생은 셸 밖 `/crecam/motion-clips/:clipId`를
                  // 쓴다 — 셸 안에 두면 가로 전체화면 위에 탭바가 옆으로 그려져
                  // 영상을 잠식한다(2026-09-08 시뮬 실측, 구 'clips/:clipId' 삭제).
                  GoRoute(
                    path: ':petId',
                    builder: (context, state) {
                      final petId = state.pathParameters['petId'] ?? '';
                      return PetDetailScreen(petId: petId);
                    },
                    routes: [
                      GoRoute(
                        path: 'edit',
                        builder: (context, state) {
                          final petId = state.pathParameters['petId'] ?? '';
                          return PetFormRoute(petId: petId);
                        },
                      ),
                    ],
                  ),
                ],
              ),
            ],
          ),
          // Tab 4: 커뮤니티 (Community)
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/community',
                builder: (context, state) => const CommunityScreen(),
              ),
            ],
          ),
        ],
      ),
      // 커뮤니티 전체화면 플로우 (독 없는 최상위 — shell 탈출, /crecam 선례)
      GoRoute(
        path: '/community-share',
        builder: (context, state) => const ClipSelectScreen(),
        routes: [
          GoRoute(
            path: 'caption',
            builder: (context, state) {
              // extra 없이 진입(웹 새로고침·상태복원·향후 딥링크)하면 캡션
              // 화면이 성립하지 않는다 — 클립 선택 1단계로 되돌린다.
              final draft = state.extra;
              return draft is ComposeDraft
                  ? ComposeScreen(draft: draft)
                  : const ClipSelectScreen();
            },
          ),
        ],
      ),
      GoRoute(
        path: '/community-player/:postId',
        builder: (context, state) =>
            CommunityPlayerScreen(postId: state.pathParameters['postId']!),
      ),
      GoRoute(
        path: '/community-user/:userId',
        builder: (context, state) =>
            UserPostsScreen(userId: state.pathParameters['userId']!),
      ),
      // 크레캠 하위 경로 — 루트(/crecam)는 카메라 탭 브랜치로 승격됐고,
      // 하위는 독 없는 최상위로 남긴다(딥링크 보존 + 페어링·상세 풀스크린).
      // 정적 경로 'cameras/pair'를 ':cameraId'보다 먼저 등록 —
      // 'pair'가 cameraId로 오인 매칭되는 것을 방지.
      GoRoute(
        path: '/crecam/cameras/pair',
        builder: (context, state) => const CameraPairingScreen(),
      ),
      GoRoute(
        path: '/crecam/cameras/:cameraId',
        builder: (context, state) {
          final id = state.pathParameters['cameraId']!;
          return CameraDetailScreen(cameraId: id);
        },
      ),
      // 라이브 전체화면(가로, 영상만) — 홈·카메라 탭 확대 버튼의 목적지.
      GoRoute(
        path: '/crecam/cameras/:cameraId/live',
        builder: (context, state) {
          final id = state.pathParameters['cameraId']!;
          return CameraLiveFullscreenScreen(cameraId: id);
        },
      ),
      GoRoute(
        path: '/crecam/clips/:clipId',
        builder: (context, state) {
          final id = state.pathParameters['clipId']!;
          return ClipPlayerScreen(clipId: id);
        },
      ),
      GoRoute(
        path: '/crecam/motion-clips/:clipId',
        builder: (context, state) {
          final id = state.pathParameters['clipId']!;
          // extra = 재생 시작점(초, 하이라이트 play_from_sec). 없으면 0초부터.
          final extra = state.extra;
          return MotionClipPlayerScreen(
            clipId: id,
            playFromSec: extra is num ? extra.toDouble() : null,
          );
        },
      ),
      // 세로 재생목록 플레이어 (카메라 탭 재설계 T1) — extra = 재생목록 clip id
      // (List<String>) 또는 [ClipPlaylistArgs](재생목록 + 클립별 재생 시작점).
      // 딥링크는 extra가 없으니 단일 재생으로 열린다.
      GoRoute(
        path: '/crecam/player/:clipId',
        builder: (context, state) {
          final id = state.pathParameters['clipId']!;
          final extra = state.extra;
          if (extra is ClipPlaylistArgs) {
            return ClipPlaylistPlayerScreen(
              clipId: id,
              playlist: extra.playlist,
              playFromSec: extra.playFromSec,
              source: extra.source,
              cameraId: extra.cameraId,
              rangeStart: extra.rangeStart,
              rangeEndExclusive: extra.rangeEndExclusive,
              nextCursor: extra.nextCursor,
              hasMore: extra.hasMore,
              highlightBatchId: extra.highlightBatchId,
              feedFloor: extra.feedFloor,
            );
          }
          // 호출부가 List<String>을 넘기지만 dynamic 리스트로 와도 안전하게 거른다.
          final playlist =
              extra is List ? extra.whereType<String>().toList() : null;
          return ClipPlaylistPlayerScreen(clipId: id, playlist: playlist);
        },
      ),
      // 카메라 탭 엔트리 카드 목적지 (재설계 T3·T4).
      GoRoute(
        path: '/crecam/highlights',
        builder: (context, state) => const HighlightsScreen(),
      ),
      GoRoute(
        path: '/crecam/bookmarks',
        builder: (context, state) => const BookmarksScreen(),
      ),
      // 라이브 직접 녹화 재생(2026-10-01, 기기 안 파일). 일반 영상과 같은 세로
      // 플레이어(2026-10-21) — extra = 보관함 순서의 재생목록 항목 키
      // (`PlayerEntry.key`, 녹화는 `rec:<id>`). 없으면 녹화 한 건만.
      GoRoute(
        path: '/crecam/recordings/:id',
        builder: (context, state) {
          final extra = state.extra;
          return ClipPlaylistPlayerScreen(
            clipId: RecordingEntry(state.pathParameters['id']!).key,
            playlist: extra is List ? extra.whereType<String>().toList() : null,
          );
        },
      ),
      // 구 사육장 화면(`/smart-cage`)과 사육장 연동(`/enclosure-settings`)은 앱 안에서
      // 여는 곳이 없어 2026-11-21 라우트·화면을 지웠다. 제어는 홈, 기기·그룹 관리는
      // `/devices/*`·`/groups/*`가 맡는다.
      // 위키·검색 라우트는 2026-09-02 PRD 재설계로 제거(진입점 폐지).
      // lib/features/wiki/는 화면·출처 인프라를 지우고(2026-09-07 A6) 개체
      // 등록이 쓰는 데이터 계층(care_info·morph_genetics)만 남았다.
      GoRoute(
        path: '/error',
        builder: (context, state) => const ErrorScreen(),
      ),
      GoRoute(
        path: '/login',
        builder: (context, state) =>
            LoginScreen(initialEmail: state.uri.queryParameters['email']),
      ),
      // 비밀번호 재설정(UX-01) — 비로그인 공개. 코드 확인 뒤엔 복구 세션으로
      // 로그인 상태가 되지만 아래 redirect의 홈 이동 대상이 아니라 유지된다.
      GoRoute(
        path: '/forgot-password',
        builder: (context, state) => PasswordResetScreen(
            initialEmail: state.uri.queryParameters['email'] ?? ''),
      ),
      GoRoute(
        path: '/signup',
        builder: (context, state) => const SignupScreen(),
      ),
      buildDemoRoute(),
      GoRoute(
        path: '/verify-email',
        builder: (context, state) {
          final email = state.uri.queryParameters['email'] ?? '';
          return EmailVerificationScreen(email: email);
        },
      ),
      // 홈 헤더 [+] '개체 추가' 전용 최상위 라우트 — 브랜치 하위
      // `/my-pets/add`를 홈에서 push하면 셸 인덱스가 탭3으로 점프하고
      // 뒤로가기가 홈이 아닌 마이크레로 떨어진다(리뷰 2026-09-03).
      GoRoute(
          path: '/devices/add',
          builder: (context, state) => const DeviceAddFlowRoute()),
      // 네트워크 관리(2026-11-19, Figma 1913:6462) — 헤더 메뉴·신호 약함 모달·
      // 기기 상세·라이브 오프라인에서 연다. extra가 문자열이면 그 행 id(기기·
      // 카메라)를 미리 체크한다. 메뉴는 extra 없이 연다.
      GoRoute(
          path: '/devices/network',
          builder: (context, state) => DeviceAddFlowRoute(
              networkManage: NetworkManageRequest(preferredIds: {
            if (state.extra case final String id) id
          }))),
      // [Wi-Fi 바꾸기] — 옛 단일 대상 모드. 진입점은 모두 `/devices/network`로
      // 옮겼고, 실기기 확인 뒤 지운다(계획 Task 7).
      GoRoute(
          path: '/devices/wifi',
          builder: (context, state) => state.extra is WifiChangeTarget
              ? DeviceAddFlowRoute(wifiTarget: state.extra as WifiChangeTarget)
              : const ErrorScreen()),
      GoRoute(
          path: '/devices/manage',
          builder: (context, state) => const DeviceManagementScreen()),
      GoRoute(
          path: '/devices/:kind/:id',
          builder: (context, state) {
            final kind = ManagementKind.values
                .where((k) =>
                    k.name == state.pathParameters['kind'] &&
                    k != ManagementKind.pet)
                .firstOrNull;
            if (kind == null) return const ErrorScreen();
            return DeviceDetailScreen(
                kind: kind, itemId: state.pathParameters['id']!);
          }),
      GoRoute(
          path: '/device-groups/connect-camera',
          builder: (context, state) {
            final target = state.extra;
            return GroupEditorScreen(
                selectMembers: true,
                groupId: target is ({String? groupId, ManagementKey member})
                    ? target.groupId
                    : null,
                initialMember:
                    target is ({String? groupId, ManagementKey member})
                        ? target.member
                        : null);
          }),
      GoRoute(
          path: '/groups/new',
          builder: (context, state) => GroupEditorScreen(
              initialMember: state.extra is ManagementKey
                  ? state.extra as ManagementKey
                  : null)),
      GoRoute(
          path: '/groups/:id',
          builder: (context, state) =>
              GroupEditorScreen(groupId: state.pathParameters['id'])),
      GoRoute(
          path: '/groups/:groupId/choose-pet',
          builder: (context, state) => PairingPetSelectionScreen(
              groupId: state.pathParameters['groupId']!)),
      GoRoute(
        path: '/pet-add',
        builder: (context, state) => PetFormRoute(
            initialGroupId:
                state.extra is String ? state.extra as String : null),
      ),
      // 셸 밖 개체 상세·수정. 루트 화면(기기 관리·그룹 편집기)에서 셸 안
      // `/my-pets/:id`를 push하면 go_router가 셸 페이지를 한 번 더 만들어
      // `!keyReservation.contains(key)` 단언이 터지고, 그 예외가 내비게이터를
      // 잠가(`_debugLocked`) 이후 모든 뒤로가기가 죽는다(2026-09-16 시뮬 실측).
      // 탭 안에서는 계속 `/my-pets/...`, 루트에서는 이 경로를 쓴다.
      GoRoute(
        path: '/pets/:petId',
        builder: (context, state) =>
            PetDetailScreen(petId: state.pathParameters['petId'] ?? ''),
        routes: [
          GoRoute(
            path: 'edit',
            builder: (context, state) =>
                PetFormRoute(petId: state.pathParameters['petId'] ?? ''),
          ),
        ],
      ),
      GoRoute(
        path: '/profile',
        builder: (context, state) => const ProfileScreen(),
        routes: [
          // 마이 페이지 하위(Figma 1142:8859, 2026-09-16).
          GoRoute(
            path: 'community',
            builder: (context, state) => const CommunityProfileScreen(),
          ),
          // 커뮤니티 차단 관리 (Task 12)
          GoRoute(
            path: 'blocked',
            builder: (context, state) => const BlockedUsersScreen(),
          ),
          GoRoute(
            path: 'notifications',
            builder: (context, state) => const NotificationSettingsScreen(),
          ),
          // 사육장 기기 재시작 — 비상용 진입점(2026-10-04).
          GoRoute(
            path: 'device-reboot',
            builder: (context, state) => const DeviceRebootScreen(),
          ),
          GoRoute(
            path: 'account',
            builder: (context, state) => const AccountScreen(),
            routes: [
              GoRoute(
                path: 'password',
                builder: (context, state) => const PasswordChangeScreen(),
              ),
              GoRoute(
                path: 'withdraw',
                builder: (context, state) => const WithdrawScreen(),
              ),
            ],
          ),
        ],
      ),
      // 온습도 그래프 디자인 검토용. 실데이터로는 볼 수 없는 상태(마커 유무,
      // 밴드 폭, 좁은/넓은 구간)를 만들어 보는 자리다.
      GoRoute(
        path: '/dev/chart-lab',
        builder: (context, state) => const ChartLabScreen(),
      ),
      // UIUX 벤치마크 체험 랩 — 스펙: docs/design-lab-benchmark-specs.md
      // 테스트 유저 공개(비로그인, kPublicPaths): docs/design-test-rollout-plan.md
      // 구 경로 /dev/design-lab을 이 공개 경로로 교체(2026-08-14).
      GoRoute(
        path: '/design-test',
        builder: (context, state) => const DesignLabScreen(),
        routes: [
          GoRoute(
            path: 'a',
            builder: (context, state) => const VariantAShell(),
          ),
          GoRoute(
            path: 'b',
            builder: (context, state) => const VariantBShell(),
          ),
          // 글자 간격 Figma 대조용 임시 페이지 — 디버그 빌드 전용(2026-11-09).
          if (kDebugMode)
            GoRoute(
              path: 'text-check',
              builder: (context, state) => const TextSpacingCheckScreen(),
              routes: [
                GoRoute(
                  path: ':name',
                  builder: (context, state) =>
                      TextSpacingCheckPage(name: state.pathParameters['name']!),
                ),
              ],
            ),
        ],
      ),
      // PRD §3.4 자동 루틴 & 타이머 설정 — 풀스크린(탭 셸 밖) 모달. 통합제어가
      // 켜지면 새 화면이다: `?scope=bulk`는 일괄, `?device=<id>`는 그 사육장,
      // 없으면 현재 사육장(예약 알림·서버 푸시는 쿼리 없이 온다).
      GoRoute(
        path: '/home/routines',
        builder: (context, state) => Consumer(
          builder: (context, ref, _) => ref.watch(integratedControlProvider)
              ? IntegratedScheduleScreen(
                  bulk: state.uri.queryParameters['scope'] == 'bulk',
                  deviceId: state.uri.queryParameters['device'])
              : const RoutineSettingsScreen(),
        ),
      ),
      // 카드 홈의 순서 변경(Figma 2303:18329) — 셸 밖이라 독이 없다.
      GoRoute(
        path: kHomeOrderPath,
        builder: (context, state) => const HomeOrderScreen(),
      ),
      // 온습도 상세 (Figma §A.5·§A.6) — 홈 요약 카드 진입, 풀스크린 다이얼로그.
      // 비공개(kPublicPaths 미등록) — 온습도는 계정 종속 데이터다.
      GoRoute(
        path: '/env-detail',
        pageBuilder: (context, state) => const MaterialPage(
          fullscreenDialog: true,
          child: EnvDetailScreen(),
        ),
      ),
      GoRoute(
        path: '/notifications',
        builder: (context, state) => const NotificationCenterScreen(),
      ),
      // 환경설정(기기·카메라 설정) — 사육장 연동에서 분리(2026-09-08).
      GoRoute(
        path: '/env-settings',
        builder: (context, state) => const EnvSettingsScreen(),
      ),
      // v4 온습도 설정 묶음 — 비공개(kPublicPaths 미등록), 기기별 설정이다.
      buildTempHumidSettingRoute(),
      // 모듈 화면 설정 — 홈 '모듈 화면 설정' 줄에서 연다(기기별, 비공개).
      buildLcdSettingsRoute(),
    ],
  );
}

/// 4탭 셸 — B안(Flighty 전광판) 하단 고정 탭바(2026-08-14 저녁, A안 플로팅
/// 독 교체).
///
/// `extendBody: true`는 유지한다 — Scaffold가 body의 `MediaQuery.padding.bottom`
/// 에 탭바 높이(홈 인디케이터 포함)를 더해주고, 각 탭 스크롤 뷰는
/// `glassDockListPadding`으로 그 패딩을 소비해 마지막 항목이 바에 가려지지
/// 않는다(padding을 안 준 ListView는 자동, CustomScrollView는 직접). 바는
/// 불투명이라 뒤로 비치는 건 없지만, 인셋 계약을 한 곳(`GlassDock`)이 소유하게
/// 두는 편이 안전하다.
///
/// 네비게이션 로직(goBranch·initialLocation)은 NavigationBar 시절 그대로다 —
/// 표면만 [GlassDock]으로 바뀌었다.
class _ScaffoldWithBottomNav extends ConsumerWidget {
  final StatefulNavigationShell navigationShell;

  /// 셸 안의 현재 경로.
  final String path;

  const _ScaffoldWithBottomNav(
      {required this.navigationShell, required this.path});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // 카메라 탭 영상 선택 모드엔 탭바 자리를 선택 동작 바가 쓴다(Figma 1497:13355).
    // 카메라 탭을 보고 있을 때만 — 알림·딥링크로 다른 탭에 가면 탭바가 돌아와야
    // 한다(선택은 카메라 탭에 남는다).
    final onCameraTab =
        navigationShell.currentIndex == kHomeTabPaths.indexOf(kCameraTabPath);
    final selecting = onCameraTab &&
        ref.watch(clipSelectionProvider(ClipSelectionScope.feed)
            .select((s) => s.active));
    // 카드 홈에는 탭바가 없다(R26). 다른 탭은 카드에서 연 기존 홈의 탭바로 간다.
    final onCardHome = path == kHomeTabPaths.first &&
        ref.watch(showsCardHomeProvider);
    return Scaffold(
      extendBody: true,
      body: navigationShell,
      // 바 자체가 SafeArea(bottom)를 안고 있다 — 여기서 또 감싸면 인셋이 두 번 든다.
      bottomNavigationBar: selecting || onCardHome
          ? null
          : GlassDock(
              currentIndex: navigationShell.currentIndex,
              onSelected: (index) {
                navigationShell.goBranch(
                  index,
                  initialLocation: index == navigationShell.currentIndex,
                );
              },
              // 독 항목은 탭 테이블(tab_branches.dart)에서 파생한다 —
              // 여기 인라인으로 나열하면 경로·라벨과 3중 병렬이 된다.
              items: [
                for (var i = 0; i < kHomeTabPaths.length; i++)
                  GlassDockItem(
                    iconAsset: kHomeTabIconAssets[i],
                    label: kHomeTabLabelKeys[i].tr(),
                  ),
              ],
            ),
    );
  }
}
