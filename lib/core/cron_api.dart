import 'dart:convert';

import 'api.dart';

class CronJob {
  final String key;
  final String minute;
  final String hour;
  final String day;
  final String month;
  final String weekday;
  final String command;
  const CronJob({required this.key, required this.minute, required this.hour, required this.day, required this.month, required this.weekday, required this.command});

  factory CronJob.fromJson(Map<String, dynamic> j) => CronJob(
        key: '${j['key'] ?? ''}',
        minute: '${j['minute'] ?? '*'}',
        hour: '${j['hour'] ?? '*'}',
        day: '${j['day'] ?? '*'}',
        month: '${j['month'] ?? '*'}',
        weekday: '${j['weekday'] ?? '*'}',
        command: '${j['command'] ?? ''}',
      );

  String get schedule => '$minute $hour $day $month $weekday';
}

class PhpBin {
  final String path;
  final String label;
  final bool isDefault;
  const PhpBin(this.path, this.label, this.isDefault);
}

class CronSite {
  final String domain;
  final String root;
  final String rel;
  final String type;
  final String php;
  final String label;
  final String bin;
  final String how;
  const CronSite({required this.domain, required this.root, required this.rel, required this.type, required this.php, required this.label, required this.bin, required this.how});

  factory CronSite.fromJson(Map<String, dynamic> j) => CronSite(
        domain: '${j['domain'] ?? ''}',
        root: '${j['root'] ?? ''}',
        rel: '${j['rel'] ?? ''}',
        type: '${j['type'] ?? ''}',
        php: '${j['php'] ?? ''}',
        label: '${j['label'] ?? ''}',
        bin: '${j['bin'] ?? ''}',
        how: '${j['how'] ?? ''}',
      );
}

class CronData {
  final bool linked;
  final List<CronJob> jobs;
  final List<PhpBin> php;
  final List<CronSite> sites;
  final String sitesNote;
  final String email;
  final String home;
  final String user;
  final String tz;
  final int offset;
  const CronData({
    required this.linked,
    this.jobs = const [],
    this.php = const [],
    this.sites = const [],
    this.sitesNote = '',
    this.email = '',
    this.home = '',
    this.user = '',
    this.tz = '',
    this.offset = 0,
  });
}

class CronSuggestion {
  final String path;
  final String rel;
  final String domain;
  final String php;
  final bool cron;
  const CronSuggestion(this.path, this.rel, this.domain, this.php, this.cron);
}

/// Talks to cron_actions.php (the cPanel cron table).
class CronApi {
  static Future<Map<String, dynamic>> _call(String action, [Map<String, dynamic> f = const {}]) async =>
      ApiClient.I.ok(await ApiClient.I.post(action, f, 0, 'cron_actions.php'));

  static List<Map<String, dynamic>> _list(dynamic v) => [for (final e in (v as List? ?? const [])) Map<String, dynamic>.from(e as Map)];

  static Future<CronData> load() async {
    final j = await _call('cron_list');
    if (j['linked'] != true) return const CronData(linked: false);
    return CronData(
      linked: true,
      jobs: [for (final r in _list(j['jobs'])) CronJob.fromJson(r)],
      php: [for (final r in _list(j['php'])) PhpBin('${r['path']}', '${r['label'] ?? r['path']}', r['default'] == true)],
      sites: [for (final r in _list(j['sites'])) CronSite.fromJson(r)],
      sitesNote: '${j['sites_note'] ?? ''}',
      email: '${j['email'] ?? ''}',
      home: '${j['home'] ?? ''}',
      user: '${j['user'] ?? ''}',
      tz: '${j['tz'] ?? ''}',
      offset: _int(j['offset']),
    );
  }

  static int _int(dynamic v) => v is num ? v.toInt() : (int.tryParse('$v') ?? 0);

  /// Links cPanel (the server tests the token against the Cron API first).
  static Future<void> link(String host, String user, String token) async => _call('cp_save', {'host': host, 'user': user, 'token': token});

  /// [job.key] empty adds a new job, otherwise that job is changed.
  static Future<void> save(CronJob job) async => _call('cron_save', {
        'job': jsonEncode({'key': job.key, 'command': job.command, 'minute': job.minute, 'hour': job.hour, 'day': job.day, 'month': job.month, 'weekday': job.weekday})
      });
  static Future<void> delete(String key) async => _call('cron_delete', {'key': key});
  static Future<void> setEmail(String email) async => _call('cron_email', {'email': email});

  static Future<List<CronSuggestion>> suggest() async => [
        for (final r in _list((await _call('cron_suggest'))['files']))
          CronSuggestion('${r['path']}', '${r['rel']}', '${r['domain'] ?? ''}', '${r['php'] ?? ''}', r['cron'] == true)
      ];

  static Future<CronData> sites({bool fresh = false}) async {
    final j = await _call('cron_sites', {'fresh': fresh ? '1' : '0'});
    return CronData(
      linked: true,
      sites: [for (final r in _list(j['sites'])) CronSite.fromJson(r)],
      sitesNote: '${j['sites_note'] ?? ''}',
      php: [for (final r in _list(j['php'])) PhpBin('${r['path']}', '${r['label'] ?? r['path']}', r['default'] == true)],
    );
  }

  /// Facts about a script: exists, size, PHP syntax result and the site / PHP version that owns it.
  static Future<Map<String, dynamic>> check(String relPath) async {
    final d = (await _call('cron_check', {'path': relPath}))['file'];
    return d is Map ? Map<String, dynamic>.from(d) : <String, dynamic>{};
  }
}
