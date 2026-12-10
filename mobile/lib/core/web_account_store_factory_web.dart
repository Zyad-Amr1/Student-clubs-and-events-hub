import 'dart:js_interop';

import 'package:campusconnect/core/session.dart';
import 'package:campusconnect/core/web_account_store.dart';
import 'package:web/web.dart' as web;

class BrowserAccountMetadataStorage implements WebAccountMetadataStorage {
  static const _key = 'campusconnect.web.account-metadata.v1';

  @override
  String? read() => web.window.localStorage.getItem(_key.toJS)?.toDart;

  @override
  void write(String value) =>
      web.window.localStorage.setItem(_key.toJS, value.toJS);
}

TokenStore createWebTokenStore() =>
    WebAccountTokenStore(metadataStorage: BrowserAccountMetadataStorage());

