import 'dart:async';

import 'package:clock/clock.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';
import '../../../../shared/widgets/figma_icon.dart';
import '../../../../shared/widgets/floating_cta_inset.dart';

import '../../../../core/theme/glass_palette.dart';
import '../../../auth/presentation/auth_providers.dart';
import '../../data/lcd_text_store.dart';
import '../../data/redesign_group_repository.dart';
import '../../domain/lcd_text.dart';
import '../../domain/redesign_management.dart';
import '../device_management_controller.dart';
import '../lcd_name_sync_providers.dart';
import '../management_colors.dart';
import '../supabase_module_providers.dart';
import 'device_setting_sheet.dart';
import 'management_widgets.dart';

/// 사육장 이름 규칙과 같다(`validateManagementName`, 2026-12-18 D1).
const _maxLcdTextLength = 10;

// 화면 인스턴스마다 전송 잠금을 격리하고 닫힐 때 해제한다.
final _lcdSendingProvider =
    StateProvider.autoDispose.family<bool, Object>((ref, sheet) => false);

final lcdTextStoreProvider =
    Provider<LcdTextStore>((ref) => const HiveLcdTextStore());

/// 문구를 기억하는 계정 — 계정 id만 감시한다(인증 provider stale 방지 규칙).
final lcdTextAccountProvider = Provider<String?>(
    (ref) => ref.watch(currentUserProvider.select((u) => u?.id)));

/// 이 폰이 마지막으로 **성공 전송한** 문구(기기별, 이 폰에 저장 — [LcdTextStore],
/// 2026-10-06). 서버 확정값(`devices.lcd_text`, 2026-10-07)을 모를 때만 쓰는
/// 대체값이다 — 화면은 [lcdDisplayTextProvider]를 본다.
final lastLcdTextProvider =
    StreamProvider.autoDispose.family<String?, String>((ref, deviceId) {
  final account = ref.watch(lcdTextAccountProvider);
  if (account == null) return Stream.value(null);
  return ref.watch(lcdTextStoreProvider).watch(account, deviceId);
});

/// 방금 보낸 문구(세션 메모리) — 기기 ACK가 서버 값으로 돌아오기 전 1~2초를
/// 메운다.
final lcdPendingProvider =
    StateProvider.family<PendingLcdText?, String>((ref, deviceId) => null);

/// 홈 "LCD 표시" 줄·LCD 입력칸에 보일 문구. null이면 아는 문구가 없다(호출측이
/// 기기 ID로 채운다). 우선순위는 [resolveLcdText].
final lcdDisplayTextProvider =
    Provider.autoDispose.family<String?, String>((ref, deviceId) {
  final server = ref.watch(deviceLinkStatusProvider(deviceId)
          .select((s) => s.valueOrNull?.lcd)) ??
      DeviceLcdText.unknown;
  final pending = ref.watch(lcdPendingProvider(deviceId));
  final account = ref.watch(lcdTextAccountProvider);
  // 스트림 첫 값 전에도 입력칸 처음 값이 맞도록 동기 조회로 메운다.
  final phone = ref.watch(lastLcdTextProvider(deviceId)).valueOrNull ??
      (account == null
          ? null
          : ref.watch(lcdTextStoreProvider).load(account, deviceId));
  final now = clock.now();
  if (pending != null) {
    // 30초 안에 ACK가 안 오면 서버 값으로 돌아가도록 다시 계산한다.
    final left = kLcdPendingWindow - now.difference(pending.sentAt);
    if (left > Duration.zero) {
      final timer = Timer(left, ref.invalidateSelf);
      ref.onDispose(timer.cancel);
    }
  }
  return resolveLcdText(
      server: server, pending: pending, phone: phone, now: now);
});

/// LCD 문구 입력 화면 열기 (2026-08-14 핸드오프 §3 → 2026-09-16 P08 전체 화면).
///
/// 진입점은 모듈 화면 설정 화면의 '화면 표시 문구' 줄이다(2026-11-03 — 전엔
/// 홈 LCD 로우에서 바로 열었다). 완료하면 그 화면으로 돌아간다. 대상은 그
/// 화면의 기기(홈 현재 세트의 제어 기기). `lcd_bitmap/lcd_clear`가 차트 마커에서 제외되는
/// 규칙은 그대로다(액추에이터 동작이 아님).
///
/// 2026-12-18부터 이 화면은 사육장 이름 편집기다 — LCD 문구 = 홈 이름(그룹
/// 안이면 그룹 이름, 밖이면 기기 이름). 이름을 저장한 뒤 LCD는
/// [lcdNameSyncProvider] 대기열이 맞춘다(기기가 꺼져 있어도 저장한다, D3).
Future<void> showLcdSheet(
  BuildContext context,
  WidgetRef ref,
  String deviceId,
) {
  // 탭 셸 밖(루트)으로 띄운다 — 원본 1081:3160은 전체 화면이고 독이 없다
  // (시뮬 확인 2026-09-16: 탭 내비게이터로 띄우면 독이 남는다).
  // builder 안에서 호출자 [ref]를 읽지 말 것 — 라우트는 다시 그려질 때마다
  // builder를 부르는데, 그때 홈 줄이 사라졌으면 앱 전체가 오류 화면이 된다
  // (2026-10-07 네트워크 복귀 뒤 실측). 화면이 자기 ref로 읽는다.
  return Navigator.of(context, rootNavigator: true).push<void>(
      MaterialPageRoute(
          builder: (_) => _LcdScreen(deviceId: deviceId)));
}

