import 'package:flutter/material.dart';

import '../../core/api.dart';
import '../../core/cron_api.dart';
import '../../core/cron_logic.dart';
import '../../ui/dialogs.dart';
import '../../ui/theme.dart';
import '../db/structure_editor.dart' show PickField, pickOne;
import 'cron_pickers.dart';

/// Add, change or duplicate one cron job. Pops true when it was saved.
class CronEditorScreen extends StatefulWidget {
  final CronData data;
  final CronJob? job;
  final bool duplicate;
  final String? initialFile; // absolute path, from the script finder
  const CronEditorScreen({super.key, required this.data, this.job, this.duplicate = false, this.initialFile});

  @override
  State<CronEditorScreen> createState() => _CronEditorScreenState();
}

class _CronEditorScreenState extends State<CronEditorScreen> {
  static const List<MapEntry<String, String>> _presets = [
    MapEntry('every_minute', 'Every minute'),
    MapEntry('every_5', 'Every 5 minutes'),
    MapEntry('every_10', 'Every 10 minutes'),
    MapEntry('every_15', 'Every 15 minutes'),
    MapEntry('every_30', 'Every 30 minutes'),
    MapEntry('hourly', 'Every hour'),
    MapEntry('every_n_hours', 'Every few hours'),
    MapEntry('daily', 'Every day'),
    MapEntry('weekdays', 'Weekdays (Mon-Fri)'),
    MapEntry('weekly', 'Every week'),
    MapEntry('monthly', 'Every month'),
    MapEntry('custom', 'Custom (advanced)'),
  ];

  late CronCmd _o;
  late String _preset;
  int _hour = 3;
  int _minute = 0;
  int _every = 6;
  int _dow = 1;
  int _dom = 1;
  late CronSchedule _cur;
  String _siteDomain = '';
  String _note = '';
  bool _manual = false;
  bool _saving = false;

  final TextEditingController _file = TextEditingController();
  final TextEditingController _args = TextEditingController();
  final TextEditingController _url = TextEditingController();
  final TextEditingController _custom = TextEditingController();
  final TextEditingController _log = TextEditingController();
  final TextEditingController _hand = TextEditingController();
  final TextEditingController _cm = TextEditingController();
  final TextEditingController _ch = TextEditingController();
  final TextEditingController _cd = TextEditingController();
  final TextEditingController _cmo = TextEditingController();
  final TextEditingController _cw = TextEditingController();

  CronData get d => widget.data;

  @override
  void initState() {
    super.initState();
    final j = widget.job;
    _o = j != null ? parseCommand(j.command) : CronCmd(type: 'php', output: 'discard');
    if (j == null) _o.cd = true;
    final def = d.php.isEmpty ? '/usr/local/bin/php' : (d.php.firstWhere((p) => p.isDefault, orElse: () => d.php.first)).path;
    if (_o.phpbin.isEmpty) _o.phpbin = def;
    if (widget.initialFile != null) {
      _o.type = 'php';
      _o.file = widget.initialFile!;
    }
    _file.text = _o.file.isEmpty ? '' : relPath(_o.file, d.home);
    _args.text = _o.args;
    _url.text = _o.url;
    _custom.text = _o.custom;
    _log.text = _o.logfile.isEmpty ? '${d.home}/logs/cron.log' : _o.logfile;
    final s = j != null ? CronSchedule(j.minute, j.hour, j.day, j.month, j.weekday) : const CronSchedule('0', '3', '*', '*', '*');
    _cur = s;
    _preset = j != null ? _detectPreset(s) : 'daily';
    _loadPresetFields(s);
    _fillCustom(s);
    if (widget.initialFile != null) WidgetsBinding.instance.addPostFrameCallback((_) => _checkFile());
  }

  @override
  void dispose() {
    for (final c in [_file, _args, _url, _custom, _log, _hand, _cm, _ch, _cd, _cmo, _cw]) {
      c.dispose();
    }
    super.dispose();
  }

