import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../profile/domain/nickname_rule.dart';
import '../data/auth_repository.dart';
import '../domain/password_rule.dart';
import 'auth_error_text.dart';

/// 회원가입 — 이름(실명)·닉네임·이메일·비밀번호(2026-11-30 사용자 결정:
/// 이름·닉네임 둘 다 필수, 가입 때 닉네임 중복 확인). 이름은 운영·고객지원용이라
/// 다른 사용자에게 보이지 않는다. Figma에는 가입 화면 시안이 없다.
class SignupScreen extends ConsumerStatefulWidget {
  const SignupScreen({super.key});

  static const realNameKey = ValueKey('signup-real-name');
  static const nicknameKey = ValueKey('signup-nickname');
  static const emailKey = ValueKey('signup-email');
  static const passwordKey = ValueKey('signup-password');
  static const confirmKey = ValueKey('signup-confirm');
  static const submitKey = ValueKey('signup-submit');

  @override
  ConsumerState<SignupScreen> createState() => _SignupScreenState();
}

class _SignupScreenState extends ConsumerState<SignupScreen> {
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _confirmPasswordController = TextEditingController();
  final _realNameController = TextEditingController();
  final _displayNameController = TextEditingController();
  final _formKey = GlobalKey<FormState>();
  bool _isLoading = false;
  bool _obscurePassword = true;
  bool _obscureConfirm = true;

