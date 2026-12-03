import 'dart:convert';

import 'api.dart';

/// Client for sql_actions.php (the M-DB backend). Uses the same session and security token as the file manager.
class DbApi {
  static Future<Map<String, dynamic>> _call(String action, [Map<String, dynamic> f = const {}]) async {
    final j = await ApiClient.I.post(action, {'conn': 'default', ...f}, 0, 'sql_actions.php');
    return ApiClient.I.ok(j);
  }

  static List<Map<String, dynamic>> _list(dynamic v) =>
      (v as List? ?? const []).map((e) => Map<String, dynamic>.from(e as Map)).toList();

  static num n(dynamic v) => v is num ? v : (num.tryParse('$v') ?? 0);

  static Future<Map<String, dynamic>> serverInfo() async =>
      Map<String, dynamic>.from((await _call('server_info'))['data'] as Map);

  static Future<List<Map<String, dynamic>>> databases() async => _list((await _call('dbs'))['data']);
  static Future<void> createDb(String name) async => _call('create_db', {'name': name});
  static Future<void> dropDb(String db) async => _call('drop_db', {'db': db});
  static Future<void> renameDb(String db, String to) async => _call('rename_db', {'db': db, 'to': to});

  static Future<List<Map<String, dynamic>>> tables(String db) async => _list((await _call('tables', {'db': db}))['data']);

  static Future<Map<String, dynamic>> structure(String db, String table) async =>
      Map<String, dynamic>.from((await _call('structure', {'db': db, 'table': table}))['data'] as Map);

  static Future<Map<String, dynamic>> browse(String db, String table,
      {int page = 1, int per = 25, String sort = '', String dir = 'ASC', String search = ''}) async {
    final j = await _call('browse', {
      'db': db,
      'table': table,
      'page': '$page',
      'per': '$per',
      'sort': sort,
      'dir': dir,
      'search': search,
      'filters': '[]',
    });
    return Map<String, dynamic>.from(j['data'] as Map);
  }

  static Future<Map<String, dynamic>> rowGet(String db, String table, Map<String, dynamic> key) async =>
      Map<String, dynamic>.from((await _call('row_get', {'db': db, 'table': table, 'key': jsonEncode(key)}))['data'] as Map);

  /// data maps column to value (null saves NULL). mode is insert or update.
  static Future<Map<String, dynamic>> rowSave(String db, String table, String mode, Map<String, dynamic> data,
      {Map<String, dynamic> key = const {}}) {
    final cells = <String, dynamic>{for (final e in data.entries) e.key: {'v': e.value}};
    return _call('row_save', {'db': db, 'table': table, 'mode': mode, 'data': jsonEncode(cells), 'key': jsonEncode(key)});
  }

  static Future<int> rowsDelete(String db, String table, List<Map<String, dynamic>> keys) async {
    final j = await _call('rows_delete', {'db': db, 'table': table, 'keys': jsonEncode(keys)});
    return n(j['affected']).toInt();
  }

  static Future<Map<String, dynamic>> runSql(String db, String sql, {int max = 1000, bool stop = true}) =>
      _call('run_sql', {'db': db, 'sql': sql, 'max': '$max', 'stop': stop ? '1' : '0'});

  static Future<void> tableOp(String db, String table, String op, [Map<String, dynamic> args = const {}]) async =>
      _call('table_op', {'db': db, 'table': table, 'op': op, 'args': jsonEncode(args)});

  // MySQL users
  static Future<Map<String, dynamic>> usersList() => _call('users_list');
  static Future<void> userCreate(String user, String host, String password) async =>
      _call('user_create', {'user': user, 'host': host, 'password': password, 'hashed': '1'});
  static Future<void> userPassword(String user, String host, String password) async =>
      _call('user_password', {'user': user, 'host': host, 'password': password, 'hashed': '1'});
  static Future<void> userDelete(String user, String host) async => _call('user_delete', {'user': user, 'host': host});
}