  // ---------- schedule ----------
  String _detectPreset(CronSchedule s) {
    final ds = describeSchedule(s);
    if (ds == 'Every minute') return 'every_minute';
    final m = RegExp(r'^\*/(\d+)$').firstMatch(s.minute);
    if (m != null && s.hour == '*' && s.day == '*' && s.month == '*' && s.weekday == '*') {
      return const {'5': 'every_5', '10': 'every_10', '15': 'every_15', '30': 'every_30'}[m.group(1)] ?? 'custom';
    }
    if (ds.startsWith('Every hour at')) return 'hourly';
    if (RegExp(r'^Every \d+ hours').hasMatch(ds)) return 'every_n_hours';
    if (ds.startsWith('Every day at')) return 'daily';
    if (ds.startsWith('Weekdays')) return 'weekdays';
    if (RegExp(r'^Every (Sun|Mon|Tue|Wed|Thu|Fri|Sat)').hasMatch(ds)) return 'weekly';
    if (ds.startsWith('Monthly')) return 'monthly';
    return 'custom';
  }

  void _loadPresetFields(CronSchedule s) {
    final isNum = RegExp(r'^\d+$');
    if (isNum.hasMatch(s.hour)) _hour = int.parse(s.hour);
    if (isNum.hasMatch(s.minute)) _minute = int.parse(s.minute);
    final hh = RegExp(r'^\*/(\d+)$').firstMatch(s.hour);
    if (hh != null) _every = int.parse(hh.group(1)!);
    if (RegExp(r'^[0-7]$').hasMatch(s.weekday)) _dow = int.parse(s.weekday) % 7;
    if (isNum.hasMatch(s.day)) _dom = int.parse(s.day);
  }

  void _fillCustom(CronSchedule s) {
    _cm.text = s.minute;
    _ch.text = s.hour;
    _cd.text = s.day;
    _cmo.text = s.month;
    _cw.text = s.weekday;
  }

  CronSchedule _schedule() {
    final mm = '$_minute';
    final hh = '$_hour';
    switch (_preset) {
      case 'every_minute':
        return const CronSchedule('*', '*', '*', '*', '*');
      case 'every_5':
      case 'every_10':
      case 'every_15':
      case 'every_30':
        return CronSchedule('*/${_preset.split('_')[1]}', '*', '*', '*', '*');
      case 'hourly':
        return CronSchedule(mm, '*', '*', '*', '*');
      case 'every_n_hours':
        return CronSchedule(mm, '*/${_every < 1 ? 1 : _every}', '*', '*', '*');
      case 'daily':
        return CronSchedule(mm, hh, '*', '*', '*');
      case 'weekdays':
        return CronSchedule(mm, hh, '*', '*', '1-5');
      case 'weekly':
        return CronSchedule(mm, hh, '*', '*', '$_dow');
      case 'monthly':
        return CronSchedule(mm, hh, '$_dom', '*', '*');
      default:
        String f(TextEditingController c) => c.text.trim().isEmpty ? '*' : c.text.trim();
        return CronSchedule(f(_cm), f(_ch), f(_cd), f(_cmo), f(_cw));
    }
  }

  // ---------- command ----------
  String _normFile(String raw) {
    var f = raw.trim();
    if (f.length >= 2 && ((f.startsWith("'") && f.endsWith("'")) || (f.startsWith('"') && f.endsWith('"')))) f = f.substring(1, f.length - 1);
    if (f.isEmpty) return '';
    if (f.startsWith('/')) return f;
    return '${d.home}/${f.replaceFirst(RegExp(r'^\./'), '')}';
  }

  String _command() {
    if (_manual) return _hand.text.trim();
    _o.file = _normFile(_file.text);
    _o.args = _args.text;
    _o.url = _url.text.trim();
    _o.custom = _custom.text;
    _o.logfile = _log.text.trim();
    return buildCommand(_o, d.home);
  }

  CronSite? _siteByDomain(String domain) {
    for (final s in d.sites) {
      if (s.domain == domain) return s;
    }
    return null;
  }

  Future<void> _browse() async {
    final site = _siteByDomain(_siteDomain);
    final r = await Navigator.push<String>(context, MaterialPageRoute<String>(builder: (_) => ServerFilePickerScreen(sites: d.sites, start: site?.rel ?? '.')));
    if (r == null || !mounted) return;
    setState(() => _file.text = r);
    _checkFile();
  }

