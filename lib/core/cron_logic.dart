// Cron maths and command parsing, a port of the M-Cron web page so both show the same thing.

const List<String> kDayNames = ['Sunday', 'Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday'];

String pad2(int n) => n < 10 ? '0$n' : '$n';

class CronSchedule {
  final String minute;
  final String hour;
  final String day;
  final String month;
  final String weekday;
  const CronSchedule(this.minute, this.hour, this.day, this.month, this.weekday);

  String get text => '$minute $hour $day $month $weekday';
}

Set<int> _field(String str, int min, int max) {
  final out = <int>{};
  for (final part in str.split(',')) {
    final m = RegExp(r'^(\*|\d+(?:-\d+)?)(?:/(\d+))?$').firstMatch(part.trim());
    if (m == null) continue;
    var lo = min;
    var hi = max;
    final step = m.group(2) != null ? int.parse(m.group(2)!) : 1;
    if (m.group(1) != '*') {
      final r = m.group(1)!.split('-');
      lo = int.parse(r[0]);
      hi = r.length > 1 ? int.parse(r[1]) : (m.group(2) != null ? max : lo);
    }
    if (step < 1) continue;
    for (var i = lo; i <= hi; i += step) {
      out.add(i);
    }
  }
  return out;
}

/// The next [count] run times (real instants, UTC). [offsetSeconds] is the server's offset from UTC.
List<DateTime> nextRuns(CronSchedule s, int count, int offsetSeconds, {DateTime? now}) {
  final mi = _field(s.minute, 0, 59);
  final ho = _field(s.hour, 0, 23);
  final dm = _field(s.day, 1, 31);
  final mo = _field(s.month, 1, 12);
  final dw = _field(s.weekday.replaceAll('7', '0'), 0, 6);
  final domAny = s.day.startsWith('*');
  final dowAny = s.weekday.startsWith('*');
  final off = Duration(seconds: offsetSeconds);
  final nowUtc = (now ?? DateTime.now()).toUtc();
  var start = nowUtc.add(off).add(const Duration(minutes: 1));
  start = DateTime.utc(start.year, start.month, start.day, start.hour, start.minute);
  var day = DateTime.utc(start.year, start.month, start.day);
  final out = <DateTime>[];
  for (var n = 0; n < 800 && out.length < count; n++, day = day.add(const Duration(days: 1))) {
    final dow = day.weekday % 7; // Sunday = 0
    final okDay = mo.contains(day.month) &&
        (domAny && dowAny ? true : (domAny ? dw.contains(dow) : (dowAny ? dm.contains(day.day) : (dm.contains(day.day) || dw.contains(dow)))));
    if (!okDay) continue;
    for (var h = 0; h < 24 && out.length < count; h++) {
      if (!ho.contains(h)) continue;
      for (var m = 0; m < 60 && out.length < count; m++) {
        if (!mi.contains(m)) continue;
        final t = day.add(Duration(hours: h, minutes: m));
        if (!t.isBefore(start)) out.add(t.subtract(off));
      }
    }
  }
  return out;
}

/// "Mon 15/12 02:00  (in 5h 10m)" in the server's own time.
String whenText(DateTime ts, int offsetSeconds, {DateTime? now}) {
  final w = ts.add(Duration(seconds: offsetSeconds));
  final nowMs = (now ?? DateTime.now()).millisecondsSinceEpoch;
  final diff = ((ts.millisecondsSinceEpoch - nowMs) / 60000).round();
  final rel = diff < 60
      ? 'in ${diff < 1 ? 1 : diff} min'
      : (diff < 1440 ? 'in ${diff ~/ 60}h ${diff % 60}m' : 'in ${diff ~/ 1440} day(s)');
  return '${kDayNames[w.weekday % 7].substring(0, 3)} ${w.day}/${w.month} ${pad2(w.hour)}:${pad2(w.minute)}  ($rel)';
}

String? _hhmm(String h, String m) => RegExp(r'^\d+$').hasMatch(h) && RegExp(r'^\d+$').hasMatch(m) ? '${pad2(int.parse(h))}:${pad2(int.parse(m))}' : null;

String describeSchedule(CronSchedule s) {
  final m = s.minute, h = s.hour, d = s.day, mo = s.month, w = s.weekday;
  bool any(String x) => x == '*';
  final t = _hhmm(h, m);
  if (any(m) && any(h) && any(d) && any(mo) && any(w)) return 'Every minute';
  final mm = RegExp(r'^\*/(\d+)$').firstMatch(m);
  if (mm != null && any(h) && any(d) && any(mo) && any(w)) return 'Every ${mm.group(1)} minutes';
  final isNum = RegExp(r'^\d+$');
  if (isNum.hasMatch(m) && any(h) && any(d) && any(mo) && any(w)) return 'Every hour at :${pad2(int.parse(m))}';
  final hh = RegExp(r'^\*/(\d+)$').firstMatch(h);
  if (hh != null && isNum.hasMatch(m) && any(d) && any(mo) && any(w)) return 'Every ${hh.group(1)} hours at :${pad2(int.parse(m))}';
  if (t != null && any(d) && any(mo) && any(w)) return 'Every day at $t';
  if (t != null && any(d) && any(mo) && w == '1-5') return 'Weekdays (Mon-Fri) at $t';
  if (t != null && any(d) && any(mo) && RegExp(r'^[0-7]$').hasMatch(w)) return 'Every ${kDayNames[int.parse(w) % 7]} at $t';
  if (t != null && isNum.hasMatch(d) && any(mo) && any(w)) return 'Monthly on day $d at $t';
  return 'Custom schedule';
}

