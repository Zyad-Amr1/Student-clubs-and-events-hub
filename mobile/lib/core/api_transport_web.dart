import 'dart:async';
import 'dart:js_interop';

import 'package:web/web.dart' as web;

import 'api_transport.dart';

class BrowserApiTransport implements ApiTransport {
  @override
  Future<ApiReply> send(
    String method,
    Uri uri, {
    required Map<String, String> headers,
    String? body,
  }) async {
    final controller = web.AbortController();
    final timeout = Timer(
      const Duration(seconds: 12),
      () => controller.abort(),
    );
    try {
      final requestHeaders = web.Headers();
      for (final header in headers.entries) {
        requestHeaders.set(header.key, header.value);
      }
      final request = web.RequestInit(
        method: method,
        headers: requestHeaders,
        body: body?.toJS,
        credentials: 'same-origin',
        cache: 'no-store',
        redirect: 'error',
        signal: controller.signal,
      );
      final response = await web.window
          .fetch(uri.toString().toJS, request)
          .toDart
          .timeout(const Duration(seconds: 12));
      final text = (await response.text().toDart.timeout(
        const Duration(seconds: 12),
      )).toDart;
      return ApiReply(response.status, text);
    } on TimeoutException {
      throw const ApiFailure('The backend did not respond. Please retry.');
    } catch (_) {
      throw const ApiFailure(
        'Cannot connect to CampusConnect. Check the backend URL and network.',
      );
    } finally {
      timeout.cancel();
    }
  }
}

ApiTransport createDefaultTransport() => BrowserApiTransport();
