import 'dart:convert';

import 'package:campusconnect/app/app.dart';
import 'package:campusconnect/core/api_client.dart';
import 'package:campusconnect/core/session.dart';
import 'package:campusconnect/features/clubs/presentation/club_gallery.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'api_client_test.dart';

const _galleryPath = '/api/v1/clubs/club-1/gallery';
const _photo = <String, dynamic>{
  'id': 'photo-1',
  'position': 1,
  'image_url': 'invalid-test-image',
};

Future<StudentSession> _launch(
  WidgetTester tester,
  FakeApiTransport transport,
  Widget screen,
) async {
  final session = StudentSession(
    api: CampusApi(transport: transport),
    store: MemoryTokenStore()..token = 'gallery-test-token',
  );
  await session.restore();
  await tester.pumpWidget(
    StudentSessionScope(
      session: session,
      child: MaterialApp(home: screen),
    ),
  );
  await tester.pumpAndSettle();
  return session;
}

void main() {
  testWidgets('administrator adds, replaces and removes a gallery photo', (
    tester,
  ) async {
    const picker = MethodChannel('campusconnect/images');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(picker, (call) async {
      expect(call.method, 'pick');
      return Uint8List.fromList([1, 2, 3]);
    });
    addTearDown(() => messenger.setMockMethodCallHandler(picker, null));

    final transport = FakeApiTransport((call) {
      switch ((call.method, call.uri.path)) {
        case ('GET', '/api/v1/auth/me'):
          return ok(profileJson);
        case ('GET', _galleryPath):
          return ok({'images': []});
        case ('POST', _galleryPath):
        case ('PUT', '$_galleryPath/photo-1'):
          expect(call.headers['Authorization'], 'Bearer gallery-test-token');
          expect(jsonDecode(call.body!), {'image_base64': 'AQID'});
          return ok(_photo, call.method == 'POST' ? 201 : 200);
        case ('DELETE', '$_galleryPath/photo-1'):
          expect(call.headers['Authorization'], 'Bearer gallery-test-token');
          return const ApiReply(204, '');
        default:
          fail('Unexpected call ${call.method} ${call.uri.path}');
      }
    });

    final session = await _launch(
      tester,
      transport,
      const ClubGalleryScreen(clubId: 'club-1'),
    );
    expect(find.text('No gallery photos yet.'), findsOneWidget);
    await tester.tap(find.text('Add photo'));
    await tester.pumpAndSettle();
    expect(find.text('1 of 6 photos'), findsOneWidget);
    expect(find.byKey(const ValueKey('photo-1')), findsOneWidget);

    await tester.tap(find.byTooltip('Replace photo 1'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Remove photo 1'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Remove'));
    await tester.pumpAndSettle();
    expect(find.text('No gallery photos yet.'), findsOneWidget);
    expect(
      transport.calls
          .where((call) => call.method != 'GET')
          .map((call) => call.method),
      ['POST', 'PUT', 'DELETE'],
    );
    await tester.pumpWidget(const SizedBox.shrink());
    session.dispose();
  });

  testWidgets('student can open a preview without photo editing controls', (
    tester,
  ) async {
    final transport = FakeApiTransport((call) {
      if (call.uri.path == '/api/v1/auth/me') return ok(profileJson);
      expect(call.uri.path, _galleryPath);
      return ok({
        'images': [_photo],
      });
    });
    final session = await _launch(
      tester,
      transport,
      const Scaffold(body: ClubGallery(clubId: 'club-1')),
    );
    expect(find.text('Add photo'), findsNothing);
    expect(find.byTooltip('Remove photo 1'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('photo-1')));
    await tester.pumpAndSettle();
    expect(find.byType(InteractiveViewer), findsOneWidget);
    await tester.tap(find.byTooltip('Close photo preview'));
    await tester.pumpAndSettle();
    expect(find.byType(InteractiveViewer), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
    session.dispose();
  });
}
