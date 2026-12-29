import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'core/network/connectivity_provider.dart';
import 'core/router/app_router.dart';
import 'core/theme/android_top_inset.dart';
import 'core/theme/app_text_scaler.dart';
import 'core/theme/app_theme.dart';
import 'core/theme/theme_mode_provider.dart';
import 'features/app_update/presentation/app_update_gate.dart';
import 'features/home/presentation/fan_timer_resync_observer.dart';
import 'features/my_cage/presentation/lcd_name_sync_observer.dart';
import 'features/my_cage/presentation/live_recording_upload_queue.dart';
import 'features/notification/presentation/push_lifecycle_observer.dart';
import 'shared/widgets/dismiss_keyboard_on_tap.dart';
import 'shared/widgets/offline_banner.dart';

class App extends ConsumerWidget {
  const App({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final router = ref.watch(routerProvider);
    // 직접 녹화 업로드 대기열을 앱 시작부터 살려 둔다 — 로그인 상태면 남은
    // 녹화를 올리고, 계정이 바뀌면 새로 만들어진다. listen이라 App은 다시
    // 그리지 않는다.
    ref.listen(liveRecordingUploadQueueProvider, (_, __) {});

    return MaterialApp.router(
      title: 'app_name'.tr(),
      debugShowCheckedModeBanner: false,
      // 다크/라이트 2벌(2026-08-14 오후 — 오전의 전역 다크 고정을 철회).
      // 솔리드 문법은 같고 값만 반전한다(`GlassPalette`). 모드는 프로필의
      // "화면 모드"(시스템/라이트/다크)로 고르고 Hive에 남는다.
      // 다크는 당분간 꺼 둔다(`kDarkModeEnabled`, 2026-10-19) — 라이트 고정.
      theme: AppTheme.light,
      darkTheme: AppTheme.dark,
      themeMode:
          kDarkModeEnabled ? ref.watch(themeModeProvider) : ThemeMode.light,
      routerConfig: router,
      builder: (context, child) {
        // 노치가 없는 안드로이드는 위쪽 안전 영역을 16~24px 넓힌다.
        final mq =
            withAndroidTopInset(MediaQuery.of(context), defaultTargetPlatform);
        final online = ref.watch(connectivityProvider).valueOrNull ?? true;
        return MediaQuery(
          // Figma 크기 그대로 × 휴대폰 글자 크기 설정(최대 2배, UX-06).
          data: mq.copyWith(textScaler: AppTextScaler(mq.textScaler)),
          // 앱 열 때(콜드 스타트·복귀) 팬 타이머 알림을 commands 이력과
          // 재동기화 — 다른 폰에서 취소된 타이머의 유령 알림을 내린다.
          child: PushLifecycleObserver(
            router: router,
            // 업데이트 안내 — 강제는 redirect(`/update-required`), 권장은
            // 루트 Navigator 확인 창. 화면을 덮지 않는다.
            child: AppUpdateGate(
              router: router,
              child: FanTimerResyncObserver(
                // 이름을 바꾼 뒤 LCD가 아직 못 따라온 사육장을 앱을 켤 때와
                // 복귀할 때 맞춘다(주기 확인 없음). 로그아웃·둘러보기면
                // 아무것도 하지 않는다.
                child: LcdNameSyncObserver(
                  // 입력칸 바깥 탭 = 키보드 닫기(전 화면 공통).
                  child: DismissKeyboardOnTap(
                    child: Stack(
                      children: [
                        child!,
                        // 연결이 끊겨도 화면을 덮지 않는다 — 위쪽 안내만(UX-05).
                        if (!online)
                          Positioned(
                            left: 0,
                            right: 0,
                            top: 0,
                            child: OfflineBanner(
                              onRetry: () =>
                                  ref.invalidate(connectivityProvider),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
      localizationsDelegates: context.localizationDelegates,
      supportedLocales: context.supportedLocales,
      locale: context.locale,
    );
  }
}
