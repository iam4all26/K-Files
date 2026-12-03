import 'dart:convert';

import 'api.dart';
import 'storage.dart';

/// Client for sql_actions.php (the M-DB backend). Uses the same session and security token as the file manager.
class DbApi {
  /// Id of the saved MySQL connection in use (empty until resolved).
  static String conn = '';
  static List<Map<String, dynamic>> conns = [];
  static bool _resolved = false;

  static Future<Map<String, dynamic>> _call(String action, [Map<String, dynamic> f = const {}]) async {
    if (!_resolved && !action.startsWith('conn_') && !action.startsWith('cp_')) await ensureConnection();
    final fields = <String, dynamic>{if (conn.isNotEmpty) 'conn': conn, ...f};
    final j = await ApiClient.I.post(action, fields, 0, 'sql_actions.php');
    return ApiClient.I.ok(j);
  }

  static Future<List<Map<String, dynamic>>> connList() async => _list((await _call('conn_list'))['data']);

  /// Picks the saved connection (the last one used, else the default, else the first). False when none exist.
  static Future<bool> ensureConnection({bool force = false}) async {
    if (_resolved && !force) return conn.isNotEmpty;
    _resolved = true;
    conns = await connList();
    if (conns.isEmpty) {
      conn = '';
      return false;
    }
    final saved = await Prefs.dbConn();
    String pick = conns.first['id'] as String? ?? '${conns.first['id']}';
    if (conns.any((c) => '${c['id']}' == 'default')) pick = 'default';
    if (saved.isNotEmpty && conns.any((c) => '${c['id']}' == saved)) pick = saved;
    conn = pick;
    return true;
  }

  static Future<void> selectConn(String id) async {
    conn = id;
    await Prefs.saveDbConn(id);
  }

  static String get connName {
    for (final c in conns) {
      if ('${c['id']}' == conn) return '${c['name']}';
    }
    return 'MySQL';
  }

  static Future<String> connTest(Map<String, String> f) async => '${(await _call('conn_test', f))['version']}';
  static Future<String> connSave(Map<String, String> f) async => '${(await _call('conn_save', f))['id']}';
  static Future<void> connDelete(String id) async => _call('conn_delete', {'id': id});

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
