import 'package:flutter/foundation.dart';

/// 둘러보기 커뮤니티 예시 글 한 개 — 서버 글이 아니라 번들 상수다. 비로그인은
/// 실제 커뮤니티 글을 읽을 수 없다(`community_posts` SELECT는 authenticated
/// 전용, 계획서 "합의 내용").
@immutable
class DemoPost {
  const DemoPost({
    required this.authorKey,
    required this.bodyKey,
    required this.age,
    required this.likeCount,
    required this.commentCount,
    this.photoSlot,
  });

  /// 가상 닉네임(ko.json 키).
  final String authorKey;

  /// 본문(ko.json 키).
  final String bodyKey;

  /// 지금으로부터 얼마 전에 쓴 글인지("N시간 전" 표시용).
  final Duration age;

  /// 좋아요·댓글 수(데모 상수, 2~12).
  final int likeCount;
  final int commentCount;

  /// 번들 글 사진([DemoMedia.postPhotos]) 순번. null이면 사진 없는 글.
  final int? photoSlot;

  /// [photos]에서 이 글의 사진. 자리가 없거나 아직 받지 않았으면 null(글만).
  String? photoFrom(List<String> photos) {
    final slot = photoSlot;
    return slot != null && slot >= 0 && slot < photos.length
        ? photos[slot]
        : null;
  }
}

/// 계획서 부록 A의 예시 글 4개(2026-12-17 사용자 승인). 사육 수치는
/// 크레스티드 게코 사육 정보(`crested-gecko.json`) 범위 안의 표현만 쓴다.
const kDemoPosts = <DemoPost>[
  DemoPost(
    authorKey: 'demo_post_author_1',
    bodyKey: 'demo_post_body_1',
    age: Duration(hours: 2),
    likeCount: 12,
    commentCount: 3,
    photoSlot: 0,
  ),
  DemoPost(
    authorKey: 'demo_post_author_2',
    bodyKey: 'demo_post_body_2',
    age: Duration(hours: 5),
    likeCount: 9,
    commentCount: 2,
    photoSlot: 1,
  ),
  DemoPost(
    authorKey: 'demo_post_author_3',
    bodyKey: 'demo_post_body_3',
    age: Duration(days: 1),
    likeCount: 4,
    commentCount: 5,
  ),
  DemoPost(
    authorKey: 'demo_post_author_4',
    bodyKey: 'demo_post_body_4',
    age: Duration(days: 3),
    likeCount: 7,
    commentCount: 2,
    photoSlot: 2,
  ),
];
