import 'dart:typed_data';
import 'dart:ui' show Size;

import 'package:flutter/services.dart';

/// Page sizes (in points) and page count of a PDF.
class PdfInfo {
  final int pages;
  final List<Size> sizes;
  const PdfInfo(this.pages, this.sizes);
}

class PdfError implements Exception {
  final String message;
  final bool protected;
  const PdfError(this.message, {this.protected = false});
  @override
  String toString() => message;
}

/// Talks to the optional kfiles_pdf add-on, which uses Android's built-in PDF renderer.
class PdfNative {
  static const MethodChannel _ch = MethodChannel('kfiles/pdf');

  /// Returns null when the add-on is not part of this build.
  static Future<PdfInfo?> info(String path) async {
    try {
      final r = await _ch.invokeMethod<Map<Object?, Object?>>('info', {'path': path});
      if (r == null) return null;
      final pages = (r['pages'] as num).toInt();
      final flat = (r['sizes'] as List).map((e) => (e as num).toDouble()).toList();
      final sizes = <Size>[for (var i = 0; i + 1 < flat.length; i += 2) Size(flat[i], flat[i + 1])];
      return PdfInfo(pages, sizes);
    } on MissingPluginException {
      return null;
    } on PlatformException catch (e) {
      throw PdfError(e.message ?? 'This PDF cannot be opened.', protected: e.code == 'PROTECTED');
    }
  }

  static Future<Uint8List> render(String path, int page, int widthPx) async {
    try {
      final r = await _ch.invokeMethod<Uint8List>('render', {'path': path, 'page': page, 'width': widthPx});
      if (r == null) throw const PdfError('The page could not be drawn.');
      return r;
    } on PlatformException catch (e) {
      throw PdfError(e.message ?? 'The page could not be drawn.', protected: e.code == 'PROTECTED');
    }
  }
}
