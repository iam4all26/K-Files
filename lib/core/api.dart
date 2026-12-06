import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:cookie_jar/cookie_jar.dart';
import 'package:dio/dio.dart';
import 'package:dio_cookie_manager/dio_cookie_manager.dart';
import 'package:path_provider/path_provider.dart';

import 'models.dart';

class ApiException implements Exception {
  final String message;
  final bool auth;
  ApiException(this.message, {this.auth = false});
  @override
  String toString() => message;
}

typedef ProgressFn = void Function(double? fraction, String label);

class ApiClient {
  ApiClient._();
  static final ApiClient I = ApiClient._();

  static const String _ua =
      'Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0 Mobile Safari/537.36 KFiles/1.0';

  Dio? _dio;
  PersistCookieJar? _jar;
  String base = '';
  String csrf = '';
  int chunkSize = 1048576;
  Map<String, dynamic> lastStats = {};
  void Function()? onAuthLost;

  String get userAgent => _ua;

  /// Cookie header for players that fetch files by themselves (they must send the same session and browser id).
  Future<String> cookieHeader() async {
    final jar = _jar;
    if (jar == null) return '';
    final cookies = await jar.loadForRequest(Uri.parse('$base/'));
    return cookies.map((c) => '${c.name}=${c.value}').join('; ');
  }

  Dio get dio {
    final d = _dio;
    if (d == null) throw ApiException('Not connected to a server.');
    return d;
  }

  static String normalizeBase(String raw) {
    var u = raw.trim();
    if (u.isEmpty) return u;
    if (!u.startsWith('http://') && !u.startsWith('https://')) u = 'https://$u';
    u = u.replaceAll(RegExp(r'[?#].*$'), '');
    u = u.replaceAll(RegExp(r'/(index|home|dashboard)\.php$'), '');
    while (u.endsWith('/')) {
      u = u.substring(0, u.length - 1);
    }
    return u;
  }

  Future<void> configure(String rawBase) async {
    final nb = normalizeBase(rawBase);
    if (_dio != null && nb == base) return;
    base = nb;
    final dir = await getApplicationDocumentsDirectory();
    _jar = PersistCookieJar(ignoreExpires: true, storage: FileStorage('${dir.path}/.cookies'));
    final d = Dio(BaseOptions(
      baseUrl: '$base/',
      followRedirects: false,
      validateStatus: (s) => s != null && s < 500,
      connectTimeout: const Duration(seconds: 25),
      receiveTimeout: const Duration(seconds: 90),
      sendTimeout: const Duration(minutes: 3),
      headers: {'User-Agent': _ua},
    ));
    d.interceptors.add(CookieManager(_jar!));
    _dio = d;
  }

  // ---------------------------------------------------------------- session

  Map<String, dynamic> _json(dynamic data) {
    if (data is Map) return Map<String, dynamic>.from(data);
    if (data is String) {
      try {
        final v = jsonDecode(data);
        if (v is Map) return Map<String, dynamic>.from(v);
      } catch (_) {}
    }
    return <String, dynamic>{};
  }

  Future<bool> _fetchToken() async {
    try {
      final r = await dio.get('actions.php',
          queryParameters: {'token': '1'}, options: Options(responseType: ResponseType.plain));
      if (r.statusCode == 200) {
        final j = _json(r.data);
        final t = '${j['token'] ?? ''}';
        if (j['status'] == 1 && t.isNotEmpty) {
          csrf = t;
          return true;
        }
      }
    } catch (_) {}
    return false;
  }

  Future<void> _refreshToken() async {
    if (!await _fetchToken()) {
      onAuthLost?.call();
      throw ApiException('Session expired. Please sign in again.', auth: true);
    }
  }

  /// Reuses the saved session cookie. Returns true when the server still accepts it.
  Future<bool> restoreSession() async {
    final ok = await _fetchToken();
    if (ok) await loadStats();
    return ok;
  }

