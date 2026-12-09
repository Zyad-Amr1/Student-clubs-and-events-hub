import 'package:campusconnect/shared/widgets/club_cover_photo.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const _uploadedPng =
    'data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAwAAAAMCAIAAADZF8uwAAAAZElEQVR4nI3R0Q3AIAgE0MNh6iyOUgdylDKL09AYTaFYTfkkD7gEEpEcGesqNYUcudS0ETlyALByXQBo6NM9QpFzVgCg87jcgj5gm7ppUy/Ur8z5FNkczg3kkjrX0Cycoz9vuQF8PUBV910XmAAAAABJRU5ErkJggg==';

bool _isCategoryPainter(Widget widget) =>
    widget is CustomPaint &&
    (widget.painter?.runtimeType.toString().contains('ClubCategoryPainter') ??
        false);

Future<void> _waitForAssetFrame(WidgetTester tester) async {
  await tester.pumpAndSettle();
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 100)),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
    'category art maps every category and safely handles missing art',
    (tester) async {
      final semantics = tester.ensureSemantics();
      try {
        expect(
          (await rootBundle.load(
            'assets/images/clubs/category-contact-sheet.png',
          )).lengthInBytes,
          greaterThan(0),
        );

        Future<void> showCategory(String category) async {
          await tester.pumpWidget(
            MaterialApp(
              home: Scaffold(
                body: SizedBox(
                  width: 320,
                  height: 116,
                  child: ClubCoverPhoto(category: category),
                ),
              ),
            ),
          );
          await _waitForAssetFrame(tester);
          expect(
            find.bySemanticsLabel('$category club category artwork'),
            findsOneWidget,
            reason: category,
          );
          expect(find.byWidgetPredicate(_isCategoryPainter), findsOneWidget);
        }

        for (final category in const [
          'Social Impact',
          'Engineering',
          'Entrepreneurship',
          'Leadership',
          'Community',
          'Art',
          'Athletics',
          'Technology',
        ]) {
          await showCategory(category);
        }

        await tester.pumpWidget(
          const MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: 320,
                height: 116,
                child: ClubCoverPhoto(
                  category: 'Arts',
                  clubName: 'INNOVATRONICS',
                  imageAsset: 'assets/images/missing-test-art.jpg',
                ),
              ),
            ),
          ),
        );
        await _waitForAssetFrame(tester);
        expect(
          find.bySemanticsLabel('Arts club category artwork'),
          findsOneWidget,
        );

        await tester.pumpWidget(
          const MaterialApp(
            home: Scaffold(
              body: Column(
                children: [
                  ClubCoverPhoto(category: 'Engineering', source: _uploadedPng),
                  ClubCoverPhoto(
                    category: 'Arts',
                    source: 'data:image/png;base64,not-base64!',
                  ),
                ],
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byType(Image), findsOneWidget);
        expect(find.byWidgetPredicate(_isCategoryPainter), findsOneWidget);
        expect(tester.takeException(), isNull);
      } finally {
        semantics.dispose();
      }
    },
  );

  testWidgets('an undecodable upload uses its category icon fallback', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 320,
            height: 116,
            child: ClubCoverPhoto(
              category: 'Sports',
              source: 'data:image/png;base64,bm90LWltYWdl',
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(Image), findsOneWidget);
    expect(find.byIcon(Icons.sports_basketball_outlined), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('demo club reference artwork maps to its bundled image', (
    tester,
  ) async {
    const clubs = {
      'IEEE Student Branch': 'assets/images/gallery/technology.jpg',
      'Enactus': 'assets/images/gallery/social-impact.jpg',
      'AIESEC': 'assets/images/gallery/entrepreneurship.jpg',
      'INNOVATRONICS': 'assets/images/clubs/robotics-header-reference.jpg',
      'Cybersecurity and Digital Safety Society':
          'assets/images/events/hackathon-reference.jpg',
      'Campus Sports and Recreation': 'assets/images/gallery/sports.jpg',
      'Campus Creative Arts Collective': 'assets/images/gallery/arts.jpg',
      'Campus Automotive Engineering Society':
          'assets/images/gallery/engineering.jpg',
      'Campus Music and Performance Collective':
          'assets/images/events/workshop-reference.jpg',
    };
    for (final entry in clubs.entries) {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ClubCoverPhoto(
              category: 'Academic',
              clubName: entry.key,
              source: 'https://example.invalid/ignored-cover.jpg',
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final image = tester.widget<Image>(find.byType(Image));
      expect(
        (image.image as AssetImage).keyName,
        entry.value,
        reason: entry.key,
      );
      expect(tester.takeException(), isNull, reason: entry.key);
    }
  });

  testWidgets('explicit selected artwork overrides club defaults', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: ClubCoverPhoto(
            category: 'Arts',
            clubName: 'INNOVATRONICS',
            imageAsset: 'assets/images/gallery/engineering.jpg',
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final image = tester.widget<Image>(find.byType(Image));
    expect(
      (image.image as AssetImage).keyName,
      'assets/images/gallery/engineering.jpg',
    );
    expect(tester.takeException(), isNull);
  });
}
