import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../core/theme/glass_palette.dart';
import '../../../core/theme/viva_colors.dart';
import '../../../shared/widgets/figma_icon.dart';
import '../../../shared/widgets/floating_cta_inset.dart';
import '../../../shared/widgets/viva_check_row.dart';
import '../../../shared/widgets/viva_text_field.dart';
import '../data/auth_repository.dart';
import '../data/login_prefs_repository.dart';

/// 로그인 — Figma `Login` 1133:5712·1134:6114·1134:6259·1134:6472·1134:6617.
///
/// 393 프레임 기준: 로고 200×48.6 y98(안전영역 62 + 36) → 32 → 아이디 → 24 →
/// 비밀번호 → 12 → 체크 행(자동 로그인 · 오른쪽 비밀번호 규칙 오류) →
/// 플로팅 CTA 369×56 y696(하단 100), 키보드가 열리면 키보드 위 12.
/// CTA는 두 칸이 모두 채워졌을 때만 켜진다(비어 있으면 `#E3E3E3`).
/// **Figma 이탈(2026-12-17, 둘러보기):** 가입 링크 아래 '둘러보기'(높이 44)를
/// 두고 CTA·가입 링크를 함께 44 올린다(CTA y652 · 가입 y708 · 둘러보기 y764).
/// Figma엔 둘러보기 자리가 없고, 가입 링크 아래로는 안전영역까지 10pt뿐이다.
///
/// 검증(계획 B5): 아이디는 이메일 형식, 비밀번호는 6자 이상만 막는다 —
/// 기존 계정의 비밀번호가 "영문+숫자+특수문자 6~12자" 규칙을 만족한다는 보장이
/// 없어 로그인에서 그 규칙을 강제하면 잠긴다(규칙은 가입 화면 몫). 2026-10-01
/// UX-07: 로그인 힌트·오류에서도 가입 규칙 문구를 빼고 "가입할 때 정한 비밀번호"를
/// 묻는다(기존 비밀번호가 규칙과 다르면 틀렸다고 오해했다). 서버 인증 실패도
/// 같은 자리에 적는다. 체크 행 아래에 비밀번호 재설정 진입점(UX-01).
class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({super.key, this.initialEmail});

  /// 비밀번호 재설정에서 돌아올 때 그 이메일을 채운다(없으면 마지막 로그인 이메일).
  final String? initialEmail;

  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _passwordFocus = FocusNode();
  bool _isLoading = false;
  bool _obscurePassword = true;
  bool _autoLogin = true;
  String? _emailError;
  String? _passwordError;

  static final _emailPattern = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');

  /// 가입 링크 아래 '둘러보기' 줄 높이(Figma 이탈, 클래스 doc).
  static const double _browseHeight = 44;

  @override
  void initState() {
    super.initState();
    final prefs = ref.read(loginPrefsProvider);
    _emailController.text = widget.initialEmail ?? prefs.lastEmail ?? '';
    _autoLogin = prefs.autoLogin;
    // 고치기 시작하면 **그 칸의** 오류만 지운다(다른 칸 오류는 유지 — 리뷰
    // 2026-09-16). CTA 활성도 글자 수에 달려 있어 매 입력마다 다시 그린다.
    _emailController.addListener(() => setState(() => _emailError = null));
    _passwordController
        .addListener(() => setState(() => _passwordError = null));
  }

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    _passwordFocus.dispose();
    super.dispose();
  }

  bool get _canSubmit =>
      !_isLoading &&
      _emailController.text.trim().isNotEmpty &&
      _passwordController.text.isNotEmpty;

  bool _validate() {
    final email = _emailController.text.trim();
    final password = _passwordController.text;
    setState(() {
      _emailError =
          _emailPattern.hasMatch(email) ? null : 'login_email_invalid'.tr();
      _passwordError =
          password.length >= 6 ? null : 'login_password_too_short'.tr();
    });
    return _emailError == null && _passwordError == null;
  }

  Future<void> _login() async {
    if (!_canSubmit || !_validate()) return;
    FocusScope.of(context).unfocus();
    setState(() => _isLoading = true);
    // await 뒤에 ref를 쓰지 않도록 먼저 잡는다(화면이 떠날 수 있다).
    final prefs = ref.read(loginPrefsProvider);
    final auth = ref.read(authRepositoryProvider);
    final autoLogin = _autoLogin;
    try {
      final email = _emailController.text.trim();
      await auth.signIn(email: email, password: _passwordController.text);
      await prefs.save(email: email, autoLogin: autoLogin);
      if (mounted) context.go('/home');
    } on AuthException catch (e) {
      if (!mounted) return;
      setState(() => _passwordError = _messageFor(e));
    } catch (_) {
      if (!mounted) return;
      setState(() => _passwordError = 'login_failed_generic'.tr());
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  /// 하단 링크로 나간다. 키보드만 닫으면(안드로이드 뒤로가기) 입력칸 포커스가
  /// 남아, 돌아올 때 복원되며 키보드가 저절로 열린다 — 나가기 전에 포커스를 뗀다.
  void _leaveTo(String path) {
    FocusManager.instance.primaryFocus?.unfocus();
    context.push(path);
  }

  /// Supabase 오류를 한글로. 자격 증명 오류(400)만 구분하고 나머지는 일반 문구.
  static String _messageFor(AuthException e) {
    final code = e.statusCode;
    final msg = e.message.toLowerCase();
    if (code == '400' || msg.contains('invalid login credentials')) {
      return 'login_invalid_credentials'.tr();
    }
    if (msg.contains('email not confirmed')) {
      return 'login_email_not_confirmed'.tr();
    }
    return 'login_failed_generic'.tr();
  }

  @override
  Widget build(BuildContext context) {
    final glass = context.glass;
    // Scaffold 안에서는 viewInsets가 제거되므로 여기서 읽는다.
    final keyboardOpen = MediaQuery.viewInsetsOf(context).bottom > 0;
    final safeBottom = MediaQuery.paddingOf(context).bottom;
    // Figma: 키보드 없을 때 CTA 하단이 화면 아래 100(752/852)이고 그 아래 56에
    // 가입 링크가 붙는다(다른 화면의 y752 보조 행과 같은 자리). 키보드 위 12.
    // 둘러보기(44)는 가입 링크 아래 그 자리(바닥 기준은 그대로)에 들어가고,
    // 바닥에 붙은 Column이 44 커지면서 CTA·가입 링크가 함께 44 올라간다
    // (Figma 이탈, 클래스 doc).
    final ctaBottom = keyboardOpen
        ? 12.0
        : (100.0 - safeBottom - 56).clamp(10.0, double.infinity);
    final passwordErrorInRow = _passwordError;
    // CTA(+ 키보드 없을 때 가입 링크·둘러보기)가 목록 바닥에서 차지하는 높이.
    final ctaReserved =
        ctaBottom + 56 + (keyboardOpen ? 0 : 56 + _browseHeight);

    return Scaffold(
      backgroundColor: glass.surfaceHeader,
      body: SafeArea(
        child: Stack(children: [
          AutofillGroup(
            child: ListView(
              padding: EdgeInsets.fromLTRB(12, 36, 12, ctaReserved + 24),
              children: [
                Center(
                  child: Image.asset(
                    'assets/images/logo_vivanaut_wordmark.png',
                    key: const ValueKey('login-logo'),
                    width: 200,
                    height: 48.64,
                    fit: BoxFit.contain,
                  ),
                ),
                const SizedBox(height: 32),
                VivaTextField(
                  fieldKey: const ValueKey('login-email'),
                  label: 'login_id_label'.tr(),
                  controller: _emailController,
                  hintText: 'login_id_hint'.tr(),
                  errorText: _emailError,
                  keyboardType: TextInputType.emailAddress,
                  textInputAction: TextInputAction.next,
                  autofillHints: const [AutofillHints.username],
                  scrollPadding: FloatingCtaInset.scrollPadding(ctaReserved),
                  onSubmitted: (_) => _passwordFocus.requestFocus(),
                ),
                VivaTextField(
                  fieldKey: const ValueKey('login-password'),
                  label: 'auth_password'.tr(),
                  controller: _passwordController,
                  focusNode: _passwordFocus,
                  hintText: 'login_password_rule'.tr(),
                  errorText: passwordErrorInRow,
                  showErrorBelow: false,
                  obscureText: _obscurePassword,
                  keyboardType: TextInputType.visiblePassword,
                  textInputAction: TextInputAction.done,
                  autofillHints: const [AutofillHints.password],
                  scrollPadding: FloatingCtaInset.scrollPadding(ctaReserved),
                  onSubmitted: (_) => _login(),
                  gapBelow: 12,
                  suffix: GestureDetector(
                    key: const ValueKey('login-password-visibility'),
                    behavior: HitTestBehavior.opaque,
                    onTap: () =>
                        setState(() => _obscurePassword = !_obscurePassword),
                    child: Semantics(
                      button: true,
                      label: (_obscurePassword
                              ? 'login_show_password'
                              : 'login_hide_password')
                          .tr(),
                      child: FigmaIcon.tinted(
                          _obscurePassword
                              ? 'redesign_v2/visibility'
                              : 'redesign_v2/visibility_off',
                          size: 24,
                          color: glass.deviceOff),
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: SizedBox(
                    height: 24,
                    child: Row(children: [
                      VivaCheckRow(
                          key: const ValueKey('login-auto-login'),
                          label: 'login_auto_login'.tr(),
                          value: _autoLogin,
                          onChanged: (v) => setState(() => _autoLogin = v)),
                      const SizedBox(width: 8),
                      if (passwordErrorInRow != null)
                        Expanded(
                          child: Semantics(
                            liveRegion: true,
                            child: Text(passwordErrorInRow,
                                key: const ValueKey('login-password-error'),
                                textAlign: TextAlign.right,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: vivaFieldErrorText(context)),
                          ),
                        ),
                    ]),
                  ),
                ),
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton(
                    key: const ValueKey('login-forgot-password'),
                    onPressed: () {
                      final email = _emailController.text.trim();
                      context.push(email.isEmpty
                          ? '/forgot-password'
                          : '/forgot-password?email=${Uri.encodeComponent(email)}');
                    },
                    style: TextButton.styleFrom(
                        minimumSize: const Size(48, 44),
                        foregroundColor: glass.textSecondary,
                        textStyle: vivaFieldText(context).copyWith(
                            fontSize: 14,
                            fontWeight: FontWeight.w500,
                            letterSpacing: -0.28)),
                    child: Text('login_forgot_password'.tr()),
                  ),
                ),
              ],
            ),
          ),
          Positioned(
            left: 12,
            right: 12,
            bottom: ctaBottom,
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              SizedBox(
                height: 56,
                child: FilledButton(
                  key: const ValueKey('login-submit'),
                  onPressed: _canSubmit ? _login : null,
                  style: FilledButton.styleFrom(
                      backgroundColor: glass.textPrimary,
                      foregroundColor: VivaColors.fillBack,
                      disabledBackgroundColor: glass.border,
                      disabledForegroundColor: VivaColors.fillBack,
                      minimumSize: const Size(double.infinity, 56),
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12)),
                      textStyle: vivaFieldText(context).copyWith(
                          fontSize: 18,
                          fontWeight: FontWeight.w600,
                          height: 28 / 18,
                          letterSpacing: -0.36)),
                  child: Text(
                      (_isLoading ? 'login_in_progress' : 'auth_login').tr()),
                ),
              ),
              // Figma에 가입 진입점이 없어(계획 B4) 다른 화면의 y752 보조 행
              // 자리에 텍스트 링크로 둔다. 키보드가 열리면 숨긴다.
              if (!keyboardOpen)
                SizedBox(
                  height: 56,
                  child: TextButton(
                    key: const ValueKey('login-signup'),
                    onPressed: () => _leaveTo('/signup'),
                    style: TextButton.styleFrom(
                        minimumSize: const Size(double.infinity, 56),
                        foregroundColor: glass.textSecondary,
                        textStyle: vivaFieldText(context).copyWith(
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                            height: 19.09 / 16,
                            letterSpacing: -0.32)),
                    child: Text('auth_no_account'.tr()),
                  ),
                ),
              // 둘러보기(데모, 2026-12-17) — 로그인 없이 예시 데이터로 4탭을
              // 본다. push라 뒤로가기로 이 화면에 돌아온다. 키보드가 열리면 숨긴다.
              if (!keyboardOpen)
                SizedBox(
                  height: _browseHeight,
                  child: TextButton(
                    key: const ValueKey('login-browse'),
                    onPressed: () => _leaveTo('/demo'),
                    style: TextButton.styleFrom(
                        minimumSize: const Size(double.infinity, _browseHeight),
                        foregroundColor: glass.textSecondary,
                        textStyle: vivaFieldText(context).copyWith(
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                            height: 19.09 / 16,
                            letterSpacing: -0.32)),
                    child: Text('auth_browse'.tr()),
                  ),
                ),
            ]),
          ),
        ]),
      ),
    );
  }
}
