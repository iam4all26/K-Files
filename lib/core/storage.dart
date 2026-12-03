import 'dart:io';

import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

class Prefs {
  static Future<String> get server async => (await SharedPreferences.getInstance()).getString('server') ?? '';
  static Future<String> get user async => (await SharedPreferences.getInstance()).getString('user') ?? '';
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