  Future<void> _detect() async {
    final r = await Navigator.push<String>(context, MaterialPageRoute<String>(builder: (_) => const CronDetectScreen()));
    if (r == null || !mounted) return;
    setState(() => _file.text = relPath(r, d.home));
    _checkFile();
  }

  Future<void> _checkFile() async {
    final abs = _normFile(_file.text);
    if (abs.isEmpty) return;
    final rel = relPath(abs, d.home);
    final lines = <String>[];
    try {
      final r = await CronApi.check(rel);
      if (r['exists'] != true) {
        lines.add('File not found on the server.');
      } else {
        if (r['lint_ok'] == true) lines.add('PHP syntax is fine.');
        if (r['lint_ok'] == false) lines.add('PHP syntax problem: ${r['lint'] ?? ''}');
      }
      final site = r['site'];
      if (site is Map) {
        final label = '${site['label'] ?? ''}';
        final bin = '${site['bin'] ?? ''}';
        final dom = '${site['domain'] ?? ''}';
        if (dom.isNotEmpty || label.isNotEmpty) lines.add('Belongs to ${dom.isEmpty ? 'a site' : dom}${label.isNotEmpty ? ', which uses $label' : ''}.');
        if (bin.isNotEmpty && d.php.any((p) => p.path == bin) && mounted) setState(() => _o.phpbin = bin);
      }
    } catch (_) {}
    var dupes = 0;
    for (final j in d.jobs) {
      if (widget.job != null && !widget.duplicate && j.key == widget.job!.key) continue;
      final o = parseCommand(j.command);
      if (o.type == 'php' && o.file == abs) dupes++;
    }
    if (dupes > 0) lines.add('Already scheduled $dupes time(s).');
    if (mounted) setState(() => _note = lines.join('\n'));
  }

