import 'package:flutter/services.dart';

final _unsupportedInline = RegExp(r'[\x00-\x1f\x7f-\x9f\u2028\u2029]');
final _unsupportedMultiline = RegExp(r'[\x00-\x08\x0b\x0c\x0e-\x1f\x7f-\x9f]');

String? validateInputText(
  String? value,
  String field, {
  bool multiline = false,
  bool required = true,
  int? maxLength,
}) {
  if (value == null || value.isEmpty) {
    return required ? 'Enter $field.' : null;
  }
  final unsupported = multiline ? _unsupportedMultiline : _unsupportedInline;
  if (unsupported.hasMatch(value)) {
    return '$field contains an unsupported character. Remove it and try again.';
  }
  if (maxLength != null && value.length > maxLength) {
    return '$field cannot exceed $maxLength characters.';
  }
  if (required && value.trim().isEmpty) return 'Enter $field.';
  return null;
}

/// Remove a pasted NUL while preserving other characters and cursor offsets.
final humanTextFormatters = <TextInputFormatter>[
  FilteringTextInputFormatter.deny(RegExp(r'\x00')),
];
