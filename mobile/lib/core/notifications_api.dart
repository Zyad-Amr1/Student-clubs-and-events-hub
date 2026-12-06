part of 'api_client.dart';

class CampusNotification {
  CampusNotification.fromJson(JsonObject data)
    : id = data['id'] as String,
      kind = data['kind'] as String,
      message = data['message'] as String,
      entityType = data['entity_type'] as String,
      entityId = data['entity_id'] as String,
      target = (data['target'] as Map).cast<String, dynamic>(),
      createdAt = DateTime.parse(data['created_at'] as String);

  final String id;
  final String kind;
  final String message;
  final String entityType;
  final String entityId;
  final JsonObject target;
  final DateTime createdAt;
}

extension NotificationsApi on CampusApi {
  Future<List<CampusNotification>> unreadNotifications(String token) async {
    final data = await _request(
      'GET',
      '/api/v1/me/notifications',
      token: token,
    );
    return (data['notifications'] as List)
        .cast<JsonObject>()
        .map(CampusNotification.fromJson)
        .toList();
  }

  Future<void> markNotificationRead(String token, String id) async {
    await _request(
      'POST',
      '/api/v1/me/notifications/${Uri.encodeComponent(id)}/read',
      token: token,
    );
  }
}
