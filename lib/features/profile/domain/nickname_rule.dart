import 'package:flutter/widgets.dart' show StringCharacters;

/// 닉네임 최대 글자 수. 가입·커뮤니티 프로필·글쓰기 유도 다이얼로그가 같은
/// 규칙을 쓴다. 글자 수는 문자소(`characters`) 기준이다(이모지 1개 = 1자).
const int kNicknameMaxLength = 10;

bool nicknameTooLong(String name) =>
    name.characters.length > kNicknameMaxLength;

/// 실명(이름) 최대 글자 수 — 2026-11-30 사용자 결정 기본값.
const int kRealNameMaxLength = 30;

bool realNameTooLong(String name) =>
    name.characters.length > kRealNameMaxLength;
