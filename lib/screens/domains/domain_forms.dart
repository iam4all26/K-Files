import 'package:flutter/material.dart';

import '../../core/api.dart';
import '../../core/domains_api.dart';
import '../../ui/dialogs.dart';
import '../../ui/kit.dart';
import '../../ui/theme.dart';
import '../db/structure_editor.dart' show PickField, pickOne;

String domErr(Object e) => e is ApiException ? e.message : '$e';

/// The checklist the website shows for a DNS lookup.
class DnsBody extends StatelessWidget {
  final DnsResult r;
  const DnsBody({super.key, required this.r});

  Widget _line(bool? ok, Widget text) {
    final icon = ok == true ? Icons.check_circle : (ok == false ? Icons.cancel : Icons.help);
    final color = ok == true ? const Color(0xFF17B583) : (ok == false ? const Color(0xFFE5484D) : Colors.grey);
    return Padding(padding: const EdgeInsets.symmetric(vertical: 5), child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [Icon(icon, color: color, size: 19), const SizedBox(width: 8), Expanded(child: text)]));
  }

  @override
  Widget build(BuildContext context) {
    if (!r.available) return Text('DNS lookup is disabled on this server.', style: TextStyle(color: context.muted));
    const mono = TextStyle(fontFamily: 'JetBrainsMono', fontSize: 12.5);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      _line(
        r.a.isEmpty ? false : r.pointsHere,
        r.a.isEmpty
            ? const Text('No A record found yet (DNS may still be propagating).')
            : Text.rich(TextSpan(children: [
                const TextSpan(text: 'A record: '),
                TextSpan(text: r.a.join(', '), style: mono),
                TextSpan(
                  text: r.pointsHere == true
                      ? ' - points to this server.'
                      : (r.pointsHere == false ? ' - the server IP is ${r.serverIp}, so it points elsewhere (or sits behind a proxy such as Cloudflare).' : ''),
                ),
              ])),
      ),
      _line(
        r.wildcardDns,
        r.wildcardDns == true
            ? Text('Wildcard DNS works: random names under ${r.domain} resolve.')
            : Text.rich(TextSpan(children: [
                const TextSpan(text: 'No wildcard DNS. Add an A record '),
                const TextSpan(text: '*', style: mono),
                const TextSpan(text: ' pointing to '),
                TextSpan(text: r.serverIp.isEmpty ? 'the server IP' : r.serverIp, style: mono),
                const TextSpan(text: ' if you use a wildcard subdomain.'),
              ])),
      ),
      if (r.ns.isNotEmpty)
        Container(
          width: double.infinity,
          margin: const EdgeInsets.only(top: 10),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(color: context.soft2, borderRadius: BorderRadius.circular(14), border: Border.all(color: context.line)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('Nameservers:', style: TextStyle(fontWeight: FontWeight.w800)),
            const SizedBox(height: 4),
            for (final n in r.ns) Text(n, style: const TextStyle(fontFamily: 'JetBrainsMono', fontSize: 12)),
          ]),
        ),
    ]);
  }
}

/// Looks a domain up and shows the answer. [onResult] lets the list update its DNS badge.
Future<void> showDnsDialog(BuildContext context, String domain, {void Function(DnsResult r)? onResult}) {
  return showDialog<void>(
    context: context,
    builder: (ctx) => _DnsDialog(domain: domain, onResult: onResult),
  );
}

class _DnsDialog extends StatefulWidget {
  final String domain;
  final void Function(DnsResult r)? onResult;
  const _DnsDialog({required this.domain, this.onResult});

  @override
  State<_DnsDialog> createState() => _DnsDialogState();
}

class _DnsDialogState extends State<_DnsDialog> {
  DnsResult? _r;
  String? _error;

  @override
  void initState() {
    super.initState();
    _go();
  }

