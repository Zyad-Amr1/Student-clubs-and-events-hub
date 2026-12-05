import 'dart:convert';
import 'dart:typed_data';

import 'package:campusconnect/app/design.dart';
import 'package:material_ui/material_ui.dart';

/// Shows an uploaded club logo without cropping it, falling back to initials.
class ClubLogo extends StatelessWidget {
  const ClubLogo({
    required this.name,
    required this.source,
    this.size = 72,
    super.key,
  });

  final String name;
  final String? source;
  final double size;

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

  String get _initials {
    final words = name
        .trim()
        .split(RegExp(r'\s+'))
        .where((word) => word.isNotEmpty)
        .toList(growable: false);
    if (words.isEmpty) return '?';
    return words
        .take(2)
        .map((word) => String.fromCharCode(word.runes.first))
        .join()
        .toUpperCase();
  }

  @override
  Widget build(BuildContext context) {
    final bytes = _imageBytes();
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(size * 0.18),
        border: Border.all(color: CampusColors.line),
      ),
      clipBehavior: Clip.antiAlias,
      child: bytes == null
          ? _DemoClubBrandMark(name: name, size: size, fallback: _initials)
          : Image.memory(
              bytes,
              fit: BoxFit.contain,
              errorBuilder: (_, _, _) => _DemoClubBrandMark(
                name: name,
                size: size,
                fallback: _initials,
              ),
            ),
    );
  }
}

class _DemoClubBrandMark extends StatelessWidget {
  const _DemoClubBrandMark({
    required this.name,
    required this.size,
    required this.fallback,
  });

  final String name;
  final double size;
  final String fallback;

  @override
  Widget build(BuildContext context) {
    final key = name.trim().toLowerCase();
    final (label, icon, color) = switch (key) {
      'ieee student branch' => (
        'IEEE',
        Icons.electrical_services_rounded,
        const Color(0xFF1769AA),
      ),
      'enactus' => ('ENACTUS', Icons.eco_outlined, const Color(0xFF0B7756)),
      'aiesec' => ('AIESEC', Icons.public_rounded, const Color(0xFF0879B9)),
      'innovatronics' => (
        'INNOVA',
        Icons.precision_manufacturing_outlined,
        const Color(0xFF572B89),
      ),
      'cybersecurity and digital safety society' => (
        'CYBER',
        Icons.shield_outlined,
        const Color(0xFF263A5B),
      ),
      'campus sports and recreation' => (
        'SPORT',
        Icons.sports_soccer_outlined,
        const Color(0xFFB84042),
      ),
      'campus creative arts collective' => (
        'ARTS',
        Icons.palette_outlined,
        const Color(0xFF9E4F78),
      ),
      'campus automotive engineering society' => (
        'AUTO',
        Icons.directions_car_filled_outlined,
        const Color(0xFF3B4B59),
      ),
      'campus music and performance collective' => (
        'MUSIC',
        Icons.graphic_eq_rounded,
        const Color(0xFFB04E39),
      ),
      _ => (fallback, Icons.groups_2_outlined, CampusColors.purple),
    };
    final iconSize = size * 0.43;
    return ColoredBox(
      color: color.withValues(alpha: 0.09),
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: iconSize, color: color),
            if (size >= 42) ...[
              const SizedBox(height: 2),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.clip,
                style: TextStyle(
                  color: color,
                  fontSize: size * 0.14,
                  fontWeight: FontWeight.w900,
                  letterSpacing: size * 0.005,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
