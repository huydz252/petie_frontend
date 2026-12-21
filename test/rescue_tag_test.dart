import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:petie/data/app_repository.dart';
import 'package:petie/presentation/rescue_tag_page.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'demo QR tag rotates, hides private data and persists reports',
    () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final repository = AppRepository(prefs);
      final first = await repository.setRescueTag('milo', true);
      expect(first['enabled'], true);
      final firstCode = first['code'] as String;
      expect(firstCode, hasLength(24));
      final publicPet = await repository.publicRescueTag(firstCode);
      expect(publicPet['name'], 'Milo');
      expect(
        publicPet.keys,
        unorderedEquals(['name', 'species', 'breed', 'avatarUrl', 'isMissing']),
      );
      await repository.reportRescueTag(firstCode, {'note': 'Đã thấy bé'});
      expect(
        (await AppRepository(prefs).rescueTagReports('milo')).single['note'],
        'Đã thấy bé',
      );
      final second = await repository.rotateRescueTag('milo');
      expect(second['code'], isNot(firstCode));
      await expectLater(
        repository.publicRescueTag(firstCode),
        throwsStateError,
      );
      await repository.setRescueTag('milo', false);
      await expectLater(
        repository.publicRescueTag(second['code'] as String),
        throwsStateError,
      );
    },
  );

  testWidgets('finder sends a note without a Petie login', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final repository = AppRepository(prefs);
    await repository.updatePet('milo', {'avatarUrl': ''});
    final tag = await repository.setRescueTag('milo', true);
    await tester.pumpWidget(
      MaterialApp(
        home: PublicRescueTagPage(
          repository: repository,
          code: tag['code'] as String,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Giúp bé trở về nhà'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'Bé ở trước cổng công viên');
    await tester.scrollUntilVisible(
      find.text('Gửi cho chủ nuôi'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('Gửi cho chủ nuôi'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Chủ của bé đã nhận'), findsOneWidget);
    expect(
      (await repository.rescueTagReports('milo')).single['note'],
      'Bé ở trước cổng công viên',
    );
  });
}