  Future<void> _go() async {
    try {
      final r = await DomainsApi.dns(widget.domain);
      widget.onResult?.call(r);
      if (mounted) setState(() => _r = r);
    } catch (e) {
      if (mounted) setState(() => _error = domErr(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Column(children: [
        Container(
          width: 64,
          height: 64,
          decoration: const BoxDecoration(gradient: kBrandGradient, shape: BoxShape.circle),
          child: Icon(_r == null ? Icons.travel_explore : Icons.verified_user, color: Colors.white, size: 32),
        ),
        const SizedBox(height: 12),
        Text('DNS check: ${widget.domain}', textAlign: TextAlign.center, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
      ]),
      content: SingleChildScrollView(
        child: _error != null
            ? SelectableText(_error!, style: TextStyle(color: Colors.red.shade400))
            : (_r == null ? const Row(children: [SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)), SizedBox(width: 12), Text('Checking DNS...')]) : DnsBody(r: _r!)),
      ),
      actionsPadding: const EdgeInsets.fromLTRB(20, 0, 20, 18),
      actions: [SizedBox(width: double.infinity, child: GradientButton(label: 'Close', onPressed: () => Navigator.pop(context)))],
    );
  }
}

/// Add a subdomain, wildcard, addon domain or alias. Pops {kind, domain} when created.
class DomainAddScreen extends StatefulWidget {
  final DomainsData data;
  final String kind; // sub, wild, addon, alias
  const DomainAddScreen({super.key, required this.data, this.kind = 'sub'});

  @override
  State<DomainAddScreen> createState() => _DomainAddScreenState();
}

class _DomainAddScreenState extends State<DomainAddScreen> {
  late String _kind = widget.kind;
  late String _root = widget.data.roots.containsKey(widget.data.main) ? widget.data.main : (widget.data.roots.isEmpty ? '' : widget.data.roots.keys.first);
  final TextEditingController _n = TextEditingController();
  final TextEditingController _d = TextEditingController();
  bool _dirTouched = false;
  bool _busy = false;

  @override
  void dispose() {
    _n.dispose();
    _d.dispose();
    super.dispose();
  }

  String _clean(String s) => s.trim().toLowerCase().replaceAll(RegExp(r'[^a-z0-9-]'), '');

  void _autoDir() {
    if (_dirTouched || (_kind != 'sub' && _kind != 'wild')) return;
    final c = _clean(_n.text);
    _d.text = _kind == 'wild' ? 'wildcard.$_root' : (c.isEmpty ? '' : '$c.$_root');
  }

  String get _preview {
    final n = _n.text.trim();
    switch (_kind) {
      case 'wild':
        return '*.$_root';
      case 'sub':
        return '${n.isEmpty ? 'name' : n}.$_root';
      case 'addon':
        return n.isEmpty ? 'newdomain.com' : n;
      default:
        return '${n.isEmpty ? 'alias.com' : n}  ->  $_root';
    }
  }

  Future<void> _create() async {
    setState(() => _busy = true);
    try {
      String name;
      if (_kind == 'sub') {
        name = await DomainsApi.addSub(_n.text, _root, _d.text.trim());
      } else if (_kind == 'wild') {
        name = await DomainsApi.addSub('*', _root, _d.text.trim());
      } else if (_kind == 'addon') {
        name = await DomainsApi.addAddon(_n.text, _d.text.trim());
      } else {
        name = await DomainsApi.addAlias(_n.text, _root);
      }
      if (!mounted) return;
      toast(context, 'Created $name');
      Navigator.pop(context, <String, String>{'kind': _kind, 'domain': name});
    } catch (e) {
      if (mounted) {
        setState(() => _busy = false);
        await showError(context, e);
      }
    }
  }

  Widget _rootPick() => PickField(
        label: _kind == 'alias' ? 'Shows the website of' : 'Under which domain?',
        value: _root,
        onTap: () async {
          final r = await pickOne(context, 'Domain', [for (final k in widget.data.roots.keys) MapEntry(k, k)], _root);
          if (r != null) {
            setState(() {
              _root = r;
              _autoDir();
            });
          }
        },
      );

