import 'dart:convert';

import 'api.dart';

class GhRepo {
  final String full, name, branch, desc, updated, lang;
  final bool private, fork, archived, push;
  const GhRepo(this.full, this.name, this.branch, this.desc, this.updated, this.lang, this.private, this.fork, this.archived, this.push);
  factory GhRepo.fromJson(Map<String, dynamic> j) => GhRepo('${j['full']}', '${j['name']}', '${j['branch'] ?? 'main'}', '${j['desc'] ?? ''}', '${j['updated'] ?? ''}', '${j['lang'] ?? ''}',
      j['private'] == true, j['fork'] == true, j['archived'] == true, j['push'] != false);
}

class GhItem {
  final String name, path, type, sha;
  final int size;
  const GhItem(this.name, this.path, this.type, this.sha, this.size);
  bool get isDir => type == 'dir';
}

class GhCommit {
  final String sha, s7, msg, who, date;
  const GhCommit(this.sha, this.s7, this.msg, this.who, this.date);
}

class GhFileChange {
  final String name, status, patch;
  final int add, del;
  const GhFileChange(this.name, this.status, this.add, this.del, this.patch);
}

class GhPr {
  final int n;
  final String title, state, head, base, who, date, url;
  final bool merged, draft;
  const GhPr(this.n, this.title, this.state, this.merged, this.draft, this.head, this.base, this.who, this.date, this.url);
}

class GhRun {
  final int id;
  final String title, wf, status, result, branch, event, date;
  const GhRun(this.id, this.title, this.wf, this.status, this.result, this.branch, this.event, this.date);
}

/// Talks to git_actions.php (the GitHub integration of the control panel).
class GitApi {
  static Future<Map<String, dynamic>> _call(String action, [Map<String, dynamic> f = const {}]) async =>
      ApiClient.I.ok(await ApiClient.I.post(action, f, 0, 'git_actions.php'));

  static List<Map<String, dynamic>> _l(dynamic v) => [for (final e in (v as List? ?? const [])) Map<String, dynamic>.from(e as Map)];
  static int _i(dynamic v) => v is num ? v.toInt() : (int.tryParse('$v') ?? 0);

  // ----- account -----
  static Future<Map<String, dynamic>> status() => _call('gh_status');
  static Future<Map<String, dynamic>> connect(String token) => _call('gh_connect', {'token': token});
  static Future<void> disconnect() async => _call('gh_disconnect');

  // ----- repositories -----
  static Future<List<GhRepo>> repos() async => [for (final r in _l((await _call('gh_repos'))['repos'])) GhRepo.fromJson(r)];
  static Future<Map<String, dynamic>> createRepo(String name, String desc, bool private, bool readme, String gitignore, String license) =>
      _call('gh_repo_new', {'name': name, 'desc': desc, 'private': private ? '1' : '0', 'readme': readme ? '1' : '0', 'gitignore': gitignore, 'license': license});
  static Future<void> deleteRepo(String repo, String confirm) async => _call('gh_repo_del', {'repo': repo, 'confirm': confirm});
  static Future<Map<String, dynamic>> updateRepo(String repo, {String name = '', String? private, String? desc}) =>
      _call('gh_repo_update', {'repo': repo, 'name': name, 'private': private ?? '', 'desc': desc ?? '__keep__'});
  static Future<void> archive(String repo, bool on) async => _call('gh_repo_archive', {'repo': repo, 'on': on ? '1' : '0'});
  static Future<Map<String, dynamic>> info(String repo) async {
    final j = await _call('gh_info', {'repo': repo});
    return j['repo'] is Map ? Map<String, dynamic>.from(j['repo'] as Map) : <String, dynamic>{};
  }

  // ----- branches -----
  static Future<List<Map<String, dynamic>>> branches(String repo) async => _l((await _call('gh_branches', {'repo': repo}))['branches']);
  static Future<void> createBranch(String repo, String name, String from) async => _call('gh_branch_new', {'repo': repo, 'name': name, 'from': from});
  static Future<void> deleteBranch(String repo, String name) async => _call('gh_branch_del', {'repo': repo, 'name': name});
  static Future<void> renameBranch(String repo, String name, String to) async => _call('gh_branch_rename', {'repo': repo, 'name': name, 'to': to});

  // ----- files -----
  static Future<({bool empty, List<GhItem> items})> files(String repo, String branch, String path) async {
    final j = await _call('gh_files', {'repo': repo, 'branch': branch, 'path': path});
    return (
      empty: j['empty'] == true,
      items: [for (final x in _l(j['items'])) GhItem('${x['name']}', '${x['path']}', '${x['type']}', '${x['sha'] ?? ''}', _i(x['size']))]
    );
  }

  static Future<Map<String, dynamic>> read(String repo, String branch, String path) => _call('gh_read', {'repo': repo, 'branch': branch, 'path': path});
  static Future<Map<String, dynamic>> put(String repo, String branch, String path, String content, String message, String sha) =>
      _call('gh_put', {'repo': repo, 'branch': branch, 'path': path, 'content': content, 'message': message, 'sha': sha});
  static Future<void> initEmpty(String repo, String branch) async => _call('gh_init', {'repo': repo, 'branch': branch});
  static Future<void> delFile(String repo, String branch, String path, String sha, String message) async =>
      _call('gh_del_file', {'repo': repo, 'branch': branch, 'path': path, 'sha': sha, 'message': message});
  static Future<Map<String, dynamic>> delTree(String repo, String branch, String path, String message) =>
      _call('gh_del_tree', {'repo': repo, 'branch': branch, 'path': path, 'message': message});
  static Future<Map<String, dynamic>> move(String repo, String branch, String from, String to, String message) =>
      _call('gh_move', {'repo': repo, 'branch': branch, 'from': from, 'to': to, 'message': message});

