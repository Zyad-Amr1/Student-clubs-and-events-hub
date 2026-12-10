import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'api_client.dart';
import 'portal_role.dart';

/// On Android, token bytes are encrypted by Android Keystore before persistence.
abstract class TokenStore {
  Future<String?> read();
  Future<void> write(String token);
  Future<void> clear();
}

/// Optional preference interface: old Student token stores remain compatible.
abstract class PortalPreferenceStore {
  Future<String?> readPortal();
  Future<void> writePortal(String portal);
}

/// The saved account collection and active account are written atomically.
abstract class SavedAccountStore {
  Future<String?> readAccounts();
  Future<void> writeAccounts(String data);
}

class AndroidKeystoreTokenStore
    implements TokenStore, PortalPreferenceStore, SavedAccountStore {
  const AndroidKeystoreTokenStore();

  static const MethodChannel _channel = MethodChannel(
    'campusconnect/secure_token',
  );

  @override
  Future<String?> readPortal() => _channel.invokeMethod<String>('readPortal');

  @override
  Future<void> writePortal(String portal) async {
    await _channel.invokeMethod<void>('writePortal', {'portal': portal});
  }

  @override
  Future<String?> read() => _channel.invokeMethod<String>('read');

  @override
  Future<void> write(String token) async {
    await _channel.invokeMethod<void>('write', {'token': token});
  }

  @override
  Future<void> clear() async {
    await _channel.invokeMethod<void>('delete');
  }

  @override
  Future<String?> readAccounts() =>
      _channel.invokeMethod<String>('readAccounts');

  @override
  Future<void> writeAccounts(String data) =>
      _channel.invokeMethod<void>('writeAccounts', {'data': data});
}

/// Browser sessions stay in memory and are cleared when the tab is closed or
/// reloaded. No bearer token or saved account is written to browser storage.
class EphemeralWebTokenStore implements TokenStore {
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

class SavedAccount {
  const SavedAccount({
    required this.id,
    required this.email,
    required this.fullName,
    required this.portal,
    required this.hasSession,
    this.picture,
  });

  final String id;
  final String email;
  final String fullName;
  final PortalRole portal;
  final bool hasSession;
  final String? picture;
}

class _RememberedAccount {
  const _RememberedAccount({
    required this.id,
    required this.email,
    required this.fullName,
    required this.portal,
    this.picture,
    this.token,
  });

  factory _RememberedAccount.fromJson(JsonObject data) => _RememberedAccount(
    id: data['id'] as String,
    email: data['email'] as String,
    fullName: data['name'] as String,
    portal: PortalRole.values.byName(data['portal'] as String),
    picture: data['picture'] as String?,
    token: data['token'] as String?,
  );

  final String id;
  final String email;
  final String fullName;
  final PortalRole portal;
  final String? picture;
  final String? token;

  SavedAccount get public => SavedAccount(
    id: id,
    email: email,
    fullName: fullName,
    portal: portal,
    hasSession: token != null,
    picture: picture,
  );

  JsonObject toJson() => {
    'id': id,
    'email': email,
    'name': fullName,
    'portal': portal.name,
    'picture': picture,
    'token': token,
  };

  _RememberedAccount withoutSession() => _RememberedAccount(
    id: id,
    email: email,
    fullName: fullName,
    portal: portal,
    picture: picture,
  );
}

class StudentSession extends ChangeNotifier {
  StudentSession({required this.api, required this.store});

  final CampusApi api;
  final TokenStore store;

  String? _token;
  StudentProfile? _profile;
  bool _ready = false;
  bool _busy = false;
  String? _restoreError;
  PortalRole _portal = PortalRole.student;
  List<ManagedClub> _managedClubs = const [];
  Map<String, _RememberedAccount> _accounts = const {};
  String? _persistedAccountId;
  String? _pendingLegacyToken;
  String? _pendingLegacyPortal;
  bool _vaultBackendMatches = true;
  bool _usingAccountVault = false;
  Future<void> _pendingChange = Future<void>.value();

  bool get ready => _ready;
  bool get busy => _busy;
  bool get signedIn => _token != null && _profile != null;
  StudentProfile? get profile => _profile;
  PortalRole get portal => _portal;
  List<ManagedClub> get managedClubs => List.unmodifiable(_managedClubs);
  String? get restoreError => _restoreError;
  bool get supportsSavedAccounts => store is SavedAccountStore;
  List<SavedAccount> get savedAccounts =>
      _accounts.values.map((account) => account.public).toList(growable: false);

