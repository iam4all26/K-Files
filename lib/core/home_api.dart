import 'api.dart';

int _i(dynamic v) => v is num ? v.toInt() : (int.tryParse('$v') ?? 0);

class HomeFile {
  final String name;
  final String path;
  final int size;
  final int mtime;
  const HomeFile(this.name, this.path, this.size, this.mtime);
}

class HomeDb {
  final String name;
  final int tables;
  final int size;
  final String modified; // "2026-12-01 14:05:00" (UTC) or empty
  const HomeDb(this.name, this.tables, this.size, this.modified);
}

/// Everything the dashboard shows, from home_actions.php (the same data the website homepage uses).
class HomeData {
  final int now;
  final int? offset; // server seconds from UTC, null on an older server file
  final String tz;
  final bool hasFiles;
  final int filesTotal;
  final int filesNew30;
  final int filesBytes;
  final bool filesPartial;
  final Map<String, int> typesAll;
  final Map<String, int> typesD30;
  final List<HomeFile> recent;
  final int diskUsed;
  final int diskLimit;
  final bool dbOk;
  final int dbCount;
  final int dbBytes;
  final String dbError;
  final String dbVersion;
  final List<HomeDb> recentDbs;
  final int? domains;
  final String domainsMain;
  final int? cron;
  final int? backups;
  final int backupsLast;
  final String php;
  final bool phpOk;
  final String os;
  final int? load;
  final int? ramUsed;
  final int? ramTotal;
  final int? uptime;

  const HomeData({
    required this.now,
    required this.offset,
    required this.tz,
    required this.hasFiles,
    required this.filesTotal,
    required this.filesNew30,
    required this.filesBytes,
    required this.filesPartial,
    required this.typesAll,
    required this.typesD30,
    required this.recent,
    required this.diskUsed,
    required this.diskLimit,
    required this.dbOk,
    required this.dbCount,
    required this.dbBytes,
    required this.dbError,
    required this.dbVersion,
    required this.recentDbs,
    required this.domains,
    required this.domainsMain,
    required this.cron,
    required this.backups,
    required this.backupsLast,
    required this.php,
    required this.phpOk,
    required this.os,
    required this.load,
    required this.ramUsed,
    required this.ramTotal,
    required this.uptime,
  });

  static Map<String, int> _types(dynamic v) {
    final out = <String, int>{};
    if (v is Map) v.forEach((k, x) => out['$k'] = _i(x));
    return out;
  }

  factory HomeData.fromJson(Map<String, dynamic> j) {
    final f = j['files'] is Map ? Map<String, dynamic>.from(j['files'] as Map) : null;
    final types = f != null && f['types'] is Map ? Map<String, dynamic>.from(f['types'] as Map) : <String, dynamic>{};
    final disk = j['disk'] is Map ? Map<String, dynamic>.from(j['disk'] as Map) : <String, dynamic>{};
    final db = j['db'] is Map ? Map<String, dynamic>.from(j['db'] as Map) : <String, dynamic>{};
    final dom = j['domains'] is Map ? Map<String, dynamic>.from(j['domains'] as Map) : null;
    final cron = j['cron'] is Map ? Map<String, dynamic>.from(j['cron'] as Map) : null;
    final bak = j['backups'] is Map ? Map<String, dynamic>.from(j['backups'] as Map) : null;
    final srv = j['server'] is Map ? Map<String, dynamic>.from(j['server'] as Map) : <String, dynamic>{};
    final ram = srv['ram'] is Map ? Map<String, dynamic>.from(srv['ram'] as Map) : null;
    return HomeData(
      now: _i(j['now']),
      offset: j['offset'] == null ? null : _i(j['offset']),
      tz: '${j['tz'] ?? ''}',
      hasFiles: f != null,
      filesTotal: f == null ? 0 : _i(f['total']),
      filesNew30: f == null ? 0 : _i(f['new30']),
      filesBytes: f == null ? 0 : _i(f['bytes']),
      filesPartial: f != null && f['partial'] == true,
      typesAll: _types(types['all']),
      typesD30: _types(types['d30']),
      recent: [
        for (final r in (j['recent_files'] as List? ?? const []))
          HomeFile('${(r as Map)['name']}', '${r['path']}', _i(r['size']), _i(r['mtime']))
      ],
      diskUsed: _i(disk['used']),
      diskLimit: _i(disk['limit']),
      dbOk: db['ok'] == true,
      dbCount: _i(db['count']),
      dbBytes: _i(db['bytes']),
      dbError: '${db['error'] ?? ''}',
      dbVersion: '${db['version'] ?? ''}',
      recentDbs: [
        for (final r in (db['recent'] as List? ?? const [])) HomeDb('${(r as Map)['name']}', _i(r['tables']), _i(r['size']), r['modified'] == null ? '' : '${r['modified']}')
      ],
      domains: dom == null ? null : _i(dom['count']),
      domainsMain: dom == null ? '' : '${dom['main'] ?? ''}',
      cron: cron == null ? null : _i(cron['count']),
      backups: bak == null ? null : _i(bak['count']),
      backupsLast: bak == null ? 0 : _i(bak['last']),
      php: '${srv['php'] ?? ''}',
      phpOk: srv['php_ok'] == true,
      os: '${srv['os'] ?? ''}',
      load: srv['load'] == null ? null : _i(srv['load']),
      ramUsed: ram == null ? null : _i(ram['used']),
      ramTotal: ram == null ? null : _i(ram['total']),
      uptime: srv['uptime'] == null ? null : _i(srv['uptime']),
    );
  }

  /// [fresh] makes the server count the files again instead of using its 10 minute cache.
  static Future<HomeData> fetch({bool fresh = false}) async {
    final j = ApiClient.I.ok(await ApiClient.I.post('stats', {'fresh': fresh ? '1' : '0'}, 0, 'home_actions.php'));
    return HomeData.fromJson(j);
  }
}
