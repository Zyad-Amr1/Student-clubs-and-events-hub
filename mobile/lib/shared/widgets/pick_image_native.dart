import 'dart:convert';

import 'package:flutter/services.dart';

Future<String?> pickImage() async {
  final bytes = await const MethodChannel('campusconnect/images')
      .invokeMethod<Uint8List>('pick');
  return bytes == null ? null : base64Encode(bytes);
}