  Future<void> login(String user, String pass, bool remember) async {
    Response r1;
    try {
      r1 = await dio.get('index.php', options: Options(responseType: ResponseType.plain));
    } on DioException catch (e) {
      throw ApiException(_netMsg(e));
    }
    final alreadyIn = r1.statusCode != null && r1.statusCode! >= 300 && r1.statusCode! < 400;
    if (!alreadyIn) {
      final html = '${r1.data}';
      final m = RegExp(r'name="csrf-token"\s+content="([^"]+)"').firstMatch(html);
      if (m == null) {
        throw ApiException('This address does not look like an M-Files login page. Check the server address.');
      }
      final token = m.group(1)!;
      Response r2;
      try {
        r2 = await dio.post('index.php',
            data: {
              'csrf': token,
              'next': 'home.php',
              'username': user,
              'password': pass,
              if (remember) 'remember': '1',
            },
            options: Options(contentType: Headers.formUrlEncodedContentType, responseType: ResponseType.plain));
      } on DioException catch (e) {
        throw ApiException(_netMsg(e));
      }
      final sc = r2.statusCode ?? 0;
      if (sc < 300 || sc >= 400) {
        final em = RegExp(r'<div class="alert">(.*?)</div>', dotAll: true).firstMatch('${r2.data}');
        throw ApiException(em != null ? em.group(1)!.trim() : 'Sign in failed (HTTP $sc).');
      }
    }
    if (!await _fetchToken()) {
      throw ApiException('Signed in, but the session was not kept. Check that the address uses the right http or https.');
    }
    await loadStats();
  }

  Future<void> logout() async {
    try {
      await dio.get('logout.php', options: Options(responseType: ResponseType.plain));
    } catch (_) {}
    try {
      await _jar?.deleteAll();
    } catch (_) {}
    csrf = '';
  }

  // ------------------------------------------------------------------ core

  String _netMsg(DioException e) {
    switch (e.type) {
      case DioExceptionType.connectionTimeout:
      case DioExceptionType.sendTimeout:
      case DioExceptionType.receiveTimeout:
        return 'The server took too long to answer.';
      case DioExceptionType.connectionError:
        return 'Cannot reach the server. Check the address and your internet connection.';
      case DioExceptionType.badCertificate:
        return 'The server certificate is not trusted.';
      case DioExceptionType.badResponse:
        return 'The server answered with HTTP ${e.response?.statusCode}.';
      case DioExceptionType.cancel:
        return 'Cancelled.';
      default:
        return e.message ?? 'Network error.';
    }
  }

  String? _errs(Map<String, dynamic> j) {
    final e = j['errors'];
    if (e is List && e.isNotEmpty) return e.map((x) => '$x').join('\n');
    return null;
  }

  Map<String, dynamic> _ok(Map<String, dynamic> j) {
    if (j['status'] == 1) return j;
    throw ApiException(_errs(j) ?? 'The server could not complete this action.');
  }

  Future<Map<String, dynamic>> post(String action, [Map<String, dynamic> fields = const {}, int retry = 0, String file = 'actions.php']) async {
    final data = <String, dynamic>{'action': action}..addAll(fields);
    Response r;
    try {
      r = await dio.post(file,
          data: data,
          options: Options(
            contentType: Headers.formUrlEncodedContentType,
            responseType: ResponseType.plain,
            headers: {'X-CSRF-Token': csrf},
          ));
    } on DioException catch (e) {
      throw ApiException(_netMsg(e));
    }
    if (r.statusCode == 401 || (r.statusCode != null && r.statusCode! >= 300 && r.statusCode! < 400)) {
      onAuthLost?.call();
      throw ApiException('Session expired. Please sign in again.', auth: true);
    }
    if (r.statusCode == 419 && retry < 1) {
      await _refreshToken();
      return post(action, fields, retry + 1, file);
    }
    final j = _json(r.data);
    if (j.isEmpty) throw ApiException('Unexpected reply from the server (HTTP ${r.statusCode}).');
    return j;
  }

  Map<String, dynamic> ok(Map<String, dynamic> j) => _ok(j);

  String _arr(List<String> items) => jsonEncode(items);

  // ------------------------------------------------------------ operations

  Future<ListResult> list(String path, {bool hidden = true, bool dirsOnly = false}) async {
    final j = _ok(await post('list', {'path': path, 'hidden': hidden ? '1' : '0', 'dirs': dirsOnly ? '1' : '0'}));
    final data = (j['data'] as List? ?? const []);
    return ListResult(
      '${j['cwd'] ?? path}',
      data.map((e) => FileEntry.fromJson(Map<String, dynamic>.from(e as Map))).toList(),
    );
  }

  Future<List<FileEntry>> search(String path, String q, {bool content = false, bool hidden = true}) async {
    final j = _ok(await post('search', {
      'path': path,
      'q': q,
      'content': content ? '1' : '0',
      'hidden': hidden ? '1' : '0',
    }));
    final data = (j['data'] as List? ?? const []);
    return data.map((e) => FileEntry.fromJson(Map<String, dynamic>.from(e as Map))).toList();
  }