  static const Map<String, (String, String, IconData)> _info = {
    'sub': ('Add Subdomain', 'Create a subdomain under an existing domain in your account.', Icons.language),
    'wild': ('Add Wildcard', 'Catch every subdomain that does not exist yet and send it to one folder.', Icons.star_outline),
    'addon': ('Add Addon Domain', 'Point another domain to a separate folder on your hosting.', Icons.dns_outlined),
    'alias': ('Add Alias', 'Create another name for the same website.', Icons.link),
  };

  @override
  Widget build(BuildContext context) {
    final hintStyle = TextStyle(color: context.muted, fontSize: 12);
    final info = _info[_kind]!;
    return Scaffold(
      backgroundColor: context.bg,
      appBar: AppBar(
        title: const Text('Add domain'),
        actions: [TextButton(onPressed: _busy ? null : _create, child: const Text('Create', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700)))],
      ),
      body: Column(children: [
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
            children: [
              LayoutBuilder(builder: (context, c) {
                final w = (c.maxWidth - 10) / 2;
                return Wrap(spacing: 10, runSpacing: 10, children: [
                  for (final e in const {'sub': 'Subdomain', 'wild': 'Wildcard *', 'addon': 'Addon domain', 'alias': 'Alias'}.entries)
                    SizedBox(
                      width: w,
                      child: ChoiceChip(
                        showCheckmark: true,
                        label: SizedBox(width: double.infinity, child: Text(e.value, textAlign: TextAlign.center)),
                        selected: _kind == e.key,
                        onSelected: (_) => setState(() {
                          _kind = e.key;
                          _dirTouched = false;
                          _d.clear();
                          _autoDir();
                        }),
                      ),
                    ),
                ]);
              }),
              const SizedBox(height: 18),
              Center(
                child: Stack(clipBehavior: Clip.none, children: [
                  Container(
                    width: 96,
                    height: 76,
                    decoration: BoxDecoration(color: context.soft, borderRadius: BorderRadius.circular(22)),
                    child: Icon(Icons.dns_rounded, size: 54, color: context.accent),
                  ),
                  Positioned(right: -10, bottom: -8, child: Container(padding: const EdgeInsets.all(9), decoration: const BoxDecoration(gradient: kBrandGradient, shape: BoxShape.circle), child: Icon(info.$3, color: Colors.white, size: 22))),
                ]),
              ),
              const SizedBox(height: 16),
              Text(info.$1, textAlign: TextAlign.center, style: const TextStyle(fontSize: 21, fontWeight: FontWeight.w800)),
              const SizedBox(height: 6),
              Padding(padding: const EdgeInsets.symmetric(horizontal: 12), child: Text(info.$2, textAlign: TextAlign.center, style: TextStyle(color: context.muted, height: 1.35))),
              if (_kind == 'wild')
                Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: Text('You also need a wildcard DNS record (* pointing to the server IP). Use the DNS check afterwards.', textAlign: TextAlign.center, style: hintStyle),
                ),
              const SizedBox(height: 18),
              if (_kind != 'wild')
                TextField(
                  controller: _n,
                  autocorrect: false,
                  enableSuggestions: false,
                  textCapitalization: TextCapitalization.none,
                  onChanged: (_) => setState(_autoDir),
                  decoration: InputDecoration(
                    labelText: _kind == 'sub' ? 'Subdomain name' : (_kind == 'addon' ? 'New domain' : 'Alias domain'),
                    hintText: _kind == 'sub' ? 'blog' : (_kind == 'addon' ? 'mynewsite.com' : 'mysite.net'),
                    helperText: _kind == 'sub' ? 'Letters, numbers, hyphens.' : (_kind == 'addon' ? 'Its nameservers must already point to this hosting.' : 'Shows the same website as the domain below.'),
                  ),
                ),
              if (_kind != 'addon') ...[const SizedBox(height: 14), _rootPick()],
              if (_kind != 'alias') ...[
                const SizedBox(height: 14),
                TextField(
                  controller: _d,
                  autocorrect: false,
                  enableSuggestions: false,
                  onChanged: (_) => setState(() => _dirTouched = true),
                  decoration: InputDecoration(
                    labelText: _kind == 'addon' ? 'Folder (optional)' : 'Folder',
                    helperMaxLines: 3,
                    helperText: _kind == 'addon'
                        ? 'Empty = public_html/<domain>'
                        : (_kind == 'sub'
                            ? 'Its own folder in your account (not inside public_html). Clear it to use ${widget.data.mainRoot}/name.'
                            : 'Its own folder (not inside public_html). Clear it to use the main folder of that domain.'),
                  ),
                ),
              ],
              const SizedBox(height: 18),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
                decoration: BoxDecoration(color: context.panel, borderRadius: BorderRadius.circular(16), border: Border.all(color: context.line)),
                child: Row(children: [
                  Icon(Icons.link, color: context.accent, size: 20),
                  const SizedBox(width: 10),
                  Expanded(child: Text(_preview.replaceAll('  ->  ', '   →   '), style: const TextStyle(fontFamily: 'JetBrainsMono', fontSize: 13, fontWeight: FontWeight.w600))),
                ]),
              ),
            ],
          ),
        ),
        Container(
          padding: EdgeInsets.fromLTRB(16, 10, 16, MediaQuery.of(context).padding.bottom + 10),
          decoration: BoxDecoration(color: context.bg, border: Border(top: BorderSide(color: context.line))),
          child: GradientButton(label: 'Create Domain', icon: Icons.check, busy: _busy, onPressed: _create),
        ),
      ]),
    );
  }
}