  /// 서버 중복 확인 결과 — 닉네임을 고치면 지운다.
  String? _nicknameTakenError;

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    _confirmPasswordController.dispose();
    _realNameController.dispose();
    _displayNameController.dispose();
    super.dispose();
  }

  Future<void> _signup() async {
    if (_nicknameTakenError != null) {
      setState(() => _nicknameTakenError = null);
    }
    if (!_formKey.currentState!.validate()) return;
    setState(() => _isLoading = true);
    final repo = ref.read(authRepositoryProvider);
    final nickname = _displayNameController.text.trim();
    try {
      if (!await repo.isDisplayNameAvailable(nickname)) {
        if (mounted) {
          setState(() =>
              _nicknameTakenError = 'commu_profile_nickname_duplicate'.tr());
        }
        return;
      }
      final res = await repo.signUp(
        email: _emailController.text.trim(),
        password: _passwordController.text,
        realName: _realNameController.text.trim(),
        displayName: nickname,
      );
      if (mounted) {
        if (AuthRepository.isResumedSignup(res.user)) {
          // 예전 가입을 이어 간다 — 처음 입력한 값이 유지된다고 알린다.
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('auth_signup_resumed'.tr())),
          );
        }
        context.go(
            '/verify-email?email=${Uri.encodeComponent(_emailController.text.trim())}');
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(authErrorText(e))),
        );
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text('auth_signup'.tr())),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Form(
              key: _formKey,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // 이름(실명) — 운영·고객지원용, 공개되지 않는다
                  TextFormField(
                    key: SignupScreen.realNameKey,
                    controller: _realNameController,
                    decoration: InputDecoration(
                      labelText: 'auth_real_name'.tr(),
                      helperText: 'auth_real_name_helper'.tr(),
                      // 13 mini(폭 360)에서 한 줄이면 말줄임으로 잘린다.
                      helperMaxLines: 2,
                      prefixIcon: const Icon(Icons.badge_outlined),
                    ),
                    textInputAction: TextInputAction.next,
                    autofillHints: const [AutofillHints.name],
                    validator: (v) {
                      final name = v?.trim() ?? '';
                      if (name.isEmpty) return 'auth_real_name_required'.tr();
                      if (realNameTooLong(name)) {
                        return 'auth_real_name_too_long'.tr();
                      }
                      return null;
                    },
                  ),
                  const SizedBox(height: 16),

                  // 닉네임 — 커뮤니티에 보이는 이름. 규칙은 커뮤니티 프로필과 같다.
                  TextFormField(
                    key: SignupScreen.nicknameKey,
                    controller: _displayNameController,
                    decoration: InputDecoration(
                      labelText: 'commu_profile_nickname'.tr(),
                      prefixIcon: const Icon(Icons.person_outlined),
                      errorText: _nicknameTakenError,
                    ),
                    textInputAction: TextInputAction.next,
                    onChanged: (_) {
                      if (_nicknameTakenError != null) {
                        setState(() => _nicknameTakenError = null);
                      }
                    },
                    validator: (v) {
                      final name = v?.trim() ?? '';
                      if (name.isEmpty) {
                        return 'commu_profile_nickname_required'.tr();
                      }
                      if (nicknameTooLong(name)) {
                        return 'commu_profile_nickname_too_long'.tr();
                      }
                      return null;
                    },
                  ),
                  const SizedBox(height: 16),

                  // 이메일
                  TextFormField(
                    key: SignupScreen.emailKey,
                    controller: _emailController,
                    decoration: InputDecoration(
                      labelText: 'auth_email'.tr(),
                      prefixIcon: const Icon(Icons.email_outlined),
                    ),
                    keyboardType: TextInputType.emailAddress,
                    validator: (v) {
                      if (v == null || v.trim().isEmpty) {
                        return 'auth_email_required'.tr();
                      }
                      if (!v.contains('@')) return 'auth_email_invalid'.tr();
                      return null;
                    },
                  ),
                  const SizedBox(height: 16),

                  // 비밀번호
                  TextFormField(
                    key: SignupScreen.passwordKey,
                    controller: _passwordController,
                    decoration: InputDecoration(
                      labelText: 'auth_password'.tr(),
                      helperText: 'login_password_rule'.tr(),
                      prefixIcon: const Icon(Icons.lock_outlined),
                      suffixIcon: IconButton(
                        icon: Icon(
                          _obscurePassword
                              ? Icons.visibility_off
                              : Icons.visibility,
                        ),
                        onPressed: () {
                          setState(() {
                            _obscurePassword = !_obscurePassword;
                          });
                        },
                      ),
                    ),
                    obscureText: _obscurePassword,
                    // 가입·재설정·변경 공통 규칙(UX-07) — 안내와 검증이 같다.
                    validator: (v) {
                      if (v == null || v.isEmpty) {
                        return 'auth_password_required'.tr();
                      }
                      if (!meetsPasswordRule(v)) {
                        return 'login_password_rule'.tr();
                      }
                      return null;
                    },
                  ),
                  const SizedBox(height: 16),

                  // 비밀번호 확인
                  TextFormField(
                    key: SignupScreen.confirmKey,
                    controller: _confirmPasswordController,
                    decoration: InputDecoration(
                      labelText: 'auth_confirm_password'.tr(),
                      prefixIcon: const Icon(Icons.lock_outlined),
                      suffixIcon: IconButton(
                        icon: Icon(
                          _obscureConfirm
                              ? Icons.visibility_off
                              : Icons.visibility,
                        ),
                        onPressed: () {
                          setState(() {
                            _obscureConfirm = !_obscureConfirm;
                          });
                        },
                      ),
                    ),
                    obscureText: _obscureConfirm,
                    validator: (v) {
                      if (v != _passwordController.text) {
                        return 'auth_password_mismatch'.tr();
                      }
                      return null;
                    },
                  ),
                  const SizedBox(height: 24),

                  // 가입 버튼
                  FilledButton(
                    key: SignupScreen.submitKey,
                    onPressed: _isLoading ? null : _signup,
                    child: Text(
                        (_isLoading ? 'auth_signup_in_progress' : 'auth_signup')
                            .tr()),
                  ),
                  const SizedBox(height: 16),

                  // 이미 계정이 있으신가요?
                  TextButton(
                    onPressed: () => context.pop(),
                    child: Text('auth_have_account'.tr()),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