  /// Loads a saved account's current server-side picture without persisting it
  /// beside the encrypted session token.
  Future<String?> savedAccountPicture(String id) async {
    final account = _accounts[id];
    if (account == null) return null;
    if (_profile?.id == id) return _profile?.picture;
    final token = account.token;
    if (token == null) return account.picture;
    try {
      final profile = await api.profile(token);
      return profile.id == id
          ? profile.picture ?? account.picture
          : account.picture;
    } catch (_) {
      return account.picture;
    }
  }

  Future<T> _serialize<T>(Future<T> Function() action) {
    final next = _pendingChange.then((_) => action());
    _pendingChange = next.then<void>(
      (_) {},
      onError: (Object _, StackTrace _) {},
    );
    return next;
  }

  Future<T> _changeSession<T>(Future<T> Function() action) async {
    if (_busy) throw const ApiFailure('Another account action is in progress.');
    _busy = true;
    notifyListeners();
    try {
      return await _serialize(action);
    } finally {
      _busy = false;
      notifyListeners();
    }
  }

  Future<void> _writeAccounts(
    Map<String, _RememberedAccount> accounts,
    String? active,
  ) async {
    await (store as SavedAccountStore).writeAccounts(
      jsonEncode({
        'backend': api.baseUri.toString(),
        'active': active,
        if (_pendingLegacyToken != null) 'legacy_token': _pendingLegacyToken,
        if (_pendingLegacyPortal != null) 'legacy_portal': _pendingLegacyPortal,
        'accounts': accounts.values.map((account) => account.toJson()).toList(),
      }),
    );
    _accounts = accounts;
    _persistedAccountId = active;
    _usingAccountVault = true;
  }

  void _activate(
    String token,
    StudentProfile user,
    PortalRole portal,
    List<ManagedClub> clubs,
  ) {
    _token = token;
    _profile = user;
    _portal = portal;
    _managedClubs = clubs;
    _restoreError = null;
  }

  // A 403 denies an operation or portal; it does not invalidate the token.
  // Only 401 means the server no longer accepts this session.
  bool _authorizationLost(ApiFailure error) => error.statusCode == 401;

  /// Reads encrypted account metadata for use after password authentication.
  /// It deliberately does not validate tokens or activate an account during a
  /// cold application launch.
  Future<void> prepareColdStart() => _serialize(() async {
    _ready = false;
    _restoreError = null;
    _resetIdentity();
    _accounts = const {};
    _persistedAccountId = null;
    _pendingLegacyToken = null;
    _pendingLegacyPortal = null;
    _vaultBackendMatches = true;
    _usingAccountVault = false;
    notifyListeners();
    try {
      if (store case final SavedAccountStore accountsStore) {
        final data = await accountsStore.readAccounts();
        _usingAccountVault = true;
        if (data != null) {
          final vault = jsonDecode(data) as JsonObject;
          _vaultBackendMatches = vault['backend'] == api.baseUri.toString();
          if (_vaultBackendMatches) {
            _accounts = {
              for (final record in vault['accounts'] as List<dynamic>)
                (record as JsonObject)['id'] as String:
                    _RememberedAccount.fromJson(record),
            };
            _persistedAccountId = vault['active'] as String?;
            _pendingLegacyToken = vault['legacy_token'] as String?;
            _pendingLegacyPortal = vault['legacy_portal'] as String?;
          }
        } else {
          _pendingLegacyToken = await store.read();
          _pendingLegacyPortal = store is PortalPreferenceStore
              ? await (store as PortalPreferenceStore).readPortal()
              : null;
        }
      } else {
        _pendingLegacyToken = await store.read();
        _pendingLegacyPortal = store is PortalPreferenceStore
            ? await (store as PortalPreferenceStore).readPortal()
            : null;
      }
    } catch (_) {
      _restoreError = 'Unable to access secure session storage.';
    } finally {
      _ready = true;
      notifyListeners();
    }
  });