/// All redirects of the account, with a form to add one.
class RedirectsScreen extends StatefulWidget {
  final DomainsData data;
  final String initialDomain;
  const RedirectsScreen({super.key, required this.data, this.initialDomain = ''});

  @override
  State<RedirectsScreen> createState() => _RedirectsScreenState();
}

class _RedirectsScreenState extends State<RedirectsScreen> {
  List<RedirectEntry>? _list;
  String? _error;
  late String _domain;
  final TextEditingController _src = TextEditingController();
  final TextEditingController _dest = TextEditingController();
  String _type = 'permanent';
  bool _wild = false;
  bool _busy = false;

  List<String> get _domains => [for (final e in widget.data.domains) if (!e.wildcard) e.domain];

  @override
  void initState() {
    super.initState();
    _domain = _domains.contains(widget.initialDomain) ? widget.initialDomain : (_domains.isEmpty ? '' : _domains.first);
    _load();
  }

  @override
  void dispose() {
    _src.dispose();
    _dest.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final l = await DomainsApi.redirects();
      if (mounted) setState(() => _list = l);
    } catch (e) {
      if (mounted) setState(() => _error = domErr(e));
    }
  }

  Future<void> _add() async {
    setState(() => _busy = true);
    try {
      await DomainsApi.addRedirect(_domain, _src.text, _dest.text.trim(), _type, _wild);
      if (!mounted) return;
      toast(context, 'Redirect added');
      _src.clear();
      _dest.clear();
      await _load();
    } catch (e) {
      if (mounted) await showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _del(RedirectEntry r) async {
    final ok = await confirmDialog(context, 'Delete this redirect?', '${r.domain}${r.src}  ->  ${r.dest}', action: 'Delete', danger: true);
    if (!ok || !mounted) return;
    try {
      await DomainsApi.delRedirect(r);
      if (mounted) toast(context, 'Deleted');
      await _load();
    } catch (e) {
      if (mounted) await showError(context, e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = _list;
    return Scaffold(
      backgroundColor: context.bg,
      appBar: AppBar(title: const Row(children: [Icon(Icons.shuffle, size: 22), SizedBox(width: 10), Text('Redirects')])),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (_error != null) SelectableText(_error!, style: TextStyle(color: Colors.red.shade400)),
          if (l == null && _error == null) const Center(child: Padding(padding: EdgeInsets.all(20), child: CircularProgressIndicator())),
          if (l != null && l.isEmpty) Padding(padding: const EdgeInsets.only(bottom: 8), child: Text('No redirects yet.', style: TextStyle(color: context.muted))),
          if (l != null)
            for (final r in l)
              Container(
                margin: const EdgeInsets.only(bottom: 8),
                decoration: BoxDecoration(color: context.panel, borderRadius: BorderRadius.circular(18), border: Border.all(color: context.line)),
                child: ListTile(
                  leading: Container(width: 44, height: 44, decoration: BoxDecoration(color: const Color(0x26EC4899), borderRadius: BorderRadius.circular(13)), child: const Icon(Icons.shuffle, color: Color(0xFFEC4899))),
                  title: Text('${r.domain}${r.src}', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
                  subtitle: Text('-> ${r.dest}\n${r.type}${r.wildcard ? '  -  wildcard' : ''}'),
                  isThreeLine: true,
                  trailing: IconButton(icon: Icon(Icons.delete_outline, color: Colors.red.shade400), onPressed: () => _del(r)),
                ),
              ),
          const SizedBox(height: 14),
          const Text('New redirect', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
          const SizedBox(height: 10),
          PickField(
            label: 'From domain',
            value: _domain,
            onTap: () async {
              final r = await pickOne(context, 'Domain', [for (final d in _domains) MapEntry(d, d)], _domain);
              if (r != null) setState(() => _domain = r);
            },
          ),
          const SizedBox(height: 12),
          TextField(controller: _src, autocorrect: false, decoration: const InputDecoration(labelText: 'From path (empty = whole site)', hintText: '/old-page')),
          const SizedBox(height: 12),
          TextField(controller: _dest, autocorrect: false, keyboardType: TextInputType.url, decoration: const InputDecoration(labelText: 'Send visitors to', hintText: 'https://example.com/new')),
          const SizedBox(height: 10),
          Wrap(spacing: 8, children: [
            ChoiceChip(label: const Text('Permanent (301)'), selected: _type == 'permanent', onSelected: (_) => setState(() => _type = 'permanent')),
            ChoiceChip(label: const Text('Temporary (302)'), selected: _type == 'temp', onSelected: (_) => setState(() => _type = 'temp')),
          ]),
          RowGroup(children: [SwitchRow(icon: Icons.subdirectory_arrow_right, title: 'Also redirect everything under that path', value: _wild, onChanged: (v) => setState(() => _wild = v))]),
          const SizedBox(height: 14),
          GradientButton(label: 'Add Redirect', icon: Icons.add, busy: _busy, onPressed: _busy || _domain.isEmpty ? null : _add),
        ],
      ),
    );
  }
}

/// The DNS records to add at the registrar, plus a check for any domain.
class DnsToolsScreen extends StatefulWidget {
  final DomainsData data;
  final String initial;
  const DnsToolsScreen({super.key, required this.data, this.initial = ''});

  @override
  State<DnsToolsScreen> createState() => _DnsToolsScreenState();
}

class _DnsToolsScreenState extends State<DnsToolsScreen> {
  late final TextEditingController _c = TextEditingController(text: widget.initial);
  DnsResult? _r;
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  Future<void> _check() async {
    final d = _c.text.trim();
    if (d.isEmpty) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = null;
      _r = null;
    });
    try {
      final r = await DomainsApi.dns(d);
      if (mounted) setState(() => _r = r);
    } catch (e) {
      if (mounted) setState(() => _error = domErr(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ip = widget.data.ip.isEmpty ? 'your server IP' : widget.data.ip;
    Widget row(String t, String n, String v) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 7),
          child: Row(children: [
            SizedBox(width: 62, child: Text(t, style: const TextStyle(fontWeight: FontWeight.w700))),
            SizedBox(width: 96, child: Text(n)),
            Expanded(child: SelectableText(v, style: const TextStyle(fontFamily: 'JetBrainsMono', fontSize: 12.5))),
          ]),
        );
    return Scaffold(
      appBar: AppBar(title: const Text('DNS tools')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text('Add these records at the company that manages your domain\'s DNS (your registrar or Cloudflare). Nameserver changes can take up to 24 hours.', style: TextStyle(color: context.muted)),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.fromLTRB(14, 8, 14, 8),
            decoration: BoxDecoration(color: context.cardBg, borderRadius: BorderRadius.circular(12)),
            child: Column(children: [
              row('Type', 'Name', 'Value'),
              const Divider(height: 1),
              row('A', '@', ip),
              row('A', '* (wildcard)', ip),
              row('CNAME', 'www', widget.data.main),
            ]),
          ),
          const SizedBox(height: 22),
          const Text('Check any domain', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
          const SizedBox(height: 8),
          TextField(
            controller: _c,
            autocorrect: false,
            keyboardType: TextInputType.url,
            textInputAction: TextInputAction.search,
            onSubmitted: (_) => _check(),
            decoration: InputDecoration(hintText: 'example.com', suffixIcon: IconButton(icon: const Icon(Icons.search), onPressed: _check)),
          ),
          const SizedBox(height: 14),
          if (_busy) const Center(child: CircularProgressIndicator()),
          if (_error != null) SelectableText(_error!, style: TextStyle(color: Colors.red.shade400)),
          if (_r != null) DnsBody(r: _r!),
        ],
      ),
    );
  }
}

void showDomainsHelp(BuildContext context) {
  Widget row(String a, String b) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(a, style: const TextStyle(fontWeight: FontWeight.w700)), Text(b)]),
      );
  showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Help'),
      content: SingleChildScrollView(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          row('Subdomain', 'blog.yoursite.com with its own folder.'),
          row('Wildcard *', 'Catches every subdomain that does not exist yet and sends it to one folder.'),
          row('Addon domain', 'A different domain name hosted on this account, with its own website.'),
          row('Alias', 'Another name that shows exactly the same website.'),
          row('Redirect', 'Sends visitors from one address to another (301 permanent or 302 temporary).'),
          Text(
            'DNS status is checked from the server. OK means the A record points here. "Points elsewhere" means it points to another IP (or a proxy such as Cloudflare). "Not found" means there is no A record yet.',
            style: TextStyle(color: Theme.of(ctx).hintColor, fontSize: 13),
          ),
        ]),
      ),
      actions: [FilledButton(onPressed: () => Navigator.pop(ctx), child: const Text('Close'))],
    ),
  );
}

