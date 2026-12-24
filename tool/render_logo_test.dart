// Renders the logo to PNG files: flutter test tool/render_logo_test.dart
import 'dart:io';
import 'dart:ui' as ui;

import 'package:expense_tracker/core/brand.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Future<void> _render(String path, int size, {double radius = 0, double zoom = 1.5}) async {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  final s = size.toDouble();
  canvas.clipRRect(RRect.fromRectAndRadius(Offset.zero & Size(s, s), Radius.circular(s * radius)));
  canvas.drawColor(denim, BlendMode.src);
  canvas.translate(s / 2, s / 2);
  canvas.scale(zoom);
  canvas.translate(-s / 2, -s / 2);
  const LogoPainter().paint(canvas, Size(s, s));
  final image = await recorder.endRecording().toImage(size, size);
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  File(path).writeAsBytesSync(data!.buffer.asUint8List());
}

void main() {
  test('render', () async {
    const res = 'android/app/src/main/res';
    for (final (dir, size) in [
      ('mdpi', 48),
      ('hdpi', 72),
      ('xhdpi', 96),
      ('xxhdpi', 144),
      ('xxxhdpi', 192),
    ]) {
      await _render('$res/mipmap-$dir/ic_launcher.png', size, radius: .22);
    }
    await _render('brand/tallywise_logo_1024.png', 1024, radius: .22);
  });
}
