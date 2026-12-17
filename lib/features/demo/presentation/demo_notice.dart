import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../shared/widgets/viva_modal.dart';

/// 가입 유도 모달의 [회원가입] 버튼 키.
const demoSignupCtaKey = Key('demo-signup-cta');

/// 데모에서 누른 제어는 화면에서만 바뀐다는 안내(스낵바).
///
/// 데모에는 제어 시트가 없어 스낵바가 시트 뒤에 가려지지 않는다
/// (`.claude/rules/cage-control.md` 스낵바 금지는 시트 위 안내 얘기다).
void showDemoNotice(BuildContext context) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text('demo_notice_not_sent'.tr())));
}

/// 계정이 필요한 동작(글쓰기·기기 추가·편집·계정)을 누르면 띄우는 가입 유도.
///
/// [회원가입]은 데모를 떠나 로그인 화면 위에 가입 화면을 연다 — 가입 화면의
/// '이미 계정이 있으신가요?'(pop)가 로그인으로 돌아가게.
Future<void> showDemoSignupModal(BuildContext context) async {
  // 모달이 닫힌 뒤 이 화면이 사라질 수 있어 라우터를 먼저 잡는다.
  final router = GoRouter.of(context);
  final signup = await showVivaModal(
    context,
    message: 'demo_signup_title'.tr(),
    detail: 'demo_signup_body'.tr(),
    confirmLabel: 'demo_signup_cta'.tr(),
    cancelLabel: 'common_cancel'.tr(),
    confirmKey: demoSignupCtaKey,
  );
  if (!signup) return;
  router.go('/login');
  router.push('/signup');
}