  Future<Map<String, dynamic>> loadStats() async {
    try {
      final j = _ok(await post('stats'));
      lastStats = j;
      final c = j['chunk'];
      if (c is num && c > 0) chunkSize = c.toInt();
      return j;
    } on ApiException catch (e) {
      if (e.auth) rethrow;
      return lastStats;
    }
  }

  Future<Map<String, dynamic>> info(List<String> items) async => _ok(await post('info', {'items': _arr(items)}));

  Future<void> mkdir(String dir, String name) async => _ok(await post('mkdir', {'path': dir, 'name': name}));
  Future<void> mkfile(String dir, String name) async => _ok(await post('mkfile', {'path': dir, 'name': name}));
  Future<void> rename(String path, String newName) async =>
      _ok(await post('rename', {'path': path, 'newname': newName}));

  Future<List<String>> createStructure(String dir, String text) async {
    final j = _ok(await post('create_structure', {'path': dir, 'structure': text}));
    final l = j['log'];
    return l is List ? l.map((x) => '$x').toList() : <String>[];
  }

  /// op is copy or move. conflict is ask, skip, rename or overwrite.
  /// Returns the raw map: status 2 means name conflicts (see the conflicts list).
  Future<Map<String, dynamic>> transfer(String op, List<String> items, String dest, String conflict) async {
    final j = await post(op, {'items': _arr(items), 'dest': dest, 'conflict': conflict});
    if (j['status'] == 1 || j['status'] == 2) return j;
    throw ApiException(_errs(j) ?? 'The server could not complete this action.');
  }

  Future<Map<String, dynamic>> trash(List<String> items) async => _ok(await post('trash', {'items': _arr(items)}));
  Future<Map<String, dynamic>> restore(List<String> items) async => _ok(await post('restore', {'items': _arr(items)}));
  Future<Map<String, dynamic>> deleteForever(List<String> items) async =>
      _ok(await post('delete', {'items': _arr(items)}));
  Future<Map<String, dynamic>> emptyTrash() async => _ok(await post('empty_trash'));

  Future<void> chmod(List<String> items, String mode, bool fix) async =>
      _ok(await post('chmod', {'items': _arr(items), 'mode': mode, 'fix': fix ? '1' : '0'}));

  /// Returns the raw map: status 1 saved, status 3 means the file changed on the server.
  Future<Map<String, dynamic>> save(String path, String content, int mtime, bool force) async {
    final j = await post('save', {
      'path': path,
      'content_b64': base64Encode(utf8.encode(content)),
      'mtime': '$mtime',
      'force': force ? '1' : '0',
    });
    if (j['status'] == 1 || j['status'] == 3) return j;
    throw ApiException(_errs(j) ?? 'The file could not be saved.');
  }

  /// Needs the updated actions.php on the server. Lists what an extraction would create and replace.
  Future<Map<String, dynamic>> archivePlan(String path, String mode, String dest) async =>
      _ok(await post('archive_plan', {'path': path, 'mode': mode, 'dest': dest}));

  /// Needs the updated actions.php and includes/doc_preview.php. Reads a .docx or .xlsx file on the server.
  Future<Map<String, dynamic>> docPreview(String path, {int sheet = 0}) async =>
      _ok(await post('doc_preview', {'path': path, 'sheet': '$sheet'}));

  Future<Map<String, dynamic>> lint(String path) async => _ok(await post('lint', {'path': path}));

  // ------------------------------------------------------------------ zip

  /// keep false only counts files and media types (used before a zip download); nothing is created on the server.
  Future<Map<String, dynamic>> zipScan(List<String> items, String dir, String name, {bool keep = true}) async =>
      _ok(await post('zip_scan', {'items': _arr(items), 'path': dir, 'name': name, 'keep': keep ? '1' : '0'}));

  Future<void> zipCancel(String job) async {
    try {
      await post('zip_cancel', {'job': job});
    } catch (_) {}
  }

  double? _pct(Map<String, dynamic> r) {
    final p = r['percent'];
    return p is num ? (p.toDouble() / 100).clamp(0.0, 1.0).toDouble() : null;
  }

