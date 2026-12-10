import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'api_transport.dart';

class IoApiTransport implements ApiTransport {
  @override
  Future<ApiReply> send(
    String method,
    Uri uri, {
    required Map<String, String> headers,
    String? body,
  }) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 10);
    try {
      final request = await client
          .openUrl(method, uri)
          .timeout(const Duration(seconds: 12));
      // Keep Android's existing protection against credential-bearing redirects.
      request.followRedirects = false;
      headers.forEach(request.headers.set);
      if (body != null) request.write(body);
      final response = await request.close().timeout(
        const Duration(seconds: 12),
      );
      final text = await const Utf8Decoder(allowMalformed: true)
          .bind(response)
          .join()
          .timeout(const Duration(seconds: 12));
      return ApiReply(response.statusCode, text);
    } on SocketException {
      throw const ApiFailure(
        'Cannot connect to CampusConnect. Check the backend URL and network.',
      );
    } on HandshakeException {
      throw const ApiFailure('Secure connection to the backend failed.');
    } on HttpException {
      throw const ApiFailure('The backend connection failed.');
    } on IOException {
      throw const ApiFailure('The backend connection was interrupted.');
    } on TimeoutException {
      throw const ApiFailure('The backend did not respond. Please retry.');
    } finally {
      client.close(force: true);
    }
  }
}

ApiTransport createDefaultTransport() => IoApiTransport();
