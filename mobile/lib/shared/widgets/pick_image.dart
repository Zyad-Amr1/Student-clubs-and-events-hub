import 'dart:convert';

import 'package:campusconnect/app/design.dart';
import 'package:material_ui/material_ui.dart';

import 'pick_image_native.dart'
    if (dart.library.js_interop) 'pick_image_web.dart'
    as platform_picker;

export 'pick_image_native.dart'
    if (dart.library.js_interop) 'pick_image_web.dart';

Future<String?> pickImage() => platform_picker.pickImage();

class UploadedImage extends StatelessWidget {
  const UploadedImage(
    this.source, {
    this.size = 72,
    this.placeholder,
    super.key,
  });
  final String? source;
  final double size;
  final Widget? placeholder;

  @override
  Widget build(BuildContext context) {
    final fallback =
        placeholder ?? Icon(Icons.account_circle_outlined, size: size);
    const prefix = 'data:image/jpeg;base64,';
    final value = source;
    if (value == null || !value.startsWith(prefix)) return fallback;
    try {
      return ClipOval(
        child: Image.memory(
          base64Decode(value.substring(prefix.length)),
          width: size,
          height: size,
          fit: BoxFit.cover,
          errorBuilder: (_, _, _) => fallback,
        ),
      );
    } on FormatException {
      return fallback;
    }
  }
}

class ProfileInitials extends StatelessWidget {
  const ProfileInitials(this.name, {this.size = 72, super.key});

  final String name;
  final double size;

  @override
  Widget build(BuildContext context) {
    final words = name
        .trim()
        .split(RegExp(r'\s+'))
        .where((word) => word.isNotEmpty)
        .toList(growable: false);
    final initials = words.isEmpty
        ? '?'
        : words
              .take(2)
              .map((word) => String.fromCharCode(word.runes.first))
              .join()
              .toUpperCase();
    return ColoredBox(
      color: CampusColors.lavender,
      child: Center(
        child: Text(
          initials,
          textAlign: TextAlign.center,
          maxLines: 1,
          style: TextStyle(
            color: CampusColors.purpleDark,
            fontSize: size * 0.32,
            fontWeight: FontWeight.w800,
          ),
        ),
      ),
    );
  }
}