  Future<void> _restoreToken(
    String token,
    PortalRole? preferred, {
    String? expectedId,
    bool select = false,
  }) async {
    final user = await api.profile(token);
    if (expectedId != null && user.id != expectedId) {
      throw const ApiFailure('Please sign in again.', statusCode: 401);
    }
    var portalDowngraded = false;
    var choice = switch (user.accountType) {
      'student_affairs' => PortalRole.studentAffairs,
      'student' =>
        preferred == PortalRole.clubAdmin
            ? PortalRole.clubAdmin
            : PortalRole.student,
      _ => preferred ?? PortalRole.student,
    };
    late final List<ManagedClub> clubs;
    try {
      clubs = await _verifyPortal(token, user, choice);
    } on ApiFailure catch (error) {
      // A remembered Club Admin can lose its assignment while the student
      // account remains valid. Keep the account signed in with Student access.
      if (error.statusCode != 403 ||
          choice != PortalRole.clubAdmin ||
          user.accountType != 'student') {
        rethrow;
      }
      choice = PortalRole.student;
      clubs = const [];
      portalDowngraded = true;
    }
    final remembered = _accounts[user.id];
    if (remembered != null) {
      await _writeAccounts({
        ..._accounts,
        user.id: _RememberedAccount(
          id: user.id,
          email: user.email,
          fullName: user.fullName,
          portal: choice,
          picture: user.picture,
          token: token,
        ),
      }, select ? expectedId : _persistedAccountId);
    } else if (select) {
      await _writeAccounts(_accounts, expectedId);
    }
    _activate(token, user, choice, clubs);
    if (portalDowngraded &&
        !_usingAccountVault &&
        store is PortalPreferenceStore) {
      await (store as PortalPreferenceStore).writePortal(choice.name);
    }
  }

  Future<List<ManagedClub>> _verifyPortal(
    String token,
    StudentProfile user,
    PortalRole portal,
  ) async {
    switch (portal) {
      case PortalRole.student:
        if (user.accountType != 'student') {
          throw const ApiFailure(
            'This portal requires a Student account.',
            statusCode: 403,
          );
        }
        return const [];
      case PortalRole.clubAdmin:
        if (user.accountType != 'student') {
          throw const ApiFailure(
            'Club administration requires a Student account.',
            statusCode: 403,
          );
        }
        final assigned = await api.managedClubs(token);
        if (assigned.isEmpty) {
          throw const ApiFailure(
            'No club administrator assignment found.',
            statusCode: 403,
          );
        }
        return assigned;
      case PortalRole.studentAffairs:
        if (user.accountType != 'student_affairs') {
          throw const ApiFailure(
            'This portal requires a Student Affairs account.',
            statusCode: 403,
          );
        }
        await api.verifyStudentAffairs(token);
        return const [];
    }
  }

  Future<void> restore() => _serialize(() async {
    _ready = false;
    _restoreError = null;
    notifyListeners();
    try {
      if (store case final SavedAccountStore accountsStore) {
        final data = await accountsStore.readAccounts();
        if (data != null) {
          final vault = jsonDecode(data) as JsonObject;
          _usingAccountVault = true;
          if (vault['backend'] != api.baseUri.toString()) return;
          _accounts = {
            for (final record in vault['accounts'] as List<dynamic>)
              (record as JsonObject)['id'] as String:
                  _RememberedAccount.fromJson(record),
          };
          _persistedAccountId = vault['active'] as String?;
          final active = _accounts[_persistedAccountId];
          final token = active?.token;
          if (active != null && token != null) {
            try {
              await _restoreToken(token, active.portal, expectedId: active.id);
            } on ApiFailure catch (error) {
              if (_authorizationLost(error)) {
                await _dropLocalSession(accountId: active.id);
              } else {
                _restoreError = error.message;
              }
            }
          }
          return;
        }
      }

      // Preserve an existing, valid session when updating from older versions.
      final saved = await store.read();
      if (saved == null || saved.isEmpty) return;
      final preferred = portalFromStorage(
        store is PortalPreferenceStore
            ? await (store as PortalPreferenceStore).readPortal()
            : null,
      );
      try {
        await _restoreToken(saved, preferred);
      } on ApiFailure catch (error) {
        if (_authorizationLost(error)) {
          await _dropLocalSession();
        } else {
          _restoreError = error.message;
        }
      }
    } catch (_) {
      _restoreError = 'Unable to access secure session storage.';
    } finally {
      _ready = true;
      notifyListeners();
    }
  });

  Future<void> signIn(
    String email,
    String password, {
    PortalRole? portal,
    bool rememberAccount = true,
  }) => _changeSession(() => _signIn(email, password, portal, rememberAccount));

