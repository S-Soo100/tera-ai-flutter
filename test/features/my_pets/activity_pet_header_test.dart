import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vivanaut/core/theme/app_theme.dart';
import 'package:vivanaut/features/my_pets/domain/pet.dart';
import 'package:vivanaut/features/my_pets/presentation/widgets/activity_pet_header.dart';

/// Figma 1223:12039 Card — 이름 줄 24(글자 19), 태그 24, 8, 종·체중 17.
void main() {
  setUpAll(() async {
    final fonts = FontLoader('Pretendard');
    for (final w in ['Medium', 'Bold']) {
      fonts.addFont(rootBundle.load('assets/fonts/Pretendard-$w.otf'));
    }
    await fonts.load();
  });

  testWidgets('이름·태그·종 줄 높이', (tester) async {
    await tester.pumpWidget(MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(
            body: Align(
                alignment: Alignment.topCenter,
                child: ActivityPetHeader(
                    pet: Pet(
                        id: 'p',
                        name: '크랑이',
                        speciesId: 's',
                        speciesName: '크레',
                        morph: '아잔틱 릴리 화이트',
                        sex: 'female'))))));
    final name = tester.getRect(find.text('크랑이'));
    final tag = tester.getRect(find
        .ancestor(
            of: find.text('activity_sex_female'),
            matching: find.byType(Container))
        .first);
    final detail = tester.getRect(find.text('아잔틱 릴리 화이트'));
    expect(name.height, closeTo(19.1, 0.3));
    expect(tag.height, 24);
    expect(detail.height, closeTo(16.7, 0.4));
    expect(detail.top - tag.bottom, 8);
  });
}
