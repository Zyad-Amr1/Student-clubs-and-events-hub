import 'package:campusconnect/core/session.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('EphemeralWebTokenStore', () {
    test('holds a token only in the current store instance', () async {
      final store = EphemeralWebTokenStore();
      expect(await store.read(), isNull);

      await store.write('synthetic-test-token');

      expect(await store.read(), 'synthetic-test-token');
      expect(await EphemeralWebTokenStore().read(), isNull);
    });

    test('clears the active token on logout', () async {
      final store = EphemeralWebTokenStore();
      await store.write('synthetic-test-token');

      await store.clear();

      expect(await store.read(), isNull);
    });
  });
}