  Future<void> _signIn(
    String email,
    String password,
    PortalRole? preferred,
    bool rememberAccount,
  ) async {
    if (supportsSavedAccounts && rememberAccount && !_vaultBackendMatches) {
      throw const ApiFailure(
        'Saved accounts belong to another CampusConnect server. Uncheck '
        'Remember for in-app account switching to continue without changing '
        'those saved accounts.',
        statusCode: 409,
      );
    }
    final previousToken = _token;
    String? token;
    try {
      token = await api.login(email.trim(), password);
      final user = await api.profile(token);
      final destination =
          preferred ??
          _accounts[user.id]?.portal ??
          portalFromStorage(_pendingLegacyPortal) ??
          (user.accountType == 'student_affairs'
              ? PortalRole.studentAffairs
              : PortalRole.student);
      final clubs = await _verifyPortal(token, user, destination);
      final olderSavedToken = _accounts[user.id]?.token;
      if (supportsSavedAccounts) {
        final accounts = {..._accounts};
        if (rememberAccount) {
          accounts[user.id] = _RememberedAccount(
            id: user.id,
            email: user.email,
            fullName: user.fullName,
            portal: destination,
            picture: user.picture,
            token: token,
          );
        }
        if (_vaultBackendMatches) {
          await _writeAccounts(
            accounts,
            rememberAccount ? user.id : _persistedAccountId,
          );
        }
      } else {
        await store.write(token);
        if (store is PortalPreferenceStore) {
          await (store as PortalPreferenceStore).writePortal(destination.name);
        }
      }
      _activate(token, user, destination, clubs);
      _ready = true;
      for (final replaced in {previousToken, olderSavedToken}) {
        if (replaced != null &&
            replaced != token &&
            !_accounts.values.any((account) => account.token == replaced)) {
          await _revoke(replaced);
        }
      }
    } catch (_) {
      if (!supportsSavedAccounts && previousToken == null) {
        try {
          await store.clear();
        } catch (_) {
          // Keep the unauthorized profile out of memory if storage fails.
        }
      }
      if (token != null) await _revoke(token);
      rethrow;
    }
  }

  Future<void> registerAndSignIn({
    required String fullName,
    required String email,
    required String universityId,
    required String password,
    required String confirmPassword,
    bool rememberAccount = true,
  }) => _changeSession(() async {
    await api.register(
      fullName: fullName.trim(),
      email: email.trim(),
      universityId: universityId.trim(),
      password: password,
      confirmPassword: confirmPassword,
    );
    await _signIn(email, password, null, rememberAccount);
  });

  /// Returns false when the account needs password authentication.
  Future<bool> switchAccount(String id) => _changeSession(() async {
    final account = _accounts[id];
    final token = account?.token;
    if (account == null || token == null) return false;
    if (_profile?.id == id && _token == token) return true;
    final previousToken = _token;
    try {
      await _restoreToken(token, account.portal, expectedId: id, select: true);
    } on ApiFailure catch (error) {
      if (!_authorizationLost(error)) rethrow;
      await _writeAccounts({
        ..._accounts,
        id: account.withoutSession(),
      }, _persistedAccountId == id ? null : _persistedAccountId);
      return false;
    }
    if (previousToken != null &&
        !_accounts.values.any((saved) => saved.token == previousToken)) {
      await _revoke(previousToken);
    }
    return true;
  });

  Future<void> removeSavedAccount(String id) => _changeSession(() async {
    final account = _accounts[id];
    if (account == null) return;
    final active = _profile?.id == id;
    final token = active ? _token ?? account.token : account.token;
    if (active) _resetIdentity();
    final remaining = {..._accounts}..remove(id);
    bool storageFailed = false;
    try {
      await _writeAccounts(remaining, active ? null : _persistedAccountId);
    } catch (_) {
      _accounts = remaining;
      storageFailed = true;
    }
    final revoked = token == null || await _revoke(token);
    _verifySignOut(storageFailed, revoked);
  });

  Future<T> authenticated<T>(Future<T> Function(String token) call) async {
    final token = _token;
    if (token == null) {
      throw const ApiFailure('Please sign in again.', statusCode: 401);
    }
    try {
      return await call(token);
    } on ApiFailure catch (error) {
      if (_authorizationLost(error)) {
        await _serialize(() async {
          if (_token == token) await _dropLocalSession();
        });
      }
      rethrow;
    }
  }