/// Figma 1081:3160 — 헤더 44(뒤로 + 제목 16/700), 모듈 그림 345×171 y118,
/// 안내 16/500 #626262 y305, 입력 369×65 y359(글자 x29, 카운터 N/10 우 17),
/// 완료 CTA y696(키보드 위 36). 기본값 복원은 기존 기능이라 y752 텍스트
/// 버튼으로 두되 키보드가 있으면 숨긴다(노출 위치는 결정 목록).
class _LcdScreen extends ConsumerStatefulWidget {
  const _LcdScreen({required this.deviceId});

  final String deviceId;

  @override
  ConsumerState<_LcdScreen> createState() => _LcdScreenState();
}

/// 이 기기 LCD가 따라야 할 이름과 그 주인. 인벤토리가 없거나(불러오는 중·
/// 실패) 주인을 못 찾으면 null — 그때 완료는 비활성이다.
typedef _LcdNameTarget = ({
  ManagementInventory inventory,
  LcdNameOwner owner,
  String name,
});

_LcdNameTarget? _targetOf(ManagementInventory? inv, String deviceId) {
  if (inv == null) return null;
  final owner = lcdNameOwnerOf(inv, deviceId);
  if (owner == null) return null;
  final name = ownerName(inv, owner);
  if (name == null) return null;
  return (inventory: inv, owner: owner, name: name);
}

class _LcdScreenState extends ConsumerState<_LcdScreen> {
  // 원본 1081:3160의 입력칸은 회색 예시가 아니라 **채워진 값**이다 — 주인의
  // 현재 이름을 인벤토리가 처음 도착했을 때 한 번 채운다.
  final _text = TextEditingController();
  final _identity = Object();
  bool _filled = false;

  /// 그룹 저장 멱등 키. 같은 입력으로 다시 시도하면 같은 키를 쓰고, 입력이
  /// 바뀌면 새로 만든다.
  String? _requestId;
  String? _requestText;

  @override
  void initState() {
    super.initState();
    // 이미 불러온 인벤토리가 있으면 즉시, 아니면 도착할 때 한 번 채운다.
    ref.listenManual<AsyncValue<ManagementInventory>>(
        managementInventoryProvider, (_, next) => _fillOnce(next.valueOrNull),
        fireImmediately: true);
    // 프로그램 입력(controller.text=)도 완료 버튼 활성 판정에 반영한다.
    _text.addListener(_onTextChanged);
  }

  void _fillOnce(ManagementInventory? inv) {
    if (_filled) return;
    // 불러오기 실패·주인 없음이면 다시 불러온 뒤 채운다.
    final name = _targetOf(inv, widget.deviceId)?.name;
    if (name == null) return;
    _filled = true;
    // 불러오는 동안 사용자가 먼저 입력했으면 덮지 않는다.
    if (_text.text.isEmpty) _text.text = name;
  }

