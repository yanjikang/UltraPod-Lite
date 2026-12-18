import 'dart:io';
import 'package:flutter/widgets.dart';

Widget buildLocalMotionImage(String filePath, Widget fallback) {
  final file = File(filePath);
  if (!file.existsSync()) return fallback;
  return Image.file(
    file,
    fit: BoxFit.cover,
    gaplessPlayback: true,
    errorBuilder: (context, error, stackTrace) => fallback,
  );
}
