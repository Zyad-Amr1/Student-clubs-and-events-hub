part of 'api_client.dart';

class ClubGalleryPhoto {
  const ClubGalleryPhoto({
    required this.id,
    required this.position,
    required this.imageUrl,
  });

  final String id;
  final int position;
  final String imageUrl;

  factory ClubGalleryPhoto.fromJson(JsonObject json) => ClubGalleryPhoto(
    id: json['id'] as String,
    position: json['position'] as int,
    imageUrl: json['image_url'] as String,
  );
}

extension ClubGalleryApi on CampusApi {
  static String _galleryPath(String clubId) =>
      '/api/v1/clubs/${Uri.encodeComponent(clubId)}/gallery';

  Future<List<ClubGalleryPhoto>> clubGallery(
    String token,
    String clubId,
  ) async {
    final data = await _request('GET', _galleryPath(clubId), token: token);
    return (data['images'] as List)
        .cast<JsonObject>()
        .map(ClubGalleryPhoto.fromJson)
        .toList();
  }

  Future<ClubGalleryPhoto> saveClubGalleryPhoto(
    String token,
    String clubId,
    String imageBase64, {
    String? imageId,
  }) async {
    final path = _galleryPath(clubId);
    final data = await _request(
      imageId == null ? 'POST' : 'PUT',
      imageId == null ? path : '$path/${Uri.encodeComponent(imageId)}',
      token: token,
      body: {'image_base64': imageBase64},
    );
    return ClubGalleryPhoto.fromJson(data);
  }

  Future<void> removeClubGalleryPhoto(
    String token,
    String clubId,
    String imageId,
  ) async {
    await _request(
      'DELETE',
      '${_galleryPath(clubId)}/${Uri.encodeComponent(imageId)}',
      token: token,
    );
  }
}