/// How a saved command line breaks down into the pieces the editor shows.
class CronCmd {
  String type; // php, url or custom
  String custom;
  String output; // email, discard or log
  bool cd;
  String args;
  String tool;
  String logfile;
  String phpbin;
  String file;
  String url;
  CronCmd({
    this.type = 'custom',
    this.custom = '',
    this.output = 'email',
    this.cd = true,
    this.args = '',
    this.tool = 'curl',
    this.logfile = '',
    this.phpbin = '',
    this.file = '',
    this.url = '',
  });
}

String _unq(String x) {
  x = x.trim();
  if (x.length >= 2 && x.startsWith("'") && x.endsWith("'")) return x.substring(1, x.length - 1).replaceAll(r"'\''", "'");
  if (x.length >= 2 && x.startsWith('"') && x.endsWith('"')) return x.substring(1, x.length - 1);
  return x;
}

String shellQuote(String x) => RegExp(r'^[\w.\/@:+=,-]+$').hasMatch(x) ? x : "'${x.replaceAll("'", r"'\''")}'";

String dirOf(String p) {
  final i = p.lastIndexOf('/');
  return i > 0 ? p.substring(0, i) : '/';
}

CronCmd parseCommand(String cmd) {
  final o = CronCmd(custom: cmd);
  var c = cmd.trim();
  RegExpMatch? m = RegExp(r'\s*>\s*/dev/null\s+2>&1\s*$').firstMatch(c) ?? RegExp(r'\s*>/dev/null\s*2>&1\s*$').firstMatch(c);
  if (m != null) {
    o.output = 'discard';
    c = c.substring(0, m.start);
  } else {
    m = RegExp(r'\s*>>\s*(\S+)\s+2>&1\s*$').firstMatch(c);
    if (m != null) {
      o.output = 'log';
      o.logfile = _unq(m.group(1)!);
      c = c.substring(0, m.start);
    }
  }
  final re1 = RegExp(r'''^cd\s+('[^']*'|\S+)\s*&&\s*(\S*php\S*)\s+('[^']*'|\S+)(?:\s+(.*))?$''');
  final re2 = RegExp(r'''^(\S*php\S*)\s+('[^']*'|\S+)(?:\s+(.*))?$''');
  final reUrl = RegExp(r'''^(curl|wget)\b.*?(https?://[^\s'"]+)''');
  final isPhp = RegExp(r'\.(php|phtml)$', caseSensitive: false);
  final m1 = re1.firstMatch(c);
  final m2 = re2.firstMatch(c);
  final m3 = reUrl.firstMatch(c);
  if (m1 != null) {
    o.type = 'php';
    o.cd = true;
    o.phpbin = m1.group(2)!;
    o.file = _unq(m1.group(3)!);
    o.args = m1.group(4) ?? '';
  } else if (m2 != null && isPhp.hasMatch(_unq(m2.group(2)!))) {
    o.type = 'php';
    o.cd = false;
    o.phpbin = m2.group(1)!;
    o.file = _unq(m2.group(2)!);
    o.args = m2.group(3) ?? '';
  } else if (m3 != null) {
    o.type = 'url';
    o.tool = m3.group(1)!;
    o.url = m3.group(2)!;
  }
  if (o.type == 'custom') o.custom = c;
  return o;
}

String buildCommand(CronCmd o, String home) {
  var base = '';
  if (o.type == 'php') {
    if (o.file.isEmpty) return '';
    base = '${o.cd ? 'cd ${shellQuote(dirOf(o.file))} && ' : ''}${o.phpbin} ${shellQuote(o.file)}${o.args.trim().isNotEmpty ? ' ${o.args.trim()}' : ''}';
  } else if (o.type == 'url') {
    if (o.url.isEmpty) return '';
    base = o.tool == 'wget' ? 'wget -q -O - ${shellQuote(o.url)}' : 'curl -fsSL --max-time 300 ${shellQuote(o.url)}';
  } else {
    base = o.custom.trim();
  }
  if (base.isEmpty) return '';
  if (o.output == 'discard') return '$base >/dev/null 2>&1';
  if (o.output == 'log') return '$base >> ${shellQuote(o.logfile.isEmpty ? '$home/logs/cron.log' : o.logfile)} 2>&1';
  return base;
}

String relPath(String abs, String home) => abs.startsWith('$home/') ? abs.substring(home.length + 1) : abs;

/// Short text for the list: what kind of job it is and what it runs.
({String label, String main, String note}) prettyCommand(String command, String home) {
  final o = parseCommand(command);
  if (o.type == 'php') {
    final v = RegExp(r'ea-php(\d)(\d+)').firstMatch(o.phpbin);
    return (label: 'PHP script', main: relPath(o.file, home), note: v != null ? 'PHP ${v.group(1)}.${v.group(2)}' : '');
  }
  if (o.type == 'url') return (label: 'Open URL', main: o.url.replaceFirst(RegExp(r'^https?://'), ''), note: o.tool);
  return (label: 'Command', main: o.custom.length > 90 ? '${o.custom.substring(0, 90)}...' : o.custom, note: '');
}

/// The deepest website whose folder holds [abs] (or sits next to it), as the web page decides it.
int siteIndexOfFile(String abs, List<({String root})> roots, String home) {
  var best = -1;
  var len = -1;
  for (var i = 0; i < roots.length; i++) {
    final r = roots[i].root;
    if (abs.startsWith('$r/') && r.length > len) {
      best = i;
      len = r.length;
    }
  }
  if (best >= 0) return best;
  for (var i = 0; i < roots.length; i++) {
    final d = dirOf(roots[i].root);
    if (d != home && d != '/' && abs.startsWith('$d/') && d.length > len) {
      best = i;
      len = d.length;
    }
  }
  return best;
}