  Future<void> _save() async {
    final cmd = _command();
    if (cmd.isEmpty) {
      toast(context, _o.type == 'php' ? 'Choose the PHP file to run.' : (_o.type == 'url' ? 'Enter the web address.' : 'Enter the command.'));
      return;
    }
    final s = _schedule();
    if ([s.minute, s.hour, s.day, s.month, s.weekday].any((x) => x.isEmpty)) {
      toast(context, 'Fill in all five schedule parts.');
      return;
    }
    setState(() => _saving = true);
    try {
      final isEdit = widget.job != null && !widget.duplicate;
      await CronApi.save(CronJob(key: isEdit ? widget.job!.key : '', minute: s.minute, hour: s.hour, day: s.day, month: s.month, weekday: s.weekday, command: cmd));
      if (!mounted) return;
      toast(context, isEdit ? 'Cron job saved' : 'Cron job created');
      Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        setState(() => _saving = false);
        await showError(context, e);
      }
    }
  }

  // ---------- UI ----------
  Widget _h(String t) => Padding(padding: const EdgeInsets.fromLTRB(0, 18, 0, 8), child: Text(t, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: context.muted, letterSpacing: 0.4)));

  Future<void> _pickTime() async {
    final t = await showTimePicker(context: context, initialTime: TimeOfDay(hour: _hour, minute: _minute));
    if (t != null) setState(() {
          _hour = t.hour;
          _minute = t.minute;
        });
  }

  Widget _numField(String label, int value, ValueChanged<int> on, {int min = 0, int max = 59}) {
    return SizedBox(
      width: 130,
      child: TextFormField(
        key: ValueKey('$label-$_preset'),
        initialValue: '$value',
        keyboardType: TextInputType.number,
        decoration: InputDecoration(labelText: label),
        onChanged: (v) {
          final n = int.tryParse(v);
          if (n != null && n >= min && n <= max) setState(() => on(n));
        },
      ),
    );
  }

  Widget _scheduleExtras() {
    final timeText = '${pad2(_hour)}:${pad2(_minute)}';
    switch (_preset) {
      case 'hourly':
        return _numField('At minute', _minute, (n) => _minute = n);
      case 'every_n_hours':
        return Wrap(spacing: 12, children: [_numField('Every N hours', _every, (n) => _every = n, min: 1, max: 23), _numField('At minute', _minute, (n) => _minute = n)]);
      case 'daily':
      case 'weekdays':
      case 'weekly':
      case 'monthly':
        return Wrap(
          spacing: 12,
          runSpacing: 10,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            OutlinedButton.icon(onPressed: _pickTime, icon: const Icon(Icons.schedule), label: Text('At $timeText')),
            if (_preset == 'weekly')
              OutlinedButton(
                onPressed: () async {
                  final r = await pickOne(context, 'Day of the week', [for (var i = 0; i < 7; i++) MapEntry('$i', kDayNames[i])], '$_dow');
                  if (r != null) setState(() => _dow = int.parse(r));
                },
                child: Text('On ${kDayNames[_dow]}'),
              ),
            if (_preset == 'monthly') _numField('Day of month', _dom, (n) => _dom = n, min: 1, max: 31),
          ],
        );
      case 'custom':
        Widget f(String l, TextEditingController c) => SizedBox(width: 96, child: TextField(controller: c, onChanged: (_) => setState(() {}), style: const TextStyle(fontFamily: 'JetBrainsMono'), decoration: InputDecoration(labelText: l)));
        return Wrap(spacing: 8, runSpacing: 10, children: [f('Minute', _cm), f('Hour', _ch), f('Day', _cd), f('Month', _cmo), f('Weekday', _cw)]);
      default:
        return const SizedBox.shrink();
    }
  }

  @override
  Widget build(BuildContext context) {
    final sched = _schedule();
    final runs = nextRuns(sched, 5, d.offset);
    final cmd = _command();
    final phpList = [...d.php];
    if (_o.phpbin.isNotEmpty && !phpList.any((p) => p.path == _o.phpbin)) phpList.add(PhpBin(_o.phpbin, _o.phpbin, false));
    String phpLabel(String path) {
      for (final p in phpList) {
        if (p.path == path) return p.label;
      }
      return path;
    }

    final title = widget.job == null ? 'New cron job' : (widget.duplicate ? 'Duplicate cron job' : 'Edit cron job');
    return Scaffold(
      appBar: AppBar(
        title: Text(title),
        actions: [
          TextButton(
            onPressed: _saving ? null : _save,
            child: _saving
                ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                : const Text('Save', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
        children: [
          _h('1  WHAT SHOULD RUN?'),
          Wrap(
            spacing: 8,
            children: [
              for (final e in const {'php': 'PHP file', 'url': 'Web address', 'custom': 'Command'}.entries)
                ChoiceChip(label: Text(e.value), selected: _o.type == e.key, onSelected: (_) => setState(() => _o.type = e.key)),
            ],
          ),
          const SizedBox(height: 12),
          if (_o.type == 'php') ...[
            if (d.sites.isNotEmpty) ...[
              PickField(
                label: 'Which site is it for?',
                value: _siteDomain.isEmpty ? 'All my sites' : _siteDomain,
                onTap: () async {
                  final r = await pickOne(context, 'Site', [const MapEntry('', 'All my sites'), for (final s in d.sites) MapEntry(s.domain, '${s.domain}${s.label.isNotEmpty ? '  -  ${s.label}' : ''}')], _siteDomain);
                  if (r == null) return;
                  setState(() {
                    _siteDomain = r;
                    final s = _siteByDomain(r);
                    if (s != null && s.bin.isNotEmpty && d.php.any((p) => p.path == s.bin)) _o.phpbin = s.bin;
                  });
                },
              ),
              const SizedBox(height: 12),
            ],
            TextField(
              controller: _file,
              autocorrect: false,
              enableSuggestions: false,
              onChanged: (_) => setState(() {}),
              onEditingComplete: () {
                FocusScope.of(context).unfocus();
                _checkFile();
              },
              decoration: InputDecoration(
                labelText: 'PHP file',
                hintText: 'public_html/cron/send.php',
                suffixIcon: IconButton(tooltip: 'Browse', icon: const Icon(Icons.folder_open), onPressed: _browse),
              ),
            ),
            Align(alignment: Alignment.centerLeft, child: TextButton.icon(onPressed: _detect, icon: const Icon(Icons.search, size: 18), label: const Text('Scripts found on my account'))),
            PickField(
              label: 'PHP version',
              value: phpLabel(_o.phpbin),
              onTap: () async {
                final r = await pickOne(context, 'PHP version', [for (final p in phpList) MapEntry(p.path, '${p.label}${p.isDefault ? ' (recommended)' : ''}')], _o.phpbin);
                if (r != null) setState(() => _o.phpbin = r);
              },
            ),
            if (_note.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 8), child: Text(_note, style: TextStyle(color: context.muted, fontSize: 12.5))),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Run from the file\'s own folder'),
              subtitle: const Text('Keeps relative include paths working'),
              value: _o.cd,
              onChanged: (v) => setState(() => _o.cd = v),
            ),
            TextField(controller: _args, onChanged: (_) => setState(() {}), decoration: const InputDecoration(labelText: 'Arguments (optional)')),
          ],
          if (_o.type == 'url') ...[
            TextField(
              controller: _url,
              keyboardType: TextInputType.url,
              autocorrect: false,
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(labelText: 'Web address', hintText: 'https://yoursite.com/cron/send-emails.php?key=...'),
            ),
            const SizedBox(height: 10),
            Wrap(spacing: 8, children: [
              for (final t in const ['curl', 'wget']) ChoiceChip(label: Text(t), selected: _o.tool == t, onSelected: (_) => setState(() => _o.tool = t)),
            ]),
          ],
          if (_o.type == 'custom')
            TextField(
              controller: _custom,
              minLines: 3,
              maxLines: 6,
              autocorrect: false,
              enableSuggestions: false,
              onChanged: (_) => setState(() {}),
              style: const TextStyle(fontFamily: 'JetBrainsMono', fontSize: 13),
              decoration: InputDecoration(labelText: 'Command (one line)', hintText: '/usr/local/bin/php /home/${d.user}/...'),
            ),
          _h('2  HOW OFTEN?'),
          PickField(
            label: 'Schedule',
            value: _presets.firstWhere((p) => p.key == _preset).value,
            onTap: () async {
              final r = await pickOne(context, 'How often', _presets, _preset);
              if (r == null) return;
              setState(() {
                if (r == 'custom') _fillCustom(_schedule());
                _preset = r;
              });
            },
          ),
          const SizedBox(height: 12),
          _scheduleExtras(),
          const SizedBox(height: 12),
          Text('${describeSchedule(sched)}   (${sched.text})', style: const TextStyle(fontWeight: FontWeight.w700)),
          const SizedBox(height: 6),
          if (runs.isEmpty) Text('This schedule never runs.', style: TextStyle(color: Colors.red.shade400)),
          for (final r in runs) Text(whenText(r, d.offset), style: TextStyle(color: context.muted, fontSize: 12.5)),
          Text('Server time zone ${d.tz}', style: TextStyle(color: context.muted, fontSize: 11.5)),
          _h('3  WHAT ABOUT THE OUTPUT?'),
          Wrap(
            spacing: 8,
            children: [
              for (final e in const {'discard': 'Throw it away', 'email': 'E-mail it to me', 'log': 'Save to a file'}.entries)
                ChoiceChip(label: Text(e.value), selected: _o.output == e.key, onSelected: (_) => setState(() => _o.output = e.key)),
            ],
          ),
          if (_o.output == 'log') ...[
            const SizedBox(height: 10),
            TextField(controller: _log, onChanged: (_) => setState(() {}), style: const TextStyle(fontFamily: 'JetBrainsMono', fontSize: 12), decoration: const InputDecoration(labelText: 'Log file')),
          ],
          _h('COMMAND THAT WILL BE SAVED'),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: context.cardBg, borderRadius: BorderRadius.circular(10)),
            child: SelectableText(cmd.isEmpty ? '(fill in the details above)' : '${sched.text}  $cmd', style: const TextStyle(fontFamily: 'JetBrainsMono', fontSize: 12)),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Edit the command by hand'),
            value: _manual,
            onChanged: (v) => setState(() {
              if (v) _hand.text = _command();
              _manual = v;
            }),
          ),
          if (_manual) TextField(controller: _hand, minLines: 2, maxLines: 6, onChanged: (_) => setState(() {}), style: const TextStyle(fontFamily: 'JetBrainsMono', fontSize: 12.5), decoration: const InputDecoration(labelText: 'Command')),
        ],
      ),
    );
  }
}

String cronErr(Object e) => e is ApiException ? e.message : '$e';
