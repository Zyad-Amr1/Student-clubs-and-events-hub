class ApiFailure implements Exception {
  const ApiFailure(this.message, {this.statusCode});

  final String message;
  final int? statusCode;

  @override
  String toString() => message;
}

class ApiReply {
  const ApiReply(this.statusCode, this.body);

  final int statusCode;
  final String body;
}

/// Injectable transport keeps the HTTP contract testable across platforms.
abstract class ApiTransport {
  Future<ApiReply> send(
    String method,
    Uri uri, {
    required Map<String, String> headers,
    String? body,
  });
}
