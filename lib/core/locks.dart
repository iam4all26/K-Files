import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'api.dart';
import 'models.dart';

/// Folders the person marked as locked. A locked folder cannot be deleted, trashed, moved or renamed from the app.
class FolderLocks extends ChangeNotifier {
  FolderLocks._();
  static final FolderLocks I = FolderLocks._();

  final Set<String> _paths = {};

  Future<void> load() async {
    final p = await SharedPreferences.getInstance();
    _paths.clear();
    try {
      final j = jsonDecode(p.getString('locked_folders') ?? '{}');
      if (j is Map && j[ApiClient.I.base] is List) {
        _paths.addAll((j[ApiClient.I.base] as List).map((e) => normPath('$e')));
      }
    } catch (_) {}
    notifyListeners();
  }

  Future<void> _save() async {
    final p = await SharedPreferences.getInstance();
    Map<String, dynamic> all = {};
    try {
      final j = jsonDecode(p.getString('locked_folders') ?? '{}');
      if (j is Map) all = Map<String, dynamic>.from(j);
    } catch (_) {}
    all[ApiClient.I.base] = _paths.toList();
    await p.setString('locked_folders', jsonEncode(all));
  }

  bool isLocked(String path) => _paths.contains(normPath(path));

  /// The locked folder that stops [item] from being removed or moved: the item itself, or a locked folder inside it.
  String? blockedBy(String item) {
    final n = normPath(item);
    for (final l in _paths) {
      if (l == n || l.startsWith('$n/')) return l;
    }
    return null;
  }

  Future<void> lock(String path) async {
    _paths.add(normPath(path));
    await _save();
    notifyListeners();
  }

  Future<void> unlock(String path) async {
    _paths.remove(normPath(path));
    await _save();
    notifyListeners();
  }
}