  void _onTextChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _text.removeListener(_onTextChanged);
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final glass = context.glass;
    final sending = ref.watch(_lcdSendingProvider(_identity));
    final last = ref.watch(lcdDisplayTextProvider(widget.deviceId));
    final inventory = ref.watch(managementInventoryProvider);
    final target = _targetOf(inventory.valueOrNull, widget.deviceId);
    // 이름을 못 불러왔으면(실패, 또는 불러왔는데 이 기기의 이름 주인이 없음)
    // 완료가 왜 꺼져 있는지 알리고 다시 불러오게 한다(2026-12-18 리뷰).
    final loadFailed = !inventory.isLoading &&
        (inventory.hasError || (inventory.hasValue && target == null));
    final typed = _text.text.trim();
    // 이름도 그대로고 LCD도 이미 그 이름이면 할 일이 없다. 기기가 꺼져
    // 있어도 이름은 저장한다(D3) — LCD는 켜진 걸 알아채면 대기열이 보낸다.
    final nothingToDo = target != null &&
        typed == target.name.trim() &&
        (last?.trim() ?? '') == target.name.trim();
    final keyboard = MediaQuery.viewInsetsOf(context).bottom > 0;
    // 완료 버튼이 목록 바닥에서 차지하는 높이(키보드 위 36 / 하단 66 + 56).
    final ctaReserved = (keyboard ? 36.0 : 66.0) + 56;
    return Scaffold(
        backgroundColor: glass.surfaceHeader,
        body: SafeArea(
            child: Column(children: [
          Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: ManagementTopBar(
                  title: 'lcd_screen_title'.tr(),
                  onBack: sending ? () {} : () => Navigator.of(context).pop())),
          Expanded(
              child: Stack(children: [
            SingleChildScrollView(
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                padding: EdgeInsets.fromLTRB(12, 12, 12, ctaReserved + 16),
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // 모듈 그림 345×171 @x24 (Figma 1081:3474, x3 PNG).
                      const Center(
                          child: Image(
                              key: Key('lcd_illustration_slot'),
                              image: FigmaImages.lcdModule,
                              width: 345,
                              height: 171,
                              fit: BoxFit.contain)),
                      const SizedBox(height: 16),
                      Text('lcd_screen_description'.tr(),
                          textAlign: TextAlign.center,
                          style: managementStyle(context,
                                  color: glass.bodySecondary)
                              .copyWith(height: 19.09375 / 16)),
                      // 꺼짐 안내(lcd_offline_note)는 2026-12-18 D9로 숨겼다 —
                      // 꺼져 있어도 이름은 저장되고 LCD가 뒤따른다(D3).
                      if (loadFailed) ...[
                        const SizedBox(height: 8),
                        Row(
                            key: const Key('lcd_name_load_failed'),
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Flexible(
                                  child: Text('lcd_settings_load_failed'.tr(),
                                      textAlign: TextAlign.center,
                                      style: managementStyle(context,
                                          size: 14,
                                          color: Theme.of(context)
                                              .colorScheme
                                              .error))),
                              TextButton(
                                  key: const Key('lcd_name_retry'),
                                  onPressed: () => ref.invalidate(
                                      managementInventoryProvider),
                                  child: Text('retry'.tr())),
                            ]),
                      ],
                      const SizedBox(height: 16),
                      Container(
                          key: const Key('lcd_field'),
                          constraints: const BoxConstraints(minHeight: 65),
                          decoration: BoxDecoration(
                              color: ManagementColors.nameField(context),
                              border: Border.all(color: glass.border),
                              borderRadius: BorderRadius.circular(12)),
                          padding: const EdgeInsets.only(left: 16, right: 16),
                          child: Row(children: [
                            Expanded(
                                child: TextField(
                                    key: const Key('lcd_text_field'),
                                    controller: _text,
                                    // 아래 안내 한 줄(8 + 15)까지 버튼 위로 올린다.
                                    scrollPadding:
                                        FloatingCtaInset.scrollPadding(
                                            ctaReserved,
                                            gap: 48 + 8 + 15),
                                    // 사육장 이름이다(이름 규칙 10자·중복
                                    // 금지). 공백도 입력 한도에 포함한다.
                                    maxLength: _maxLcdTextLength,
                                    readOnly: sending,
                                    style: managementStyle(context,
                                        color: glass.textPrimary),
                                    decoration: const InputDecoration(
                                        // 원본에 예시 문구가 없다 — 처음 값은
                                        // 사육장 이름이다.
                                        counterText: '',
                                        border: InputBorder.none,
                                        enabledBorder: InputBorder.none,
                                        focusedBorder: InputBorder.none,
                                        filled: false))),
                            const SizedBox(width: 8),
                            ValueListenableBuilder<TextEditingValue>(
                                valueListenable: _text,
                                builder: (context, value, _) => Text(
                                    '${value.text.characters.length}/$_maxLcdTextLength',
                                    key: const Key('lcd_counter'),
                                    style: managementStyle(context,
                                        color: glass.textTertiary))),
                          ])),
                      // Figma 1659:5764 — 입력칸 아래 8(y432) x24 12/500.
                      // 중복 검사는 완료를 누를 때 스낵바로 한다(이 줄과
                      // 설명 문구는 그대로 — 2026-12-18 D6).
                      const SizedBox(height: 8),
                      Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          child: Text('lcd_text_unique_hint'.tr(),
                              key: const Key('lcd_unique_hint'),
                              style: managementStyle(context,
                                  size: 12, color: glass.textTertiary))),
                    ])),
            Positioned(
                left: 12,
                right: 12,
                // 원본 1081:3160 — 완료 단독 y696(세이프 66 위), 키보드 위 36.
                // 기본값 복원 버튼은 원본에 없어 제거(2026-09-16 사용자 결정).
                bottom: keyboard ? 36 : 66,
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  SizedBox(
                      width: double.infinity,
                      height: 56,
                      child: FilledButton(
                          key: const Key('lcd_apply'),
                          onPressed: sending ||
                                  typed.isEmpty ||
                                  target == null ||
                                  nothingToDo
                              ? null
                              : _send,
                          style: FilledButton.styleFrom(
                              backgroundColor: glass.textPrimary,
                              disabledBackgroundColor: glass.border,
                              foregroundColor:
                                  ManagementColors.buttonForeground(context),
                              disabledForegroundColor:
                                  ManagementColors.buttonForeground(context),
                              shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(12)),
                              textStyle: managementStyle(context,
                                      size: 18, weight: FontWeight.w600)
                                  .copyWith(height: 28 / 18)),
                          child: Text('lcd_done'.tr()))),
                ])),
          ])),
        ])));
  }

  Future<void> _send() async {
    if (!mounted) return;
    final sending = ref.read(_lcdSendingProvider(_identity).notifier);
    if (sending.state) return;
    final target = _targetOf(
        ref.read(managementInventoryProvider).valueOrNull, widget.deviceId);
    if (target == null) return;
    final (:inventory, :owner, :name) = target;
    // 자르지 않는다 — 10자 규칙 전에 만든 긴 이름을 그대로 두고 완료하면
    // 이름은 건드리지 않고 LCD만 맞춘다. 바꾼 이름이 10자를 넘으면 아래
    // 검증(management_name_length)이 막는다(2026-12-18 리뷰).
    final text = _text.text.trim();
    final renamed = text != name.trim();
    if (renamed) {
      // 이름 규칙(10자·중복)은 완료할 때 스낵바로 알린다 — 입력칸 아래
      // 안내와 설명 문구는 바꾸지 않는다(D6).
      final error = validateManagementName(
          text,
          switch (owner) {
            GroupOwner(:final groupId) => inventory.groups
                .where((g) => g.id != groupId)
                .map((g) => g.name),
            ItemOwner(:final key) => inventory.deviceNames(excluding: key),
          });
      if (error != null) {
        ScaffoldMessenger.maybeOf(context)
            ?.showSnackBar(SnackBar(content: Text(error.tr())));
        return;
      }
    }
    sending.state = true;
    if (_requestText != text) {
      _requestText = text;
      _requestId = const Uuid().v4();
    }
    final requestId = _requestId!;
    final repo = ref.read(redesignGroupRepositoryProvider);
    final lcdSync = ref.read(lcdNameSyncProvider);
    // 성공하면 화면이 닫힌다 — 그 뒤에 부를 콜백은 미리 잡아 둔다.
    final mutationCompleted = ref.read(managementMutationCompletedProvider);
    final pending = ref.read(lcdPendingProvider(widget.deviceId).notifier);
    final baseline = ref
        .read(deviceLinkStatusProvider(widget.deviceId))
        .valueOrNull
        ?.lcd
        .updatedAt;
    final ok = await submitAndClose(
      context,
      () async {
        if (renamed) {
          if (repo == null) {
            throw const ManagementFailure('management_auth_changed');
          }
          switch (owner) {
            case GroupOwner(:final groupId):
              final group = inventory.group(groupId);
              if (group == null) {
                throw const ManagementFailure('management_save_failed');
              }
              await repo.saveGroup(
                  GroupEditDraft.existing(group, inventory)
                      .copy(name: text, useDefaultName: false),
                  requestId: requestId);
            case ItemOwner(:final key):
              // 그룹 밖 허브면 key가 카메라 행이다(서버가 짝 이름을 함께 바꾼다).
              await repo.rename(key, text);
          }
        }
        // 이름은 저장됐다 — LCD는 대기열이 기기가 받을 수 있을 때 맞춘다
        // (기다리지 않는다, D7). 화면이 LCD로 직접 보내지 않는다.
        unawaited(lcdSync.request(widget.deviceId, owner));
        // 홈 "LCD 표시" 줄이 ACK 전 1~2초를 메우는 데 쓴다.
        pending.state =
            PendingLcdText(text, sentAt: clock.now(), baseline: baseline);
        // 이 폰 기록([LcdTextStore], "마지막으로 성공 전송한 문구")에는 쓰지
        // 않는다 — 아직 LCD에 가지 않았을 수 있다(꺼짐, 2026-12-18 리뷰).
      },
      successKey: 'lcd_sent',
      failureKey: 'lcd_name_failed',
    );
    // 이름이 바뀐 경우만 목록·홈을 다시 읽는다(LCD만 맞추면 바뀐 데이터가 없다).
    if (ok && renamed) mutationCompleted();
    if (!ok && mounted) sending.state = false;
  }
}
