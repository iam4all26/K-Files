import 'package:flutter/services.dart';

/// Copies a file into the phone's public Downloads/KFiles folder.
/// Needs the optional kfiles_media_save plugin. Without it, [save] returns null and nothing else changes.
class PublicSave {
  static const MethodChannel _ch = MethodChannel('kfiles/media_save');

  /// Returns the saved location, or null when the plugin is not part of this build.
  static Future<String?> save(String path, String name) async {
    try {
      return await _ch.invokeMethod<String>('saveToDownloads', {'path': path, 'name': name, 'folder': 'KFiles'});
    } on MissingPluginException {
      return null;
    }
  }
}
