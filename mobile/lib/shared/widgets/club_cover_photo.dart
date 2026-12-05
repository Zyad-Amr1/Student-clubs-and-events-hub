import 'dart:convert';
import 'dart:ui' as ui;

import 'package:campusconnect/app/design.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

/// Shows a supplied cover image or local category artwork.
///
/// Gallery images remain separate content and the uploaded club logo remains
/// a separate identity asset.
class ClubCoverPhoto extends StatelessWidget {
  const ClubCoverPhoto({
    required this.category,
    this.clubName,
    this.source,
    this.imageAsset,
    this.height = 116,
    this.fit = BoxFit.cover,
    super.key,
  });

  final String category;
  final String? clubName;
  final String? source;
  final String? imageAsset;
  final double height;
  final BoxFit fit;

  Uint8List? _imageBytes() {
    final value = source;
    if (value == null || !value.startsWith('data:image/')) return null;
    final comma = value.indexOf(',');
    if (comma < 0 || !value.substring(0, comma).endsWith(';base64')) {
      return null;
    }
    try {
      return base64Decode(value.substring(comma + 1));
    } on FormatException {
      return null;
    }
  }

  int _categoryIndex() {
    final value = category.toLowerCase();
    if (value.contains('engineering')) return 1;
    if (value.contains('entrepreneur') || value.contains('leadership')) {
      return 2;
    }
    if (value.contains('social') || value.contains('community')) return 3;
    if (value.contains('art')) return 4;
    if (value.contains('sport') || value.contains('athletic')) return 5;
    return 0;
  }

  String? _referenceCover() {
    final name = clubName?.trim().toLowerCase();
    if (name == null) return null;
    return switch (name) {
      'ieee student branch' => 'assets/images/gallery/technology.jpg',
      'enactus' => 'assets/images/gallery/social-impact.jpg',
      'aiesec' => 'assets/images/gallery/entrepreneurship.jpg',
      'innovatronics' => 'assets/images/clubs/robotics-header-reference.jpg',
      'cybersecurity and digital safety society' =>
        'assets/images/events/hackathon-reference.jpg',
      'campus sports and recreation' => 'assets/images/gallery/sports.jpg',
      'campus creative arts collective' => 'assets/images/gallery/arts.jpg',
      'campus automotive engineering society' =>
        'assets/images/gallery/engineering.jpg',
      'campus music and performance collective' =>
        'assets/images/events/workshop-reference.jpg',
      _ => null,
    };
  }

  @override
  Widget build(BuildContext context) {
    final bytes = _imageBytes();
    final referenceCover = imageAsset ?? _referenceCover();
    return SizedBox(
      height: height,
      width: double.infinity,
      child: bytes != null
          ? Image.memory(
              bytes,
              fit: fit,
              cacheWidth: 960,
              semanticLabel: '$category club cover image',
              errorBuilder: (_, _, _) => _categoryFallback(),
            )
          : referenceCover != null
          ? Image.asset(
              referenceCover,
              fit: fit,
              semanticLabel: clubName == null
                  ? '$category illustrative cover artwork'
                  : '$clubName illustrative cover artwork',
              errorBuilder: (_, _, _) => _categoryArtwork(),
            )
          : _categoryArtwork(),
    );
  }

  Widget _categoryArtwork() => FutureBuilder<ui.Image>(
    future: _ClubCategorySheet.image,
    builder: (context, snapshot) {
      final image = snapshot.data;
      if (image == null) return _categoryFallback();
      return Semantics(
        label: '$category club category artwork',
        child: CustomPaint(
          painter: _ClubCategoryPainter(image, _categoryIndex()),
          size: Size.infinite,
        ),
      );
    },
  );

  Widget _categoryFallback() => DecoratedBox(
    decoration: const BoxDecoration(gradient: CampusColors.gradient),
    child: Align(
      alignment: Alignment.bottomRight,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Icon(
          categoryIcon(category),
          color: Colors.white.withValues(alpha: 0.42),
          size: height * 0.42,
        ),
      ),
    ),
  );
}

class _ClubCategorySheet {
  static final Future<ui.Image> image = _load();

  static Future<ui.Image> _load() async {
    final data = await rootBundle.load(
      'assets/images/clubs/category-contact-sheet.png',
    );
    final codec = await ui.instantiateImageCodec(
      data.buffer.asUint8List(),
      targetWidth: 1024,
    );
    return (await codec.getNextFrame()).image;
  }
}

class _ClubCategoryPainter extends CustomPainter {
  const _ClubCategoryPainter(this.image, this.index);

  final ui.Image image;
  final int index;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    const gutter = 5.0;
    final tileWidth = image.width / 3;
    final tileHeight = image.height / 2;
    final column = index % 3;
    final row = index ~/ 3;
    final tile = Rect.fromLTWH(
      column * tileWidth + gutter,
      row * tileHeight + gutter,
      tileWidth - gutter * 2,
      tileHeight - gutter * 2,
    );
    final fit = applyBoxFit(BoxFit.cover, tile.size, size);
    final source = Alignment.center.inscribe(fit.source, tile);
    final destination = Alignment.center.inscribe(
      fit.destination,
      Offset.zero & size,
    );
    canvas.drawImageRect(
      image,
      source,
      destination,
      Paint()..filterQuality = FilterQuality.high,
    );
  }

  @override
  bool shouldRepaint(_ClubCategoryPainter oldDelegate) =>
      oldDelegate.image != image || oldDelegate.index != index;
}