  Future<Map<String, dynamic>> zipRun({
    required List<String> items,
    required String dir,
    required String name,
    required String job,
    required List<String> skip,
    required String mode,
    required ProgressFn onProgress,
    required bool Function() cancelled,
  }) async {
    var r = _ok(await post('zip_start', {
      'items': _arr(items),
      'path': dir,
      'name': name,
      'job': job,
      'skip': jsonEncode(skip),
      'mode': mode,
    }));
    while (r['done'] != true) {
      if (cancelled()) {
        await zipCancel(job);
        throw ApiException('Cancelled.');
      }
      onProgress(_pct(r), '${r['files_done'] ?? 0} of ${r['files'] ?? 0} files');
      r = _ok(await post('zip_step', {'job': job}));
    }
    return r;
  }

  /// mode is here, folder or path (path needs dest). Handles zip with progress, other types in one call.
  Future<Map<String, dynamic>> extractRun({
    required FileEntry entry,
    required String mode,
    String dest = '',
    required ProgressFn onProgress,
    required bool Function() cancelled,
  }) async {
    if (entry.archive != 'zip') {
      onProgress(null, entry.name);
      return _ok(await post('extract', {'path': entry.path, 'mode': mode, 'dest': dest}));
    }
    var r = _ok(await post('unzip_start', {'path': entry.path, 'mode': mode, 'dest': dest}));
    final job = '${r['job'] ?? ''}';
    while (r['done'] != true) {
      if (cancelled()) {
        await zipCancel(job);
        throw ApiException('Cancelled.');
      }
      onProgress(_pct(r), '${r['files_done'] ?? 0} of ${r['files'] ?? 0} files');
      r = _ok(await post('unzip_step', {'job': job}));
    }
    return r;
  }

  // ------------------------------------------------------- upload/download

  String _hex(int n) {
    final rnd = Random.secure();
    return List.generate(n, (_) => rnd.nextInt(16).toRadixString(16)).join();
  }

  Future<void> upload(
    String dir,
    File f, {
    String? name,
    bool overwrite = false,
    ProgressFn? onProgress,
    CancelToken? cancel,
  }) async {
    final total = await f.length();
    final fname = name ?? f.uri.pathSegments.last;
    final uid = _hex(24);
    final raf = await f.open();
    try {
      var offset = 0;
      while (true) {
        final want = min(chunkSize, total - offset);
        final Uint8List bytes = want > 0 ? await raf.read(want) : Uint8List(0);
        final last = offset + bytes.length >= total;
        for (var attempt = 0;; attempt++) {
          String? retryMsg;
          try {
            final form = FormData.fromMap({
              'action': 'upload',
              'path': dir,
              'name': fname,
              'uid': uid,
              'offset': '$offset',
              'total': '$total',
              'last': last ? '1' : '0',
              'overwrite': overwrite ? '1' : '0',
              'chunk': MultipartFile.fromBytes(bytes, filename: 'chunk.bin'),
            });
            final r = await dio.post('actions.php',
                data: form,
                options: Options(responseType: ResponseType.plain, headers: {'X-CSRF-Token': csrf}),
                cancelToken: cancel);
            final sc = r.statusCode ?? 0;
            if (sc == 401 || (sc >= 300 && sc < 400)) {
              onAuthLost?.call();
              throw ApiException('Session expired. Please sign in again.', auth: true);
            }
            if (sc == 419) {
              await _refreshToken();
              retryMsg = 'Security token expired.';
            } else {
              final j = _json(r.data);
              if (j['status'] != 1) throw ApiException(_errs(j) ?? 'Upload failed (HTTP $sc).');
              break;
            }
          } on DioException catch (e) {
            if (CancelToken.isCancel(e)) rethrow;
            retryMsg = _netMsg(e);
          }
          if (attempt >= 2) throw ApiException(retryMsg ?? 'Upload failed.');
          await Future.delayed(Duration(seconds: 2 * (attempt + 1)));
        }
        offset += bytes.length;
        onProgress?.call(total == 0 ? 1.0 : offset / total, fname);
        if (last) break;
      }
    } finally {
      await raf.close();
    }
  }

