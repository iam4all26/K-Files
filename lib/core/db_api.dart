import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:dio/dio.dart';

import 'api.dart';
import 'models.dart';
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
  /// Returns the final name (cPanel adds your account prefix).
  static Future<String> createDb(String name, {String collation = ''}) async =>
      '${(await _call('create_db', {'name': name, 'collation': collation}))['name'] ?? name}';
  static Future<void> dropDb(String db) async => _call('drop_db', {'db': db});
  static Future<void> renameDb(String db, String to) async => _call('rename_db', {'db': db, 'to': to});

  static Future<List<Map<String, dynamic>>> tables(String db) async => _list((await _call('tables', {'db': db}))['data']);

  static Future<Map<String, dynamic>> structure(String db, String table) async =>
      Map<String, dynamic>.from((await _call('structure', {'db': db, 'table': table}))['data'] as Map);

  static Future<Map<String, dynamic>> browse(String db, String table,
      {int page = 1, int per = 25, String sort = '', String dir = 'ASC', String search = '', List<List<String>> filters = const []}) async {
    final j = await _call('browse', {
      'db': db,
      'table': table,
      'page': '$page',
      'per': '$per',
      'sort': sort,
      'dir': dir,
      'search': search,
      'filters': jsonEncode(filters),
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
  /// Returns the final user name (cPanel adds your account prefix).
  static Future<String> userCreate(String user, String host, String password) async =>
      '${(await _call('user_create', {'user': user, 'host': host, 'password': password, 'hashed': '1'}))['name'] ?? user}';
  static Future<void> userPassword(String user, String host, String password) async =>
      _call('user_password', {'user': user, 'host': host, 'password': password, 'hashed': '1'});
  static Future<void> userDelete(String user, String host) async => _call('user_delete', {'user': user, 'host': host});

  // table structure
  static Future<Map<String, dynamic>> charsets() async => Map<String, dynamic>.from((await _call('charsets'))['data'] as Map);

  static Future<String> createTable(String db, String name, List<Map<String, dynamic>> cols, Map<String, dynamic> opts) async =>
      '${(await _call('create_table', {'db': db, 'name': name, 'cols': jsonEncode(cols), 'opts': jsonEncode(opts)}))['sql']}';

  /// mode: add, change or drop. [old] is the current column name (change, drop). [pos]: '', FIRST or AFTER (with [after]).
  static Future<void> alterColumn(String db, String table, String mode, Map<String, dynamic> col,
          {String old = '', String pos = '', String after = ''}) async =>
      _call('alter_column', {'db': db, 'table': table, 'mode': mode, 'col': jsonEncode(col), 'old': old, 'pos': pos, 'after': after});

  static Future<void> indexAdd(String db, String table, String kind, String name, List<String> cols) async =>
      _call('index_add', {'db': db, 'table': table, 'kind': kind, 'name': name, 'cols': jsonEncode(cols)});
  static Future<void> indexDrop(String db, String table, String name) async => _call('index_drop', {'db': db, 'table': table, 'name': name});
  static Future<void> fkAdd(String db, String table, Map<String, dynamic> fk) async =>
      _call('fk_add', {'db': db, 'table': table, 'fk': jsonEncode(fk)});
  static Future<void> fkDrop(String db, String table, String name) async => _call('fk_drop', {'db': db, 'table': table, 'name': name});

  /// op: drop, drop_view, empty, optimize, repair, analyze, check. Returns the server's result rows (maintenance ops).
  static Future<List<Map<String, dynamic>>> bulk(String db, List<String> tables, String op) async =>
      _list((await _call('bulk', {'db': db, 'tables': jsonEncode(tables), 'op': op}))['data']);

  /// table_op with a result (optimize, repair, analyze, check return rows).
  static Future<List<Map<String, dynamic>>> tableOpRows(String db, String table, String op, [Map<String, dynamic> args = const {}]) async =>
      _list((await _call('table_op', {'db': db, 'table': table, 'op': op, 'args': jsonEncode(args)}))['data']);

  // server pages
  static Future<List<List<String>>> kv(String what) async => [
        for (final r in ((await _call('kv', {'what': what}))['data'] as List? ?? const [])) [for (final c in (r as List)) c == null ? '' : '$c']
      ];
  static Future<Map<String, dynamic>> grants() async => Map<String, dynamic>.from((await _call('grants'))['data'] as Map);
  static Future<List<String>> cpDatabases() async => [for (final x in ((await _call('cp_databases'))['data'] as List? ?? const [])) '$x'];

  /// Copies a file that is already on the hosting account into the import area. Returns the upload id.
  static Future<String> importServerFile(String path) async => '${(await _call('import_server_file', {'path': path}))['uid']}';

  // search, copy, collation, views / triggers / routines, processes
  static Future<List<Map<String, dynamic>>> searchDb(String db, String term, String mode) async =>
      _list((await _call('search_db', {'db': db, 'term': term, 'mode': mode, 'tables': '[]'}))['data']);

  static Future<int> copyDb(String db, String to, bool data) async =>
      n((await _call('copy_db', {'db': db, 'to': to, 'data': data ? '1' : '0'}))['tables']).toInt();

  static Future<void> dbCollation(String db, String collation) async => _call('db_collation', {'db': db, 'collation': collation});

  static Future<Map<String, dynamic>> objects(String db) async {
    final d = (await _call('objects', {'db': db}))['data'];
    return d is Map ? Map<String, dynamic>.from(d) : <String, dynamic>{};
  }

  /// type: PROCEDURE, FUNCTION, TRIGGER, EVENT or VIEW.
  static Future<String> objectDef(String db, String type, String name) async =>
      '${(await _call('object_def', {'db': db, 'type': type, 'name': name}))['sql'] ?? ''}';
  static Future<void> objectDrop(String db, String type, String name) async => _call('object_drop', {'db': db, 'type': type, 'name': name});

  static Future<List<Map<String, dynamic>>> processList() async => _list((await _call('processlist'))['data']);
  static Future<void> kill(int id) async => _call('kill', {'id': '$id'});

  // MySQL user privileges
  static Future<List<String>> privilegeNames() async =>
      [for (final p in ((await _call('users_mode'))['privs'] as List? ?? const [])) '$p'];

  /// database name -> privileges ('ALL PRIVILEGES' alone when everything is granted).
  static Future<Map<String, List<String>>> userPrivs(String user, String host) async {
    final d = (await _call('user_privs', {'user': user, 'host': host}))['data'];
    final out = <String, List<String>>{};
    if (d is Map) {
      d.forEach((k, v) => out['$k'] = [for (final x in (v as List? ?? const [])) '$x']);
    }
    return out;
  }

  /// [map]: database -> privileges; an empty list removes the user's access to that database.
  static Future<int> userPrivsSet(String user, String host, Map<String, List<String>> map) async =>
      n((await _call('user_privs_set', {'user': user, 'host': host, 'map': jsonEncode(map)}))['changed']).toInt();

  // cPanel link
  static Future<Map<String, dynamic>> cpStatus() => _call('cp_status');
  static Future<int> cpSave(String host, String user, String token) async =>
      n((await _call('cp_save', {'host': host, 'user': user, 'token': token}))['databases']).toInt();
  static Future<void> cpClear() async => _call('cp_clear');
  static Future<Map<String, dynamic>> cpGrantAll() => _call('cp_grant_all');

  // CSV import (the file is uploaded with importUpload first)
  static Future<List<List<String>>> csvPreview(String uid, String delim, String enc) async {
    final rows = (await _call('csv_preview', {'uid': uid, 'delim': delim, 'enc': enc}))['rows'];
    return [
      for (final r in (rows as List? ?? const [])) [for (final c in (r as List? ?? const [])) c == null ? '' : '$c']
    ];
  }

  /// One import step (about 18 seconds of work). Returns the raw reply: status 1 with done/offset/inserted/map, or status 0 with error.
  static Future<Map<String, dynamic>> csvRun(String db, String table, String uid, int offset, Map<String, dynamic> opts) async {
    if (!_resolved) await ensureConnection();
    return ApiClient.I.post('csv_run', _withConn({'db': db, 'table': table, 'uid': uid, 'offset': '$offset', 'opts': jsonEncode(opts)}), 0, 'sql_actions.php');
  }

  // ------------------------------------------------------------ export

  static String _uid() {
    final r = Random.secure();
    return List.generate(24, (_) => r.nextInt(16).toRadixString(16)).join();
  }

  static Map<String, dynamic> _withConn(Map<String, dynamic> f) => <String, dynamic>{if (conn.isNotEmpty) 'conn': conn, ...f};

  /// The server answers a failed export with JSON (HTTP 200). Turn that into an error and remove the file.
  static Future<void> _throwIfJsonError(String path) async {
    final f = File(path);
    if (!await f.exists()) return;
    if (await f.length() > 4096) return;
    final text = await f.readAsString().catchError((_) => '');
    if (text.trimLeft().startsWith('{') && text.contains('"status"')) {
      try {
        final j = jsonDecode(text);
        if (j is Map && j['status'] != 1) {
          await f.delete();
          throw ApiException('${j['error'] ?? 'Export failed.'}');
        }
      } on FormatException {
        return;
      }
    }
  }

  static Future<void> _downloadPost(String savePath, Map<String, dynamic> data, ProgressFn? onProgress, CancelToken? cancel) async {
    if (!_resolved) await ensureConnection();
    try {
      await ApiClient.I.dio.download(
        'sql_actions.php',
        savePath,
        data: _withConn(data),
        cancelToken: cancel,
        options: Options(
          method: 'POST',
          contentType: Headers.formUrlEncodedContentType,
          headers: {'X-CSRF-Token': ApiClient.I.csrf},
          validateStatus: (s) => s == 200,
          receiveTimeout: const Duration(minutes: 30),
        ),
        onReceiveProgress: (rec, tot) => onProgress?.call(null, 'Received ${fmtBytes(rec)}'),
      );
    } on DioException catch (e) {
      if (CancelToken.isCancel(e)) rethrow;
      final sc = e.response?.statusCode;
      if (sc != null && sc >= 300 && sc < 400) {
        ApiClient.I.onAuthLost?.call();
        throw ApiException('Session expired. Please sign in again.', auth: true);
      }
      throw ApiException('Export failed (${sc ?? 'network error'}).');
    }
    await _throwIfJsonError(savePath);
  }

  static Future<void> exportTables(String savePath,
      {required String db, required List<String> tables, required Map<String, dynamic> opts, ProgressFn? onProgress, CancelToken? cancel}) =>
      _downloadPost(savePath, {'action': 'export', 'db': db, 'tables': jsonEncode(tables), 'opts': jsonEncode(opts)}, onProgress, cancel);

  /// Looks for passwords, emails, tokens and similar data in the chosen tables (the privacy mask scan).
  static Future<Map<String, dynamic>> exportScan(String db, List<String> tables) async =>
      Map<String, dynamic>.from((await _call('export_scan', {'db': db, 'tables': jsonEncode(tables)}))['data'] as Map);

  /// format is csv, json or txt.
  static Future<void> exportQuery(String savePath,
      {required String db, required String sql, required String format, ProgressFn? onProgress, CancelToken? cancel}) =>
      _downloadPost(savePath, {'action': 'export_query', 'db': db, 'sql': sql, 'format': format}, onProgress, cancel);

  // ------------------------------------------------------------ import

  static String newUploadId() => _uid();

  static Future<void> importUpload(File f, String uid,
      {required ProgressFn onProgress, CancelToken? cancel}) async {
    if (!_resolved) await ensureConnection();
    final total = await f.length();
    final name = f.uri.pathSegments.last;
    final chunk = ApiClient.I.chunkSize;
    final raf = await f.open();
    try {
      var offset = 0;
      while (true) {
        final want = min(chunk, total - offset);
        final Uint8List bytes = want > 0 ? await raf.read(want) : Uint8List(0);
        final last = offset + bytes.length >= total;
        for (var attempt = 0;; attempt++) {
          String? retryMsg;
          try {
            final form = FormData.fromMap({
              ..._withConn({'action': 'import_chunk'}),
              'uid': uid,
              'name': name,
              'offset': '$offset',
              'total': '$total',
              'last': last ? '1' : '0',
              'chunk': MultipartFile.fromBytes(bytes, filename: 'chunk.bin'),
            });
            final r = await ApiClient.I.dio.post('sql_actions.php',
                data: form,
                options: Options(responseType: ResponseType.plain, headers: {'X-CSRF-Token': ApiClient.I.csrf}),
                cancelToken: cancel);
            final sc = r.statusCode ?? 0;
            if (sc == 401 || (sc >= 300 && sc < 400)) {
              ApiClient.I.onAuthLost?.call();
              throw ApiException('Session expired. Please sign in again.', auth: true);
            }
            Map<String, dynamic> j = {};
            try {
              final v = jsonDecode('${r.data}');
              if (v is Map) j = Map<String, dynamic>.from(v);
            } catch (_) {}
            if (j['status'] == 1) break;
            if (sc == 419) {
              retryMsg = 'Security token expired.';
            } else {
              throw ApiException(j.isEmpty ? 'Upload failed (HTTP $sc).' : '${(j['errors'] as List?)?.join('\n') ?? j['error'] ?? 'Upload failed.'}');
            }
          } on DioException catch (e) {
            if (CancelToken.isCancel(e)) rethrow;
            retryMsg = 'Network error during upload.';
          }
          if (attempt >= 2) throw ApiException('$retryMsg');
          await Future<void>.delayed(Duration(seconds: 2 * (attempt + 1)));
        }
        offset += bytes.length;
        onProgress(total == 0 ? 1.0 : offset / total, 'Uploading $name');
        if (last) break;
      }
    } finally {
      await raf.close();
    }
  }

  /// One import step (about 18 seconds of work). Returns the raw reply: status 1 with done/offset/executed, or status 0 with error.
  static Future<Map<String, dynamic>> importRun(String db, String uid, int offset, bool cont, String delim) async {
    if (!_resolved) await ensureConnection();
    return ApiClient.I.post('import_run', _withConn({'db': db, 'uid': uid, 'offset': '$offset', 'delim': delim, 'cont': cont ? '1' : '0'}), 0, 'sql_actions.php');
  }

  static Future<void> importDiscard(String uid) async {
    try {
      await _call('import_discard', {'uid': uid});
    } catch (_) {}
  }
}
