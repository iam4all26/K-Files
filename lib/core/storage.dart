import 'dart:io';

import 'package:flutter/material.dart' show ThemeMode;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

class Prefs {
  static Future<String> get server async => (await SharedPreferences.getInstance()).getString('server') ?? '';
  static Future<String> get user async => (await SharedPreferences.getInstance()).getString('user') ?? '';
  static Future<ThemeMode> theme() async {
    final v = (await SharedPreferences.getInstance()).getString('theme') ?? 'system';
    return v == 'dark' ? ThemeMode.dark : (v == 'light' ? ThemeMode.light : ThemeMode.system);
  }

  static Future<void> saveTheme(ThemeMode m) async {
    await (await SharedPreferences.getInstance()).setString('theme', m == ThemeMode.dark ? 'dark' : (m == ThemeMode.light ? 'light' : 'system'));
  }

  static Future<String> lastFolder(String server) async {
    final v = (await SharedPreferences.getInstance()).getString('last_folder') ?? '';
    final i = v.indexOf('\n');
    if (i < 0 || v.substring(0, i) != server) return '.';
    final p = v.substring(i + 1);
    return p.isEmpty ? '.' : p;
  }

  static Future<void> saveLastFolder(String server, String path) async {
    await (await SharedPreferences.getInstance()).setString('last_folder', '$server\n$path');
  }

  static Future<int> density() async => (await SharedPreferences.getInstance()).getInt('density') ?? 1;
  static Future<void> saveDensity(int v) async => (await SharedPreferences.getInstance()).setInt('density', v);
  static Future<bool> gridView() async => (await SharedPreferences.getInstance()).getBool('grid') ?? false;
  static Future<void> saveGridView(bool v) async => (await SharedPreferences.getInstance()).setBool('grid', v);

  static Future<List<String>> sqlHistory() async => (await SharedPreferences.getInstance()).getStringList('sql_history') ?? <String>[];
  static Future<void> addSqlHistory(String q) async {
    final p = await SharedPreferences.getInstance();
    final l = p.getStringList('sql_history') ?? <String>[];
    l.remove(q);
    l.insert(0, q);
    if (l.length > 30) l.removeRange(30, l.length);
    await p.setStringList('sql_history', l);
  }

  static Future<void> clearSqlHistory() async => (await SharedPreferences.getInstance()).remove('sql_history');

  static Future<String> dbConn() async => (await SharedPreferences.getInstance()).getString('db_conn') ?? '';
  static Future<void> saveDbConn(String id) async => (await SharedPreferences.getInstance()).setString('db_conn', id);

  static Future<bool> publicDownload() async => (await SharedPreferences.getInstance()).getBool('public_dl') ?? false;
  static Future<void> savePublicDownload(bool v) async => (await SharedPreferences.getInstance()).setBool('public_dl', v);

  static Future<bool> editorWrap() async => (await SharedPreferences.getInstance()).getBool('editor_wrap') ?? false;
  static Future<void> saveEditorWrap(bool v) async => (await SharedPreferences.getInstance()).setBool('editor_wrap', v);

  static Future<void> saveLogin(String server, String user) async {
    final p = await SharedPreferences.getInstance();
    await p.setString('server', server);
    await p.setString('user', user);
  }
}

Future<Directory> downloadDir() async {
  Directory? base;
  try {
    base = await getExternalStorageDirectory();
  } catch (_) {}
  base ??= await getApplicationDocumentsDirectory();
  final d = Directory('${base.path}/Downloads');
  if (!await d.exists()) await d.create(recursive: true);
  return d;
}

Future<String> uniqueLocalPath(Directory dir, String name) async {
  var target = '${dir.path}/$name';
  if (!await File(target).exists()) return target;
  final dot = name.lastIndexOf('.');
  final stem = dot > 0 ? name.substring(0, dot) : name;
  final ext = dot > 0 ? name.substring(dot) : '';
  for (var i = 1; i < 1000; i++) {
    target = '${dir.path}/$stem ($i)$ext';
    if (!await File(target).exists()) return target;
  }
  return '${dir.path}/${DateTime.now().millisecondsSinceEpoch}_$name';
}
