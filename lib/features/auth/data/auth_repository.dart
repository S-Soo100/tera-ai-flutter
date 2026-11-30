import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/network/terra_rest_client.dart';

final authRepositoryProvider = Provider<AuthRepository>((ref) {
  return AuthRepository(Supabase.instance.client,
      restClient: () => ref.read(terraRestClientProvider));
});

class AuthRepository {
  final SupabaseClient _client;

  /// terra-server REST 통로 — 탈퇴([deleteAccount])만 쓴다. 호출 시점에 꺼내
  /// 세션이 바뀌어도 그때의 토큰을 쓴다.
  final TerraRestClient Function()? _restClient;

  AuthRepository(this._client, {TerraRestClient Function()? restClient})
      : _restClient = restClient;

  User? get currentUser => _client.auth.currentUser;

  Stream<AuthState> get authStateChanges => _client.auth.onAuthStateChange;

  /// 가입 metadata. 가입 트리거 `handle_new_user`가 읽어 `user_profiles`에 넣는다
  /// (`display_name` → display_name, `real_name` → full_name). 실명 키를
  /// `full_name`으로 두지 않는 건 소셜 로그인 OAuth가 같은 키를 자동으로 채우기
  /// 때문이다. 트리거가 복사 뒤 `real_name`을 지워 JWT에 실명이 실리지 않는다
  /// (`supabase/migrations/20261130000100_signup_real_name_nickname.sql`).
  static Map<String, String> signupMetadata({
    required String realName,
    required String displayName,
  }) =>
      {'display_name': displayName, 'real_name': realName};

  /// 인증을 마치지 않은 이메일로 다시 가입했는지. GoTrue는 이때 기존 행을 바꾸지 않고
  /// 인증 메일만 다시 보낸다 — 처음 입력한 비밀번호·닉네임·이름이 그대로다(로컬
  /// GoTrue v2.186.0 확인). 첫 가입은 생성과 메일 발송이 같은 순간이라, 둘 사이가
  /// 30초를 넘으면 예전 가입을 이어 가는 것으로 본다(둘 다 서버 시각이라 기기 시계와 무관).
  static bool isResumedSignup(User? user) {
    final sent = DateTime.tryParse(user?.confirmationSentAt ?? '');
    final created = DateTime.tryParse(user?.createdAt ?? '');
    if (sent == null || created == null) return false;
    return sent.difference(created) > const Duration(seconds: 30);
  }

  Future<AuthResponse> signUp({
    required String email,
    required String password,
    required String realName,
    required String displayName,
  }) async {
    return await _client.auth.signUp(
      email: email,
      password: password,
      data: signupMetadata(realName: realName, displayName: displayName),
    );
  }

  /// 닉네임을 쓸 수 있는지(가입 전 확인, 로그인 전 anon 호출). 탈퇴·미인증
  /// 계정의 닉네임은 세지 않는다 — RPC `is_display_name_available`.
  /// 최종 보장은 `user_profiles` 중복 가드 트리거(23505)다.
  Future<bool> isDisplayNameAvailable(String name) async {
    final res = await _client
        .rpc('is_display_name_available', params: {'p_name': name});
    return res == true;
  }

  Future<AuthResponse> signIn({
    required String email,
    required String password,
  }) async {
    return await _client.auth.signInWithPassword(
      email: email,
      password: password,
    );
  }

  Future<AuthResponse> verifyOTP({
    required String email,
    required String token,
  }) async {
    return await _client.auth.verifyOTP(
      email: email,
      token: token,
      type: OtpType.signup,
    );
  }

  Future<ResendResponse> resendSignupOTP({required String email}) async {
    return await _client.auth.resend(
      type: OtpType.signup,
      email: email,
    );
  }

  /// 비밀번호 재설정 인증번호 요청(UX-01, 2026-10-01). 메일 링크가 아니라
  /// 가입 인증과 같은 **6자리 코드** 방식 — 앱에 딥링크 설정이 없어서다.
  /// ⚠️ Supabase 대시보드 "Reset Password" 메일 양식에 `{{ .Token }}`이 있어야
  /// 코드가 메일에 찍힌다(`docs/handoffs/2026-10-01-password-reset-otp-template.md`).
  /// 가입되지 않은 이메일도 서버는 성공으로 답한다(계정 존재 노출 방지).
  Future<void> sendPasswordResetCode({required String email}) async {
    await _client.auth.resetPasswordForEmail(email);
  }

  /// 재설정 코드 확인. 성공하면 복구 세션이 생긴다(= 로그인 상태) —
  /// 이어서 [updatePassword]로 새 비밀번호를 저장한다.
  Future<void> verifyPasswordResetCode({
    required String email,
    required String token,
  }) async {
    await _client.auth.verifyOTP(
      email: email,
      token: token,
      type: OtpType.recovery,
    );
  }

  /// 복구 세션에서 새 비밀번호 저장. 현재 비밀번호 확인이 없는 경로라
  /// 재설정 화면에서만 쓴다(로그인 후 변경은 [changePassword]).
  Future<void> updatePassword(String next) async {
    await _client.auth.updateUser(UserAttributes(password: next));
  }

  Future<void> signOut() async {
    await _client.auth.signOut();
  }

  /// 비밀번호 변경(Figma MyAcc_pwchange 1134:7865) — 현재 비밀번호는 재로그인으로
  /// 검증한다(Supabase에 "현재 비밀번호 확인" API가 없다). 틀리면
  /// [AuthException]이 그대로 올라온다.
  Future<void> changePassword(
      {required String current, required String next}) async {
    final email = _client.auth.currentUser?.email;
    if (email == null) throw StateError('로그인이 필요합니다');
    try {
      await _client.auth.signInWithPassword(email: email, password: current);
    } on AuthException catch (e) {
      // 재로그인 단계의 실패만 "현재 비밀번호 불일치"다 — updateUser의 400
      // (same_password 등)과 섞이지 않게 구분한다(리뷰 2026-09-16).
      throw WrongCurrentPasswordException(e);
    }
    await _client.auth.updateUser(UserAttributes(password: next));
  }

  /// 회원 탈퇴(Figma MyAcc_withdraw 1142:8361) — terra-server
  /// `POST /account/delete`(본문 없음, gwanhun/terra-server#67, 2026-11-17).
  /// 서버가 기기·카메라 연결을 해제한 뒤 계정을 **소프트 삭제**한다(로그인 차단,
  /// 데이터는 남고 30일 안에 서버가 지운다 — 그 작업은 서버 별도 과제).
  /// 200 `{deleted:true}`, 이미 탈퇴한 계정도 200. 실패는 [TerraRestException]:
  /// 401 `{detail}`(복구 실패 뒤), 409 `admin_account`, 500 `lookup_failed`/
  /// `unlink_failed`/`mqtt_revoke_failed`/`soft_delete_failed`(다시 불러도 안전).
  /// 삭제만 한다 — 이어지는 로그아웃은 호출자가 푸시 기기 정리 경로
  /// (`pushLifecycleController.logout`)로 수행한다.
  Future<void> deleteAccount() async {
    final rest = _restClient;
    if (rest == null) {
      throw StateError('AuthRepository: restClient가 없어 탈퇴를 부를 수 없다');
    }
    await rest().post('/account/delete');
  }
}

/// [AuthRepository.changePassword]의 재로그인 단계 실패 — 현재 비밀번호 불일치.
class WrongCurrentPasswordException implements Exception {
  const WrongCurrentPasswordException(this.cause);
  final AuthException cause;
  @override
  String toString() => 'WrongCurrentPasswordException(${cause.message})';
}
