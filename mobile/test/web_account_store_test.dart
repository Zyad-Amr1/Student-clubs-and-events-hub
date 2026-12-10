import 'dart:convert';

import 'package:campusconnect/core/web_account_store.dart';
import 'package:flutter_test/flutter_test.dart';

class MemoryAccountMetadataStorage implements WebAccountMetadataStorage {
  String? value;
  int writes = 0;

  @override
  String? read() => value;

  @override
  void write(String value) {
    this.value = value;
    writes++;
  }
}

void main() {
  group('WebAccountTokenStore', () {
    test(
      'keeps authentication tokens only in the current tab memory',
      () async {
        final storage = MemoryAccountMetadataStorage();
        final currentTab = WebAccountTokenStore(metadataStorage: storage);

        await currentTab.write('synthetic-session-token');

        expect(await currentTab.read(), 'synthetic-session-token');
        expect(storage.value, isNull);
        expect(
          await WebAccountTokenStore(metadataStorage: storage).read(),
          isNull,
        );

        await currentTab.clear();
        expect(await currentTab.read(), isNull);
      },
    );

    test(
      'persists account labels but strips sessions and private fields',
      () async {
        final storage = MemoryAccountMetadataStorage();
        final currentTab = WebAccountTokenStore(metadataStorage: storage);
        final fullVault = jsonEncode({
          'backend': 'https://campusconnect.example/api/v1',
          'active': 'student-1',
          'legacy_token': 'synthetic-legacy-session',
          'accounts': [
            {
              'id': 'student-1',
              'email': 'student@example.edu',
              'name': 'Synthetic Student',
              'portal': 'student',
              'token': 'synthetic-session-token',
              'picture': 'data:image/png;base64,synthetic-image',
              'password': 'synthetic-password',
            },
          ],
        });

        await currentTab.writeAccounts(fullVault);

        final persistedText = storage.value!;
        expect(persistedText, contains('student@example.edu'));
        expect(persistedText, isNot(contains('synthetic-session-token')));
        expect(persistedText, isNot(contains('synthetic-legacy-session')));
        expect(persistedText, isNot(contains('synthetic-password')));
        expect(persistedText, isNot(contains('data:image')));

        final activeTabVault = jsonDecode(
          (await currentTab.readAccounts())!,
        ) as Map<String, dynamic>;
        expect(
          (activeTabVault['accounts'] as List).single['token'],
          'synthetic-session-token',
        );

        final reloadedTab = WebAccountTokenStore(metadataStorage: storage);
        final persistedVault = jsonDecode(
          (await reloadedTab.readAccounts())!,
        ) as Map<String, dynamic>;
        final savedAccount =
            (persistedVault['accounts'] as List).single as Map<String, dynamic>;
        expect(savedAccount.keys.toSet(), {'id', 'email', 'name', 'portal'});
        expect(savedAccount['email'], 'student@example.edu');
        expect(persistedVault['active'], 'student-1');
        expect(await reloadedTab.read(), isNull);
      },
    );

    test('migrates old browser records to the safe allowlist', () async {
      final storage = MemoryAccountMetadataStorage()
        ..value = jsonEncode({
          'backend': 'https://campusconnect.example/api/v1',
          'active': 'student-1',
          'legacy_token': 'old-session',
          'accounts': [
            {
              'id': 'student-1',
              'email': 'student@example.edu',
              'name': 'Synthetic Student',
              'portal': 'clubAdmin',
              'token': 'old-account-session',
              'picture': 'data:image/png;base64,old-image',
            },
          ],
        });
      final store = WebAccountTokenStore(metadataStorage: storage);

      final migrated =
          jsonDecode((await store.readAccounts())!) as Map<String, dynamic>;
      final account = migrated['accounts'] as List<dynamic>;

      expect(storage.writes, 1);
      expect(account.single, {
        'id': 'student-1',
        'email': 'student@example.edu',
        'name': 'Synthetic Student',
        'portal': 'clubAdmin',
      });
      expect(storage.value, isNot(contains('old-session')));
      expect(storage.value, isNot(contains('data:image')));
    });

    test(
      'account lists are isolated to each browser storage profile',
      () async {
        final firstBrowser = MemoryAccountMetadataStorage();
        final secondBrowser = MemoryAccountMetadataStorage();
        final firstStore = WebAccountTokenStore(metadataStorage: firstBrowser);
        final secondStore = WebAccountTokenStore(
          metadataStorage: secondBrowser,
        );
        await firstStore.writeAccounts(
          jsonEncode({
            'backend': 'https://campusconnect.example/api/v1',
            'active': 'affairs-1',
            'accounts': [
              {
                'id': 'affairs-1',
                'email': 'studentaffairs@example.edu',
                'name': 'Synthetic Affairs',
                'portal': 'studentAffairs',
                'token': 'synthetic-session-token',
              },
            ],
          }),
        );

        expect(await firstStore.readAccounts(), isNotNull);
        expect(await secondStore.readAccounts(), isNull);
        expect(secondBrowser.value, isNull);
      },
    );
  });
}