  /// entries: [{p: path, sha: blob sha}]. A null sha deletes the file.
  static Future<Map<String, dynamic>> commit(String repo, String branch, String message, List<Map<String, dynamic>> entries) =>
      _call('gh_commit', {'repo': repo, 'branch': branch, 'message': message, 'entries': jsonEncode(entries)});

  // ----- history -----
  static Future<({List<GhCommit> commits, bool more})> commits(String repo, String branch, String path, int page) async {
    final j = await _call('gh_commits', {'repo': repo, 'branch': branch, 'path': path, 'page': '$page'});
    return (commits: [for (final c in _l(j['commits'])) GhCommit('${c['sha']}', '${c['s7']}', '${c['msg']}', '${c['who']}', '${c['date']}')], more: j['more'] == true);
  }

  static Future<({String msg, String who, String date, String url, List<GhFileChange> files})> commitDetail(String repo, String sha) async {
    final j = await _call('gh_commit_get', {'repo': repo, 'sha': sha});
    return (
      msg: '${j['msg']}',
      who: '${j['who']}',
      date: '${j['date']}',
      url: '${j['url']}',
      files: [for (final f in _l(j['files'])) GhFileChange('${f['name']}', '${f['st']}', _i(f['add']), _i(f['del']), '${f['patch']}')]
    );
  }

  static Future<Map<String, dynamic>> revert(String repo, String branch, String sha, String message) => _call('gh_revert', {'repo': repo, 'branch': branch, 'sha': sha, 'message': message});

  // ----- pull requests -----
  static Future<List<GhPr>> prs(String repo, String state) async => [
        for (final p in _l((await _call('gh_prs', {'repo': repo, 'state': state}))['prs']))
          GhPr(_i(p['n']), '${p['title']}', '${p['state']}', p['merged'] == true, p['draft'] == true, '${p['head']}', '${p['base']}', '${p['who']}', '${p['date']}', '${p['url']}')
      ];
  static Future<Map<String, dynamic>> prNew(String repo, String title, String body, String head, String base, bool draft) =>
      _call('gh_pr_new', {'repo': repo, 'title': title, 'body': body, 'head': head, 'base': base, 'draft': draft ? '1' : '0'});
  static Future<Map<String, dynamic>> pr(String repo, int n) => _call('gh_pr_get', {'repo': repo, 'n': '$n'});
  static Future<void> prMerge(String repo, int n, String method, String message) async => _call('gh_pr_merge', {'repo': repo, 'n': '$n', 'method': method, 'message': message});
  static Future<void> prState(String repo, int n, String state) async => _call('gh_pr_state', {'repo': repo, 'n': '$n', 'state': state});

  // ----- GitHub Actions -----
  static Future<List<Map<String, dynamic>>> workflows(String repo) async => _l((await _call('gh_workflows', {'repo': repo}))['workflows']);
  static Future<Map<String, dynamic>> wfInputs(String repo, int wid, String branch) => _call('gh_wf_inputs', {'repo': repo, 'wid': '$wid', 'branch': branch});
  static Future<void> dispatch(String repo, int wid, String branch, Map<String, String> inputs) async =>
      _call('gh_dispatch', {'repo': repo, 'wid': '$wid', 'branch': branch, 'inputs': jsonEncode(inputs)});
  static Future<List<GhRun>> runs(String repo, String branch) async => [
        for (final r in _l((await _call('gh_runs', {'repo': repo, 'branch': branch}))['runs']))
          GhRun(_i(r['id']), '${r['title']}', '${r['wf']}', '${r['status']}', '${r['result']}', '${r['branch']}', '${r['event']}', '${r['date']}')
      ];
  static Future<Map<String, dynamic>> run(String repo, int id) => _call('gh_run', {'repo': repo, 'id': '$id'});
  static Future<Map<String, dynamic>> jobLog(String repo, int id) => _call('gh_joblog', {'repo': repo, 'id': '$id'});
  static Future<void> runAct(String repo, int id, String what) async => _call('gh_run_act', {'repo': repo, 'id': '$id', 'what': what});
  static Future<Map<String, dynamic>> artifactSave(String repo, int id, String name, String dest) => _call('gh_artifact', {'repo': repo, 'id': '$id', 'name': name, 'dest': dest});
  static Future<String> artifactLink(String repo, int id, String name) async => '${(await _call('gh_dl_link', {'repo': repo, 'id': '$id', 'name': name}))['url']}';
  static Future<String> zipLink(String repo, String branch) async => '${(await _call('gh_zip_link', {'repo': repo, 'branch': branch}))['url']}';

  // ----- deploy to this server -----
  static Future<Map<String, dynamic>> pull(String repo, String branch, String dest, bool clean) => _call('gh_pull', {'repo': repo, 'branch': branch, 'dest': dest, 'clean': clean ? '1' : '0'});
  static Future<Map<String, dynamic>> depGet(String repo, String branch) => _call('gh_dep_get', {'repo': repo, 'branch': branch});
  static Future<Map<String, dynamic>> depSet(String repo, String branch, String dest, bool clean, bool on) =>
      _call('gh_dep_set', {'repo': repo, 'branch': branch, 'dest': dest, 'clean': clean ? '1' : '0', 'on': on ? '1' : '0'});
}