  Future<void> refreshPortalAccess() async {
    final currentPortal = _portal;
    await authenticated((token) async {
      final user = await api.profile(token);
      late final List<ManagedClub> clubs;
      try {
        clubs = await _verifyPortal(token, user, currentPortal);
      } on ApiFailure catch (error) {
        if (error.statusCode != 403 ||
            currentPortal != PortalRole.clubAdmin ||
            user.accountType != 'student') {
          rethrow;
        }
        if (_token != token || _portal != currentPortal) return;
        _profile = user;
        _managedClubs = const [];
        _portal = PortalRole.student;
        final remembered = _accounts[user.id];
        if (remembered != null) {
          await _writeAccounts({
            ..._accounts,
            user.id: _RememberedAccount(
              id: user.id,
              email: user.email,
              fullName: user.fullName,
              portal: PortalRole.student,
              picture: user.picture,
              token: token,
            ),
          }, _persistedAccountId);
        } else if (!_usingAccountVault && store is PortalPreferenceStore) {
          await (store as PortalPreferenceStore).writePortal(
            PortalRole.student.name,
          );
        }
        notifyListeners();
        return;
      }
      if (_token != token || _portal != currentPortal) return;
      _profile = user;
      _managedClubs = clubs;
      notifyListeners();
    });
  }

  Future<void> updateProfile(JsonObject data) async {
    await authenticated((token) async {
      final profile = await api.updateProfile(token, data);
      if (_token != token || _profile?.id != profile.id) return;
      _profile = profile;
      final remembered = _accounts[profile.id];
      if (remembered != null) {
        await _writeAccounts({
          ..._accounts,
          profile.id: _RememberedAccount(
            id: profile.id,
            email: profile.email,
            fullName: profile.fullName,
            portal: _portal,
            picture: profile.picture,
            token: token,
          ),
        }, _persistedAccountId);
      }
      notifyListeners();
    });
  }

  Future<void> switchStudentMode(PortalRole target) => _changeSession(() async {
    final user = _profile;
    final token = _token;
    if (user == null ||
        token == null ||
        user.accountType != 'student' ||
        target == PortalRole.studentAffairs) {
      throw const ApiFailure('Student account required.');
    }
    late final List<ManagedClub> clubs;
    try {
      clubs = target == PortalRole.clubAdmin
          ? await api.myManagedClubs(token)
          : const [];
    } on ApiFailure catch (error) {
      if (_authorizationLost(error)) await _dropLocalSession();
      rethrow;
    }
    if (target == PortalRole.clubAdmin && clubs.isEmpty) {
      throw const ApiFailure('No active club administrator assignment.');
    }
    if (_persistedAccountId == user.id) {
      await _writeAccounts({
        ..._accounts,
        user.id: _RememberedAccount(
          id: user.id,
          email: user.email,
          fullName: user.fullName,
          portal: target,
          picture: user.picture,
          token: token,
        ),
      }, user.id);
    } else if (!_usingAccountVault && store is PortalPreferenceStore) {
      await (store as PortalPreferenceStore).writePortal(target.name);
    }
    _managedClubs = clubs;
    _portal = target;
  });

  void _resetIdentity() {
    _token = null;
    _profile = null;
    _portal = PortalRole.student;
    _managedClubs = const [];
  }

  Future<void> _dropLocalSession({String? accountId}) async {
    final id = accountId ?? _profile?.id;
    _resetIdentity();
    try {
      if (_usingAccountVault) {
        final entry = _accounts[id];
        final accounts = {..._accounts};
        if (entry != null) accounts[entry.id] = entry.withoutSession();
        _accounts = accounts;
        _persistedAccountId = null;
        await _writeAccounts(accounts, null);
      } else {
        await store.clear();
      }
    } finally {
      notifyListeners();
    }
  }

  Future<bool> _revoke(String token) async {
    try {
      await api.logout(token);
      return true;
    } on ApiFailure catch (error) {
      return error.statusCode == 401;
    } catch (_) {
      return false;
    }
  }

  void _verifySignOut(bool storageFailed, bool revoked) {
    if (storageFailed) {
      throw const ApiFailure(
        'Secure sign-out is incomplete: saved credentials could not be '
        'removed. Clear the application data before using this device again.',
      );
    }
    if (!revoked) {
      throw const ApiFailure(
        'Signed out on this device, but server revocation could not be '
        'confirmed. The server session may remain active until expiry.',
      );
    }
  }

  Future<void> logout() => _changeSession(() async {
    final token = _token;
    bool storageFailed = false;
    try {
      await _dropLocalSession();
    } catch (_) {
      storageFailed = true;
    }
    // A secure storage failure must never skip the server revocation attempt.
    final revoked = token == null || await _revoke(token);
    _verifySignOut(storageFailed, revoked);
  });
}