/// Change the folder of a subdomain. Returns the new folder, or null.
Future<String?> changeFolderDialog(BuildContext context, DomainEntry e) async {
  final c = TextEditingController(text: e.root);
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Column(children: [
        Container(width: 62, height: 62, decoration: const BoxDecoration(color: Color(0x33F6C101), shape: BoxShape.circle), child: const Icon(Icons.folder, color: Color(0xFFF6B100), size: 34)),
        const SizedBox(height: 10),
        const Text('Change folder', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
        const SizedBox(height: 2),
        Text(e.domain, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
      ]),
      content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Current: ~/${e.root}', style: const TextStyle(fontFamily: 'JetBrainsMono', fontSize: 12)),
        const SizedBox(height: 12),
        TextField(controller: c, autofocus: true, autocorrect: false, decoration: const InputDecoration(labelText: 'New folder', helperText: 'Relative to your home folder. It is created if missing.', helperMaxLines: 2)),
      ]),
      actionsPadding: const EdgeInsets.fromLTRB(20, 0, 20, 18),
      actions: [
        Row(children: [
          Expanded(child: OutlinedButton(style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(50)), onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel'))),
          const SizedBox(width: 12),
          Expanded(child: GradientButton(label: 'Save', icon: Icons.check, onPressed: () => Navigator.pop(ctx, true))),
        ]),
      ],
    ),
  );
  final v = c.text.trim();
  c.dispose();
  return ok == true && v.isNotEmpty ? v : null;
}

