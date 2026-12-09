import 'dart:convert';

import 'package:campusconnect/app/app.dart';
import 'package:campusconnect/core/api_client.dart';
import 'package:campusconnect/core/session.dart';
import 'package:campusconnect/features/clubs/presentation/club_details_screen.dart';
import 'package:campusconnect/features/clubs/presentation/club_gallery.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/acceptance_fixture.dart';

const _png =
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAIAAACQd1PeAAAADElEQVR4nGP4z8AAAAMBAQDJ/pLvAAAAAElFTkSuQmCC';

class _TestTokenStore implements TokenStore {
  _TestTokenStore(this._token);

  String? _token;

  @override
  Future<String?> read() async => _token;

  @override
  Future<void> write(String token) async {
    _token = token;
  }

  @override
  Future<void> clear() async {
    _token = null;
  }
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('founder uploads a photo and a student views it read-only', (
    tester,
  ) async {
    final api = CampusApi();
    final fixture = AcceptanceFixture(api);
    final affairs = await fixture.affairsToken();
    final founder = await fixture.student('gallery-founder');
    final viewer = await fixture.student('gallery-viewer');
    final club = await fixture.approveClub(
      studentToken: founder.token,
      affairsToken: affairs,
      name: 'Gallery Acceptance ${DateTime.now().microsecondsSinceEpoch}',
    );
    const picker = MethodChannel('campusconnect/images');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    // Supply deterministic image bytes at the operating-system picker boundary.
    messenger.setMockMethodCallHandler(picker, (call) async {
      expect(call.method, 'pick');
      return base64Decode(_png);
    });
    addTearDown(() => messenger.setMockMethodCallHandler(picker, null));

    final administrator = StudentSession(
      api: api,
      store: _TestTokenStore(founder.token),
    );
    final student = StudentSession(
      api: api,
      store: _TestTokenStore(viewer.token),
    );
    addTearDown(administrator.dispose);
    addTearDown(student.dispose);
    await administrator.restore();
    await student.restore();
    await tester.pumpWidget(
      StudentSessionScope(
        session: administrator,
        child: MaterialApp(home: ClubGalleryScreen(clubId: club.id)),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('No gallery photos yet.'), findsOneWidget);
    await tester.tap(find.text('Add photo'));
    await tester.pumpAndSettle();
    expect(find.text('1 of 6 photos'), findsOneWidget);

    final saved = await api.clubGallery(viewer.token, club.id);
    expect(saved, hasLength(1));
    expect(saved.single.imageUrl, startsWith('data:image/jpeg;base64,'));
    await expectLater(
      api.saveClubGalleryPhoto(viewer.token, club.id, _png),
      throwsA(isA<ApiFailure>().having((e) => e.statusCode, 'statusCode', 404)),
    );
    final details = await api.clubDetails(viewer.token, club.id);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpWidget(
      StudentSessionScope(
        session: student,
        child: MaterialApp(home: ClubDetailsScreen(club: details.club)),
      ),
    );
    await tester.pumpAndSettle();
    final photoFinder = find.byKey(ValueKey(saved.single.id));
    final detailsList = find.descendant(
      of: find.byKey(const ValueKey('club-details')),
      matching: find.byType(Scrollable),
    );
    await tester.scrollUntilVisible(
      photoFinder,
      140,
      scrollable: detailsList.first,
    );
    await tester.pumpAndSettle();
    expect(find.text('Add photo'), findsNothing);
    await tester.tap(photoFinder);
    await tester.pumpAndSettle();
    expect(find.byType(InteractiveViewer), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
