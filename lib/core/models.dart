class FileEntry {
  final String name;
  final String path;
  final String ext;
  final String kind;
  final String perm;
  final bool isDir;
  final bool link;
  final bool writable;
  final bool hidden;
  final bool extractable;
  final int size;
  final int mtime;
  final String? archive;
  final String? orig;

  const FileEntry({
    required this.name,
    required this.path,
    this.ext = '',
    this.kind = 'file',
    this.perm = '',
    this.isDir = false,
    this.link = false,
    this.writable = true,
    this.hidden = false,
    this.extractable = false,
    this.size = 0,
    this.mtime = 0,
    this.archive,
    this.orig,
  });

  factory FileEntry.fromJson(Map<String, dynamic> j) => FileEntry(
        name: '${j['name'] ?? ''}',
        path: '${j['path'] ?? ''}',
        ext: '${j['ext'] ?? ''}',
        kind: '${j['kind'] ?? 'file'}',
        perm: '${j['perm'] ?? ''}',
        isDir: j['type'] == 'dir',
        link: j['link'] == true,
        writable: j['writable'] != false,
        hidden: j['hidden'] == true,
        extractable: j['extractable'] == true,
        size: _toInt(j['size_raw']),
        mtime: _toInt(j['mtime']),
        archive: j['archive'] is String ? j['archive'] as String : null,
        orig: j['orig'] is String ? j['orig'] as String : null,
      );
}

class ListResult {
  final String cwd;
  final List<FileEntry> entries;
  const ListResult(this.cwd, this.entries);
}

int _toInt(dynamic v) => v is num ? v.toInt() : (int.tryParse('$v') ?? 0);

String fmtBytes(num b) {
  if (b < 1024) return '${b.toInt()} B';
  const units = ['KB', 'MB', 'GB', 'TB'];
  double v = b / 1024;
  int i = 0;
  while (v >= 1024 && i < units.length - 1) {
    v /= 1024;
    i++;
  }
  return '${v.toStringAsFixed(v >= 100 ? 0 : (v >= 10 ? 1 : 2))} ${units[i]}';
}

String fmtDate(int ts) {
  if (ts <= 0) return '';
  const m = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  final d = DateTime.fromMillisecondsSinceEpoch(ts * 1000);
  final hh = d.hour.toString().padLeft(2, '0');
  final mm = d.minute.toString().padLeft(2, '0');
  return '${d.day.toString().padLeft(2, '0')} ${m[d.month - 1]} ${d.year}, $hh:$mm';
}

/// Normalises a server path: no leading or trailing slash, '.' for the home folder.
String normPath(String p) {
  var s = p.replaceAll('\\', '/');
  s = s.replaceAll(RegExp(r'^/+|/+$'), '');
  return (s.isEmpty || s == '.') ? '.' : s;
}

List<String> pathSegments(String p) {
  final n = normPath(p);
  return n == '.' ? <String>[] : n.split('/');
}

String parentOf(String p) {
  final s = pathSegments(p);
  if (s.length <= 1) return '.';
  return s.sublist(0, s.length - 1).join('/');
}

String joinPath(String dir, String name) {
  final d = normPath(dir);
  return d == '.' ? name : '$d/$name';
}

bool isTrashPath(String p) {
  final n = normPath(p);
  return n == '.trash' || n.startsWith('.trash/');
}