  /// Sends one chunk of a resumable upload (the server appends at [offset] for the same [uid]).
  Future<void> uploadChunk({
    required String dir,
    required String name,
    required String uid,
    required int offset,
    required int total,
    required bool last,
    required Uint8List bytes,
    bool overwrite = false,
    CancelToken? cancel,
  }) async {
    for (var attempt = 0;; attempt++) {
      String? retryMsg;
      try {
        final form = FormData.fromMap({
          'action': 'upload',
          'path': dir,
          'name': name,
          'uid': uid,
          'offset': '$offset',
          'total': '$total',
          'last': last ? '1' : '0',
          'overwrite': overwrite ? '1' : '0',
          'chunk': MultipartFile.fromBytes(bytes, filename: 'chunk.bin'),
        });
        final r = await dio.post('actions.php',
            data: form, options: Options(responseType: ResponseType.plain, headers: {'X-CSRF-Token': csrf}), cancelToken: cancel);
        final sc = r.statusCode ?? 0;
        if (sc == 401 || (sc >= 300 && sc < 400)) {
          onAuthLost?.call();
          throw ApiException('Session expired. Please sign in again.', auth: true);
        }
        if (sc == 419) {
          await _refreshToken();
          retryMsg = 'Security token expired.';
        } else {
          final j = _json(r.data);
          if (j['status'] != 1) throw ApiException(_errs(j) ?? 'Upload failed (HTTP $sc).');
          return;
        }
      } on DioException catch (e) {
        if (CancelToken.isCancel(e)) rethrow;
        retryMsg = _netMsg(e);
      }
      if (attempt >= 2) throw ApiException(retryMsg ?? 'Upload failed.');
      await Future<void>.delayed(Duration(seconds: 2 * (attempt + 1)));
    }
  }

  Future<void> downloadTo(
    String savePath, {
    String? file,
    List<String>? items,
    String skip = '',
    String mode = 'fast',
    ProgressFn? onProgress,
    CancelToken? cancel,
  }) async {
    final q = <String, dynamic>{};
    if (file != null) {
      q['file'] = file;
    } else {
      q['items'] = _arr(items ?? const []);
      if (skip.isNotEmpty) q['skip'] = skip;
      q['mode'] = mode;
    }
    try {
      await dio.download(
        'download.php',
        savePath,
        queryParameters: q,
        cancelToken: cancel,
        options: Options(validateStatus: (s) => s == 200, receiveTimeout: const Duration(minutes: 30)),
        onReceiveProgress: (rec, tot) {
          onProgress?.call(tot > 0 ? rec / tot : null, tot > 0 ? '${fmtBytes(rec)} of ${fmtBytes(tot)}' : fmtBytes(rec));
        },
      );
    } on DioException catch (e) {
      if (CancelToken.isCancel(e)) rethrow;
      final sc = e.response?.statusCode;
      if (sc != null && sc >= 300 && sc < 400) {
        onAuthLost?.call();
        throw ApiException('Session expired. Please sign in again.', auth: true);
      }
      if (sc == 403) throw ApiException('Access denied or the file is not readable.');
      if (sc == 404) throw ApiException('Nothing to download.');
      throw ApiException(_netMsg(e));
    }
  }

  /// Reads part of a file (start to end, both included) without downloading all of it.
  Future<Uint8List> fetchRange(String path, int start, int end) async {
    try {
      final r = await dio.get<List<int>>('download.php',
          queryParameters: {'file': path},
          options: Options(responseType: ResponseType.bytes, headers: {'Range': 'bytes=$start-$end'}, validateStatus: (s) => s == 200 || s == 206));
      var data = r.data ?? const <int>[];
      if (data.length > end - start + 1) data = data.sublist(0, end - start + 1);
      return Uint8List.fromList(data);
    } on DioException catch (e) {
      final sc = e.response?.statusCode;
      if (sc == 416) return Uint8List(0); // asked past the end of the file
      if (sc != null && sc >= 300 && sc < 400) {
        onAuthLost?.call();
        throw ApiException('Session expired. Please sign in again.', auth: true);
      }
      throw ApiException(sc == 403 ? 'The file is not readable.' : _netMsg(e));
    }
  }

  Future<Uint8List> fetchBytes(String path, {bool inline = false}) async {
    try {
      final r = await dio.get<List<int>>('download.php',
          queryParameters: {'file': path, if (inline) 'inline': '1'},
          options: Options(responseType: ResponseType.bytes, validateStatus: (s) => s == 200));
      return Uint8List.fromList(r.data ?? const <int>[]);
    } on DioException catch (e) {
      final sc = e.response?.statusCode;
      if (sc != null && sc >= 300 && sc < 400) {
        onAuthLost?.call();
        throw ApiException('Session expired. Please sign in again.', auth: true);
      }
      throw ApiException(sc == 403 ? 'The file is not readable.' : _netMsg(e));
    }
  }
}
