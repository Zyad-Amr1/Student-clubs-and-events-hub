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
    Widget initials() => Center(
      child: Text(
        _initials,
        textAlign: TextAlign.center,
        maxLines: 1,
        style: TextStyle(
          color: CampusColors.purpleDark,
          fontSize: size * 0.3,
          fontWeight: FontWeight.w800,
        ),
      ),
    );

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
          ? ColoredBox(color: CampusColors.lavender, child: initials())
          : Image.memory(
              bytes,
              fit: BoxFit.contain,
              errorBuilder: (_, _, _) =>
                  ColoredBox(color: CampusColors.lavender, child: initials()),
            ),
    );
  }
}
