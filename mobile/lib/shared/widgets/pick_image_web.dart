import 'dart:async';
import 'dart:convert';
import 'dart:js_interop';

import 'package:web/web.dart' as web;

Future<String?> pickImage() async {
  final input = web.document.createElement('input') as web.HTMLInputElement
    ..type = 'file'
    ..accept = 'image/jpeg,image/png'
    ..multiple = false;
  input.style
    ..position = 'fixed'
    ..left = '-10000px'
    ..width = '1px'
    ..height = '1px'
    ..opacity = '0';
  web.document.body?.append(input);

  final selection = Completer<web.File?>();
  input.addEventListener(
    'change',
    ((web.Event _) {
      if (!selection.isCompleted) {
        selection.complete(input.files?.item(0));
      }
    }).toJS,
  );
  input.addEventListener(
    'cancel',
    ((web.Event _) {
      if (!selection.isCompleted) selection.complete(null);
    }).toJS,
  );

  try {
    // Keep the click within the original user gesture so browsers allow the
    // file chooser to open.
    input.click();
    final file = await selection.future.timeout(
      const Duration(minutes: 5),
      onTimeout: () => null,
    );
    if (file == null) return null;
    if (!const {'image/jpeg', 'image/png'}.contains(file.type) ||
        file.size > 512 * 1024) {
      throw const FormatException('Choose a JPEG or PNG up to 512 KiB.');
    }

    final buffer = await file.arrayBuffer().toDart.timeout(
      const Duration(seconds: 10),
    );
    return base64Encode(buffer.toDart.asUint8List());
  } finally {
    input.remove();
  }
}
