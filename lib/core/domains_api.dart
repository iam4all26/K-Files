import 'api.dart';

class DomainEntry {
  final String domain;
  final String type; // main, addon, sub or alias
  final String root; // folder relative to the home folder
  final bool wildcard;
  final String sub;
  final String rootdomain;
  const DomainEntry({required this.domain, required this.type, required this.root, required this.wildcard, required this.sub, required this.rootdomain});

  factory DomainEntry.fromJson(Map<String, dynamic> j) => DomainEntry(
        domain: '${j['domain'] ?? ''}',
        type: '${j['type'] ?? ''}',
        root: '${j['root'] ?? ''}',
        wildcard: j['wildcard'] == true,
        sub: '${j['sub'] ?? ''}',
        rootdomain: '${j['rootdomain'] ?? ''}',
      );
}

class RedirectEntry {
  final String domain;
  final String src;
  final String dest;
  final String type;
  final bool wildcard;
  final String docroot;
  const RedirectEntry({required this.domain, required this.src, required this.dest, required this.type, required this.wildcard, required this.docroot});

  factory RedirectEntry.fromJson(Map<String, dynamic> j) => RedirectEntry(
        domain: '${j['domain'] ?? ''}',
        src: '${j['src'] ?? ''}',
        dest: '${j['dest'] ?? ''}',
        type: '${j['type'] ?? ''}',
        wildcard: j['wildcard'] == true,
        docroot: '${j['docroot'] ?? ''}',
      );
}

class DnsResult {
  final String domain;
  final List<String> a;
  final List<String> ns;
  final String serverIp;
  final bool? pointsHere;
  final bool? wildcardDns;
  final bool available;
  const DnsResult({required this.domain, required this.a, required this.ns, required this.serverIp, required this.pointsHere, required this.wildcardDns, required this.available});

  factory DnsResult.fromJson(Map<String, dynamic> j) => DnsResult(
        domain: '${j['domain'] ?? ''}',
        a: [for (final x in (j['a'] as List? ?? const [])) '$x'],
        ns: [for (final x in (j['ns'] as List? ?? const [])) '$x'],
        serverIp: '${j['server_ip'] ?? ''}',
        pointsHere: j['points_here'] is bool ? j['points_here'] as bool : null,
        wildcardDns: j['wildcard_dns'] is bool ? j['wildcard_dns'] as bool : null,
        available: j['dns_available'] == true,
      );

  /// ok, bad (no A record), away (points elsewhere) or na (cannot tell), as the website shows it.
  String get status => !available ? 'na' : (a.isEmpty ? 'bad' : (pointsHere == false ? 'away' : 'ok'));
}

class DomainsData {
  final bool linked;
  final List<DomainEntry> domains;
  final Map<String, String> roots; // domains you can put subdomains / aliases under -> their folder
  final String main;
  final String mainRoot;
  final String ip;
  final String home;
  final List<RedirectEntry> redirects;
  const DomainsData({required this.linked, this.domains = const [], this.roots = const {}, this.main = '', this.mainRoot = '', this.ip = '', this.home = '', this.redirects = const []});

  String get user {
    final parts = home.split('/').where((x) => x.isNotEmpty).toList();
    return parts.isEmpty ? '' : parts.last;
  }
}

/// Talks to domains_actions.php (domains, subdomains, addon domains, aliases and redirects through cPanel).
class DomainsApi {
  static Future<Map<String, dynamic>> _call(String action, [Map<String, dynamic> f = const {}]) async =>
      ApiClient.I.ok(await ApiClient.I.post(action, f, 0, 'domains_actions.php'));

  static List<Map<String, dynamic>> _list(dynamic v) => [for (final e in (v as List? ?? const [])) Map<String, dynamic>.from(e as Map)];

  static Future<DomainsData> load() async {
    final j = await _call('dm_list');
    if (j['linked'] != true) return const DomainsData(linked: false);
    var red = <RedirectEntry>[];
    try {
      red = await redirects();
    } catch (_) {}
    final roots = <String, String>{};
    if (j['roots'] is Map) (j['roots'] as Map).forEach((k, v) => roots['$k'] = '$v');
    return DomainsData(
      linked: true,
      domains: [for (final r in _list(j['domains'])) DomainEntry.fromJson(r)],
      roots: roots,
      main: '${j['main'] ?? ''}',
      mainRoot: '${j['main_root'] ?? ''}',
      ip: '${j['ip'] ?? ''}',
      home: '${j['home'] ?? ''}',
      redirects: red,
    );
  }

  static Future<void> link(String host, String user, String token) async => _call('cp_save', {'host': host, 'user': user, 'token': token});

  static Future<List<RedirectEntry>> redirects() async => [for (final r in _list((await _call('dm_redirects'))['redirects'])) RedirectEntry.fromJson(r)];

  /// Returns the full domain name that was created.
  static Future<String> addSub(String label, String root, String dir) async => '${(await _call('dm_add_sub', {'label': label, 'root': root, 'dir': dir}))['domain']}';
  static Future<String> addAddon(String domain, String dir) async => '${(await _call('dm_add_addon', {'domain': domain, 'dir': dir}))['domain']}';
  static Future<String> addAlias(String domain, String target) async => '${(await _call('dm_add_alias', {'domain': domain, 'target': target}))['domain']}';
  static Future<void> setRoot(String domain, String dir) async => _call('dm_root', {'domain': domain, 'dir': dir});
  static Future<void> delete(String domain) async => _call('dm_delete', {'domain': domain});

  static Future<void> addRedirect(String domain, String src, String dest, String type, bool wild) async =>
      _call('dm_redirect_add', {'domain': domain, 'src': src, 'dest': dest, 'type': type, 'wild': wild ? '1' : '0'});
  static Future<void> delRedirect(RedirectEntry r) async => _call('dm_redirect_del', {'domain': r.domain, 'src': r.src, 'docroot': r.docroot});

  static Future<DnsResult> dns(String domain) async {
    final d = (await _call('dm_dns', {'domain': domain}))['dns'];
    return DnsResult.fromJson(d is Map ? Map<String, dynamic>.from(d) : <String, dynamic>{});
  }
}
