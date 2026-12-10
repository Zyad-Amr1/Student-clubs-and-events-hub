import 'dart:convert';

import 'session.dart';

/// Browser persistence for account labels only. Authentication credentials
/// stay in this tab's memory and are never written to browser storage.
abstract interface class WebAccountMetadataStorage {
  String? read();
  void write(String value);
}

class WebAccountTokenStore implements TokenStore, SavedAccountStore {
  WebAccountTokenStore({required WebAccountMetadataStorage metadataStorage})
    : _metadataStorage = metadataStorage;

  final WebAccountMetadataStorage _metadataStorage;
  String? _token;
  String? _accountVault;

  @override
  Future<String?> read() async => _token;

  @override
  Future<void> write(String token) async {
    _token = token;
  }

  @override
  Future<void> clear() async {
    _token = null;
    final vault = _accountVault;
    if (vault != null) _accountVault = jsonEncode(_sanitizeVault(vault));
  }

  @override
  Future<String?> readAccounts() async {
    final inMemoryVault = _accountVault;
    if (inMemoryVault != null) return inMemoryVault;

    final persisted = _metadataStorage.read();
    if (persisted == null || persisted.isEmpty) return null;

    final safeVault = jsonEncode(_sanitizeVault(persisted));
    if (safeVault != persisted) _metadataStorage.write(safeVault);
    _accountVault = safeVault;
    return safeVault;
  }

  @override
  Future<void> writeAccounts(String data) async {
    final safeVault = jsonEncode(_sanitizeVault(data));
    _metadataStorage.write(safeVault);
    // Keep issued sessions in this tab only for in-app switching. A reload
    // starts with the sanitized account labels above and requires a password.
    _accountVault = data;
  }

  static Map<String, Object?> _sanitizeVault(String data) {
    final decoded = jsonDecode(data);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('Invalid CampusConnect account metadata.');
    }

    final backend = decoded['backend'];
    final sourceAccounts = decoded['accounts'];
    if (backend is! String ||
        backend.trim().isEmpty ||
        backend.length > 2048 ||
        sourceAccounts is! List<dynamic>) {
      throw const FormatException('Invalid CampusConnect account metadata.');
    }

    const allowedPortals = {'student', 'clubAdmin', 'studentAffairs'};
    final accounts = <Map<String, String>>[];
    final seenIds = <String>{};
    for (final source in sourceAccounts) {
      if (source is! Map<String, dynamic>) continue;
      final id = source['id'];
      final email = source['email'];
      final name = source['name'];
      final portal = source['portal'];
      if (id is! String ||
          email is! String ||
          name is! String ||
          portal is! String ||
          id.trim().isEmpty ||
          id.length > 200 ||
          email.trim().isEmpty ||
          email.length > 320 ||
          name.trim().isEmpty ||
          name.length > 200 ||
          !allowedPortals.contains(portal) ||
          !seenIds.add(id)) {
        continue;
      }
      accounts.add({'id': id, 'email': email, 'name': name, 'portal': portal});
    }

    final requestedActive = decoded['active'];
    final active =
        requestedActive is String && seenIds.contains(requestedActive)
        ? requestedActive
        : null;

    // Do not copy unknown keys. This drops bearer tokens, legacy credentials,
    // profile images, passwords, and any future secret fields by default.
    return {'backend': backend, 'active': active, 'accounts': accounts};
  }
}