/// Asks the person to type the domain before it is removed. Returns true when confirmed.
Future<bool> removeDomainDialog(BuildContext context, String domain) async {
  final c = TextEditingController();
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Remove domain'),
      content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('This removes $domain from cPanel. Your files in its folder are not deleted.'),
        const SizedBox(height: 12),
        TextField(controller: c, autocorrect: false, decoration: InputDecoration(labelText: 'Type the domain to confirm', hintText: domain)),
      ]),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
        FilledButton(style: FilledButton.styleFrom(backgroundColor: Colors.red.shade600), onPressed: () => Navigator.pop(ctx, true), child: const Text('Remove')),
      ],
    ),
  );
  final typed = c.text.trim();
  c.dispose();
  if (ok != true) return false;
  if (typed != domain) {
    if (context.mounted) toast(context, 'Name did not match. Nothing removed.');
    return false;
  }
  return true;
}


/// "Add a New Domain": the list of what can be added. Pops the chosen key (sub, wild, addon, alias, redirect).
class AddDomainChooserScreen extends StatelessWidget {
  const AddDomainChooserScreen({super.key});

  @override
  Widget build(BuildContext context) {
    const items = [
      ('sub', Icons.account_tree_outlined, 'Add Subdomain', 'blog.yourdomain.com'),
      ('wild', Icons.star_outline, 'Add Wildcard', 'Catch all subdomains (*)'),
      ('addon', Icons.dns_outlined, 'Add Addon Domain', 'Another domain with its own website'),
      ('alias', Icons.link, 'Add Alias', 'Another name for the same website'),
      ('redirect', Icons.shuffle, 'Add Redirect', 'Send visitors to another address'),
    ];
    return Scaffold(
      backgroundColor: context.bg,
      appBar: AppBar(title: const Text('Add Domain')),
      body: ListView(
        padding: EdgeInsets.zero,
        children: [
          Container(
            padding: const EdgeInsets.fromLTRB(24, 24, 24, 22),
            decoration: BoxDecoration(gradient: LinearGradient(colors: [context.soft, context.bg], begin: Alignment.topCenter, end: Alignment.bottomCenter)),
            child: Column(children: [
              Stack(clipBehavior: Clip.none, children: [
                Icon(Icons.public, size: 104, color: context.accent),
                Positioned(right: -8, bottom: -2, child: Container(padding: const EdgeInsets.all(9), decoration: const BoxDecoration(gradient: kBrandGradient, shape: BoxShape.circle), child: const Icon(Icons.add, color: Colors.white, size: 26))),
              ]),
              const SizedBox(height: 16),
              const Text('Add a New Domain', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
              const SizedBox(height: 6),
              Text('Choose what you want to add to your hosting.', textAlign: TextAlign.center, style: TextStyle(color: context.muted)),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 4, 14, 24),
            child: Column(children: [
              for (final it in items)
                Container(
                  margin: const EdgeInsets.only(bottom: 10),
                  decoration: BoxDecoration(color: context.panel, borderRadius: BorderRadius.circular(18), border: Border.all(color: context.line)),
                  child: ListTile(
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
                    contentPadding: const EdgeInsets.fromLTRB(12, 6, 12, 6),
                    leading: Container(width: 46, height: 46, decoration: BoxDecoration(color: context.soft, borderRadius: BorderRadius.circular(14)), child: Icon(it.$2, color: context.accent, size: 24)),
                    title: Text(it.$3, style: const TextStyle(fontWeight: FontWeight.w800)),
                    subtitle: Text(it.$4),
                    trailing: Icon(Icons.chevron_right, color: context.muted),
                    onTap: () => Navigator.pop(context, it.$1),
                  ),
                ),
            ]),
          ),
        ],
      ),
    );
  }
}
