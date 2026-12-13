import 'dart:convert';
import '../core/workspace.dart';
import '../ui/kit.dart';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:open_filex/open_filex.dart';
import 'package:share_plus/share_plus.dart';

import '../core/api.dart';
import '../core/app_lock.dart';
import '../core/filetypes.dart';
import '../core/locks.dart';
import '../core/models.dart';
import '../core/public_save.dart';
import '../core/storage.dart';
import '../core/upload_manager.dart';
import '../ui/dialogs.dart';
import '../ui/folder_picker.dart';
import '../ui/theme.dart';
import '../ui/upload_panel.dart';
import '../ui/widgets.dart';
import 'archive_preview_screen.dart';
import 'csv_preview_screen.dart';
import 'doc_preview_screen.dart';
import 'html_preview_screen.dart';
import 'markdown_preview_screen.dart';
import 'editor_screen.dart';
import 'extract_summary_screen.dart';
import 'file_tree_drawer.dart';
import 'font_preview_screen.dart';
import 'media_player_screen.dart';
import 'pdf_viewer_screen.dart';
import 'pin_flow_screen.dart';
import 'search_screen.dart';
import 'viewer_screen.dart';

class FilesScreen extends StatefulWidget {
  const FilesScreen({super.key});
  @override
  State<FilesScreen> createState() => FilesScreenState();
}

class _Clip {
  final String op;
  final List<String> items;
  const _Clip(this.op, this.items);
}

class _Act {
  final IconData icon;
  final String label;
  final VoidCallback fn;
  const _Act(this.icon, this.label, this.fn);
}

class FilesScreenState extends State<FilesScreen> with AutomaticKeepAliveClientMixin {
  final ScrollController _crumbSc = ScrollController();
  String? _crumbFor;
  @override
  bool get wantKeepAlive => true;

  String cwd = '.';
  List<FileEntry> _all = [];
  bool _loading = true;
  String? _error;
  final List<String> _back = [];
  final List<String> _fwd = [];
  final Set<String> _sel = {};
  bool _hidden = true;
  bool _grid = false;
  int _density = 1; // 0 compact, 1 normal, 2 large
  String _sortKey = 'name';
  bool _asc = true;
  _Clip? _clip;
  final ScrollController _scroll = ScrollController();
  final Map<String, double> _offsets = {};
  bool _refreshing = false;
  final GlobalKey<ScaffoldState> _sk = GlobalKey<ScaffoldState>();
  Map<String, dynamic> _stats = ApiClient.I.lastStats;
  final TextEditingController _searchCtl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _loadView();
    _restoreFolder();
    _loadStats();
    FolderLocks.I.load().then((_) {
      if (mounted) setState(() {});
    });
    _seenTick = UploadManager.I.doneTick;
    UploadManager.I.addListener(_onUploads);
    AppLock.I.addListener(_onLock);
  }

  /// Leaves the Trash when it was closed (app went to the background or was locked).
  void _onLock() {
    if (!mounted) return;
    final l = AppLock.I;
    if (l.trashGuarded && !l.trashOpen && isTrashPath(cwd) && !_loading) {
      _back.removeWhere(isTrashPath);
      _fwd.removeWhere(isTrashPath);
      _load('.');
      return;
    }
    setState(() {});
  }

  /// True when [target] is not the protected Trash, or the PIN was confirmed.
  /// The Trash then stays open until you leave it.
  Future<bool> _passTrashGate(String target) async {
    final l = AppLock.I;
    if (!l.trashGuarded || !isTrashPath(target) || l.trashOpen) return true;
    final ok = await confirmPin(context, 'Open Trash');
    if (!ok) return false;
    l.setTrashOpen(true);
    return true;
  }

  Future<void> _loadStats() async {
    try {
      final s = await ApiClient.I.loadStats();
      if (mounted) setState(() => _stats = s);
    } catch (_) {}
  }

  int _seenTick = 0;
  bool _refreshQueued = false;

  void _onUploads() {
    final m = UploadManager.I;
    if (m.doneTick == _seenTick) return;
    _seenTick = m.doneTick;
    _loadStats();
    if (normPath(m.lastDoneDir) == normPath(cwd) && !_refreshQueued && mounted) {
      _refreshQueued = true;
      Future<void>.delayed(const Duration(milliseconds: 800), () {
        _refreshQueued = false;
        if (mounted) _refresh();
      });
    }
  }

  @override
  void dispose() {
    UploadManager.I.removeListener(_onUploads);
    AppLock.I.removeListener(_onLock);
    _searchCtl.dispose();
    _scroll.dispose();
    _crumbSc.dispose();
    super.dispose();
  }

  Future<void> _loadView() async {
    try {
      final d = await Prefs.density();
      final g = await Prefs.gridView();
      if (mounted) {
        setState(() {
          _density = d.clamp(0, 2);
          _grid = g;
        });
      }
    } catch (_) {}
  }

  void _sizeSheet() {
    showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const ListTile(title: Text('Item size', style: TextStyle(fontWeight: FontWeight.w600))),
              for (final o in const [[0, 'Compact', 'Small icons, more items on screen'], [1, 'Normal', 'Default size'], [2, 'Large', 'Big icons, easier to tap']])
                ListTile(
                  leading: Icon(_density == o[0] ? Icons.radio_button_checked : Icons.radio_button_off, color: context.accent),
                  title: Text(o[1] as String),
                  subtitle: Text(o[2] as String),
                  onTap: () {
                    setState(() => _density = o[0] as int);
                    Prefs.saveDensity(_density);
                    setS(() {});
                  },
                ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _restoreFolder() async {
    var start = '.';
    try {
      start = await Prefs.lastFolder(ApiClient.I.base);
    } catch (_) {}
    if (isTrashPath(start)) start = '.';
    final ok = await _load(start);
    if (!ok && start != '.' && mounted) await _load('.');
  }

  // ------------------------------------------------------------ navigation

  /// [silent] reloads the same folder without replacing the list with a spinner, so the scroll position stays.
  Future<bool> _load(String path, {bool silent = false}) async {
    if (silent) {
      setState(() => _refreshing = true);
    } else {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final r = await ApiClient.I.list(path, hidden: _hidden);
      if (!mounted) return false;
      setState(() {
        cwd = normPath(r.cwd.isEmpty ? path : r.cwd);
        _all = r.entries;
        _sel.clear();
        _loading = false;
        _refreshing = false;
        _error = null;
      });
      if (!isTrashPath(cwd)) {
        Prefs.saveLastFolder(ApiClient.I.base, cwd);
        AppLock.I.setTrashOpen(false);
      }
      if (!silent) {
        final target = _offsets[cwd] ?? 0.0;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!_scroll.hasClients) return;
          final max = _scroll.position.maxScrollExtent;
          _scroll.jumpTo(target > max ? max : target);
        });
      }
      return true;
    } catch (e) {
      if (!mounted) return false;
      final msg = e is ApiException ? e.message : 'Could not load this folder.';
      setState(() {
        _loading = false;
        _refreshing = false;
        if (!silent) _error = msg;
      });
      if (silent) toast(context, msg);
      return false;
    }
  }

  void _rememberOffset() {
    if (_scroll.hasClients) _offsets[cwd] = _scroll.offset;
  }

  /// Used by the dashboard: show a folder, open a file, or download a file.
  void goTo(String dir) => _open(dir);
  Future<void> openEntry(FileEntry e) => _openEntry(e);
  Future<void> downloadEntry(FileEntry e) => _download([e]);

  Future<void> _open(String path) async {
    if (!await _passTrashGate(path)) return;
    _rememberOffset();
    final prev = cwd;
    final ok = await _load(path);
    if (!ok && isTrashPath(path)) AppLock.I.setTrashOpen(false);
    if (ok && prev != cwd) {
      _back.add(prev);
      _fwd.clear();
    }
  }

  Future<void> _refresh() => _load(cwd, silent: true);

  Future<void> _goBack() async {
    if (_back.isEmpty) return;
    if (!await _passTrashGate(_back.last)) return;
    _rememberOffset();
    final p = _back.removeLast();
    _fwd.add(cwd);
    await _load(p);
  }

  Future<void> _goFwd() async {
    if (_fwd.isEmpty) return;
    if (!await _passTrashGate(_fwd.last)) return;
    _rememberOffset();
    final p = _fwd.removeLast();
    _back.add(cwd);
    await _load(p);
  }

  bool handleBack() {
    if (_sel.isNotEmpty) {
      setState(() => _sel.clear());
      return true;
    }
    if (cwd != '.') {
      _open(parentOf(cwd));
      return true;
    }
    return false;
  }

  Future<void> _guard(Future<void> Function() f) async {
    try {
      await f();
    } catch (e) {
      if (mounted) await showError(context, e);
    }
  }

  void _report(Map<String, dynamic> r, String ok) {
    final errs = r['errors'];
    if (errs is List && errs.isNotEmpty) {
      showError(context, errs.join('\n'));
    } else {
      toast(context, ok);
    }
  }

  List<FileEntry> get _view {
    final hideTrash = AppLock.I.trashGuarded && !isTrashPath(cwd);
    final l = _all.where((e) => !(hideTrash && normPath(e.path) == '.trash')).toList();
    int cmp(FileEntry a, FileEntry b) {
      if (a.isDir != b.isDir) return a.isDir ? -1 : 1;
      int r;
      switch (_sortKey) {
        case 'size':
          r = a.size.compareTo(b.size);
          break;
        case 'date':
          r = a.mtime.compareTo(b.mtime);
          break;
        case 'type':
          r = a.ext.compareTo(b.ext);
          if (r == 0) r = a.name.toLowerCase().compareTo(b.name.toLowerCase());
          break;
        default:
          r = a.name.toLowerCase().compareTo(b.name.toLowerCase());
      }
      return _asc ? r : -r;
    }

    l.sort(cmp);
    return l;
  }

  List<FileEntry> get _selected => _all.where((e) => _sel.contains(e.path)).toList();
  List<String> _paths(List<FileEntry> l) => l.map((e) => e.path).toList();

  void _toggle(FileEntry e) {
    setState(() {
      if (!_sel.remove(e.path)) _sel.add(e.path);
    });
  }

  // ----------------------------------------------------------- open / edit

  Future<void> _openEntry(FileEntry e) async {
    if (_sel.isNotEmpty) {
      _toggle(e);
      return;
    }
    if (e.isDir) {
      await _open(e.path);
      return;
    }
    if (isTrashPath(cwd)) {
      _showActions(e);
      return;
    }
    if (isImageEntry(e)) {
      final imgs = _view.where(isImageEntry).toList();
      final at = imgs.indexWhere((x) => x.path == e.path);
      Workspace.I.open<void>(context, key: 'img:${e.path}', title: e.name, icon: Icons.image_outlined, builder: (_) => ImageViewerScreen(images: imgs.isEmpty ? [e] : imgs, index: at < 0 ? 0 : at));
      return;
    }
    if (e.ext.toLowerCase() == 'pdf') {
      await _openPdf(e);
      return;
    }
    final x = e.ext.toLowerCase();
    if (x == 'docx' || x == 'xlsx' || x == 'xlsm') {
      Workspace.I.open<String>(context, key: 'doc:${e.path}', title: e.name, icon: Icons.description_outlined, builder: (_) => DocPreviewScreen(entry: e)).then((r) {
        if (r == 'external' && mounted) _download([e], open: true);
      });
      return;
    }
    if (x == 'csv' || x == 'tsv') {
      Workspace.I.open<void>(context, key: 'csv:${e.path}', title: e.name, icon: Icons.table_chart_outlined, builder: (_) => CsvPreviewScreen(entry: e));
      return;
    }
    if (x == 'ttf' || x == 'otf' || x == 'ttc') {
      Workspace.I.open<String>(context, key: 'font:${e.path}', title: e.name, icon: Icons.font_download_outlined, builder: (_) => FontPreviewScreen(entry: e)).then((r) {
        if (r == 'external' && mounted) _download([e], open: true);
      });
      return;
    }
    if (isTextEntry(e)) {
      await _edit(e);
      return;
    }
    if (isVideoEntry(e) || isAudioEntry(e)) {
      await _play(e);
      return;
    }
    if (e.extractable) {
      await _extractFlow(e);
      return;
    }
    await _download([e], open: true);
  }

  /// Shows Markdown or HTML as a formatted page (read from the server).
  Future<void> _previewText(FileEntry e) => _guard(() async {
        if (e.size > 2 * 1024 * 1024) {
          toast(context, 'This file is too large to preview (over 2 MB).');
          return;
        }
        final bytes = await ApiClient.I.fetchBytes(e.path);
        final text = utf8.decode(bytes, allowMalformed: true);
        if (!mounted) return;
        final x = e.ext.toLowerCase();
        if (x == 'md' || x == 'markdown') {
          Workspace.I.open<void>(context, key: 'md:${e.path}', title: e.name, icon: Icons.article_outlined, builder: (_) => MarkdownPreviewScreen(title: e.name, text: text));
        } else {
          Workspace.I.open<void>(context, key: 'html:${e.path}', title: e.name, icon: Icons.code, builder: (_) => HtmlPreviewScreen(title: e.name, html: text));
        }
      });

  Future<void> _openPdf(FileEntry e) async {
    Workspace.I.open<String>(context, key: 'pdf:${e.path}', title: e.name, icon: Icons.picture_as_pdf_outlined, builder: (_) => PdfViewerScreen(entry: e)).then((r) {
      if (r == 'external' && mounted) _download([e], open: true);
    });
  }

  Future<void> _play(FileEntry e) async {
    Workspace.I.open<String>(context, key: 'media:${e.path}', title: e.name, icon: Icons.play_circle_outline, builder: (_) => MediaPlayerScreen(entry: e)).then((r) {
      if (r == 'download' && mounted) _download([e], open: true);
    });
  }

  Future<void> _copyToPublic(String path) async {
    try {
      final r = await PublicSave.save(path, path.split('/').last);
      if (!mounted) return;
      toast(context, r == null ? 'The media save add-on is not part of this build.' : 'Saved a copy in $r');
    } catch (e) {
      if (mounted) await showError(context, e);
    }
  }

  Future<void> _edit(FileEntry e) async {
    final big = e.size > 5242880; // over 5 MB: show the first part only, read-only
    Workspace.I.open<void>(context, key: 'edit:${e.path}', title: e.name, icon: Icons.edit_note_outlined, builder: (_) => EditorScreen(entry: e, partial: big)).then((_) {
      if (mounted) _refresh();
    });
  }

  Future<void> _openSearch(String q) async {
    final r = await Navigator.push<FileEntry>(
      context,
      MaterialPageRoute<FileEntry>(builder: (_) => SearchScreen(path: cwd, initial: q)),
    );
    if (r == null || !mounted) return;
    if (r.isDir) {
      await _open(r.path);
    } else {
      await _open(parentOf(r.path));
      if (mounted) await _openEntry(r);
    }
  }

  // ------------------------------------------------------------- download

  Future<void> _download(List<FileEntry> items, {bool open = false}) => _guard(() async {
        final single = items.length == 1 && !items.first.isDir;
        var skipCats = <String>[];
        var zipMode = 'fast';
        if (!single) {
          // Folders and several items download as one zip. Ask about media types and compression first, like the web panel.
          final scan = await runWithProgress<Map<String, dynamic>>(context, 'Checking files', (c) async {
            c.update(null, 'Counting files...');
            return ApiClient.I.zipScan(_paths(items), cwd, 'download.zip', keep: false);
          });
          if (scan == null || !mounted) return;
          final rawCats = scan['cats'];
          final hasCats = rawCats is Map && rawCats.values.any((v) => v is Map && ((v['files'] as num?) ?? 0) > 0);
          if (hasCats) {
            final opts = await _zipOptions(scan, title: 'Download as zip', action: 'Download');
            if (opts == null) return;
            skipCats = opts.skip;
            zipMode = opts.mode;
          }
        }
        final dir = await downloadDir();
        final stamp = DateTime.now().millisecondsSinceEpoch ~/ 1000;
        final fname = single ? items.first.name : (items.length == 1 ? '${items.first.name}.zip' : 'k-files-$stamp.zip');
        final target = await uniqueLocalPath(dir, fname);
        final ok = await runWithProgress<bool>(context, 'Downloading', (c) async {
          c.update(null, fname);
          await ApiClient.I.downloadTo(
            target,
            file: single ? items.first.path : null,
            items: single ? null : _paths(items),
            skip: skipCats.join(','),
            mode: zipMode,
            onProgress: c.update,
            cancel: c.token,
          );
          return true;
        });
        if (ok != true) {
          try {
            await File(target).delete();
          } catch (_) {}
          return;
        }
        if (!mounted) return;
        if (await Prefs.publicDownload()) await _copyToPublic(target);
        if (!mounted) return;
        if (open) {
          await _openLocal(target);
        } else {
          await _afterDownload(target);
        }
      });

  Future<void> _openLocal(String path) async {
    final r = await OpenFilex.open(path);
    if (r.type != ResultType.done && mounted) {
      toast(context, 'No app found to open this file. Use Share to send it to another app.');
      await _afterDownload(path);
    }
  }

  Future<void> _afterDownload(String path) async {
    final size = await File(path).length();
    final name = path.split('/').last;
    if (!mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              title: const Text('Download complete', style: TextStyle(fontWeight: FontWeight.w600)),
              subtitle: Text('$name (${fmtBytes(size)})\nSaved in the app Downloads folder'),
            ),
            ListTile(
              leading: const Icon(Icons.open_in_new),
              title: const Text('Open'),
              onTap: () {
                Navigator.pop(ctx);
                _openLocal(path);
              },
            ),
            ListTile(
              leading: const Icon(Icons.share),
              title: const Text('Share or send to another app'),
              onTap: () {
                Navigator.pop(ctx);
                Share.shareXFiles([XFile(path)]);
              },
            ),
            ListTile(
              leading: const Icon(Icons.download_for_offline_outlined),
              title: const Text('Save a copy in Downloads'),
              onTap: () {
                Navigator.pop(ctx);
                _copyToPublic(path);
              },
            ),
            if (size <= 50 * 1024 * 1024)
              ListTile(
                leading: const Icon(Icons.save_alt),
                title: const Text('Save to a folder on this phone'),
                onTap: () {
                  Navigator.pop(ctx);
                  _saveToDevice(path, name);
                },
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _saveToDevice(String path, String name) => _guard(() async {
        final bytes = await File(path).readAsBytes();
        final r = await FilePicker.platform.saveFile(dialogTitle: 'Save file', fileName: name, bytes: bytes);
        if (r != null && mounted) toast(context, 'Saved');
      });

  // --------------------------------------------------------------- upload

  Future<void> _upload() => _guard(() async {
        final res = await FilePicker.platform.pickFiles(allowMultiple: true);
        if (res == null) return;
        final files = res.files
            .where((f) => f.path != null)
            .map((f) => (path: f.path!, name: f.name, size: f.size))
            .toList();
        if (files.isEmpty) return;
        // names that already exist in this folder: ask what to do (the web panel keeps both silently)
        final existing = {for (final e in _all) e.name: e.isDir};
        final dup = files.where((x) => existing.containsKey(x.name)).toList();
        var skip = <String>{};
        var replace = <String>{};
        if (dup.isNotEmpty) {
          if (!mounted) return;
          final choice = await showDialog<String>(
            context: context,
            builder: (ctx) => SimpleDialog(
              title: Text('${dup.length} file(s) already exist'),
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
                  child: Text(dup.take(4).map((x) => x.name).join(', ') + (dup.length > 4 ? ' ...' : '')),
                ),
                SimpleDialogOption(onPressed: () => Navigator.pop(ctx, 'overwrite'), child: const Text('Replace')),
                SimpleDialogOption(onPressed: () => Navigator.pop(ctx, 'rename'), child: const Text('Keep both')),
                SimpleDialogOption(onPressed: () => Navigator.pop(ctx, 'skip'), child: const Text('Skip these')),
              ],
            ),
          );
          if (choice == null) return;
          if (choice == 'skip') skip = dup.map((x) => x.name).toSet();
          // a folder with the same name cannot be replaced by a file, so those are kept as copies
          if (choice == 'overwrite') replace = dup.where((x) => existing[x.name] != true).map((x) => x.name).toSet();
        }
        final queue = files.where((x) => !skip.contains(x.name)).toList();
        if (queue.isEmpty) {
          if (mounted) toast(context, 'Nothing to upload');
          return;
        }
        final replacing = queue.where((x) => replace.contains(x.name)).toList();
        final others = queue.where((x) => !replace.contains(x.name)).toList();
        if (others.isNotEmpty) UploadManager.I.enqueue(cwd, others);
        if (replacing.isNotEmpty) UploadManager.I.enqueue(cwd, replacing, overwrite: true);
        if (mounted) toast(context, 'Added ${queue.length} file(s) to the upload queue');
      });

  // ------------------------------------------------------- simple actions

  Future<void> _mkdir() => _guard(() async {
        final n = await promptText(context, 'New folder', label: 'Folder name', action: 'Create');
        if (n == null || n.isEmpty) return;
        await ApiClient.I.mkdir(cwd, n);
        await _refresh();
      });

  Future<void> _mkfile() => _guard(() async {
        final n = await promptText(context, 'New file', label: 'File name', action: 'Create');
        if (n == null || n.isEmpty) return;
        await ApiClient.I.mkfile(cwd, n);
        await _refresh();
      });

  Future<void> _structure() => _guard(() async {
        final t = await promptText(context, 'Create structure',
            label: 'Folder tree', multiline: true, hint: 'site/\n  index.php\n  assets/\n    app.css', action: 'Create');
        if (t == null || t.isEmpty) return;
        final log = await ApiClient.I.createStructure(cwd, t);
        if (mounted) {
          await showDialog<void>(
            context: context,
            builder: (ctx) => AlertDialog(
              title: const Text('Structure created'),
              content: SingleChildScrollView(child: Text(log.isEmpty ? 'Done.' : log.join('\n'))),
              actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('OK'))],
            ),
          );
        }
        await _refresh();
      });

  /// True (after telling the person) when any item is, or contains, a locked folder.
  Future<bool> _blockedByLock(List<FileEntry> items, String what) async {
    for (final it in items) {
      final l = FolderLocks.I.blockedBy(it.path);
      if (l == null) continue;
      final direct = normPath(l) == normPath(it.path);
      final label = l.split('/').last;
      if (!mounted) return true;
      final unlock = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Row(children: [Icon(Icons.lock, color: ctx.accent), const SizedBox(width: 8), const Text('Folder is locked')]),
          content: Text(direct
              ? '"${it.name}" is locked, so it cannot be $what. Unlock it first.'
              : '"${it.name}" contains the locked folder "$label", so it cannot be $what. Unlock "$label" first.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('OK')),
            if (direct) FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Unlock')),
          ],
        ),
      );
      if (unlock == true) {
        if (AppLock.I.unlockGuarded && mounted && !await confirmPin(context, 'Unlock folder')) return true;
        await FolderLocks.I.unlock(l);
        if (mounted) {
          setState(() {});
          toast(context, '"${it.name}" is unlocked. You can try again.');
        }
      }
      return true;
    }
    return false;
  }

  Future<void> _toggleLock(FileEntry e) async {
    if (FolderLocks.I.isLocked(e.path)) {
      if (AppLock.I.unlockGuarded && !await confirmPin(context, 'Unlock folder')) return;
      await FolderLocks.I.unlock(e.path);
      if (mounted) toast(context, '"${e.name}" is unlocked');
    } else {
      await FolderLocks.I.lock(e.path);
      if (mounted) toast(context, '"${e.name}" is locked');
    }
    if (mounted) setState(() {});
  }

  Future<void> _rename(FileEntry e) => _guard(() async {
        if (await _blockedByLock([e], 'renamed')) return;
        final n = await promptText(context, 'Rename', label: 'New name', initial: e.name, action: 'Rename');
        if (n == null || n.isEmpty || n == e.name) return;
        await ApiClient.I.rename(e.path, n);
        await _refresh();
      });

  Future<void> _trashItems(List<FileEntry> items) => _guard(() async {
        if (await _blockedByLock(items, 'moved to the trash')) return;
        final ok = await confirmDialog(
          context,
          'Move to trash',
          items.length == 1 ? 'Move "${items.first.name}" to the trash?' : 'Move ${items.length} items to the trash?',
          action: 'Move to trash',
        );
        if (!ok) return;
        _report(await ApiClient.I.trash(_paths(items)), 'Moved to trash');
        await _refresh();
      });

  Future<void> _restore(List<FileEntry> items) => _guard(() async {
        _report(await ApiClient.I.restore(_paths(items)), 'Restored');
        await _refresh();
      });

  Future<void> _deleteForever(List<FileEntry> items) => _guard(() async {
        if (await _blockedByLock(items, 'deleted')) return;
        final ok = await confirmDialog(context, 'Delete forever',
            'This cannot be undone. Delete ${items.length == 1 ? '"${items.first.name}"' : '${items.length} items'} permanently?',
            action: 'Delete', danger: true);
        if (!ok) return;
        _report(await ApiClient.I.deleteForever(_paths(items)), 'Deleted');
        await _refresh();
      });

  Future<void> _emptyTrash() => _guard(() async {
        final ok = await confirmDialog(context, 'Empty trash', 'Permanently delete everything in the trash?',
            action: 'Empty trash', danger: true);
        if (!ok) return;
        _report(await ApiClient.I.emptyTrash(), 'Trash emptied');
        await _refresh();
      });

  // ------------------------------------------------------- copy / move

  Future<void> _setClip(String op, List<FileEntry> items) async {
    if (op == 'move' && await _blockedByLock(items, 'moved')) return;
    if (!mounted) return;
    setState(() {
      _clip = _Clip(op, _paths(items));
      _sel.clear();
    });
    toast(context, '${items.length} item(s) ready to ${op == 'copy' ? 'copy' : 'move'}. Open a folder and tap Paste.');
  }

  Future<void> _paste() => _guard(() async {
        final c = _clip;
        if (c == null) return;
        await _transferTo(c.op, c.items, cwd);
        if (c.op == 'move' && mounted) setState(() => _clip = null);
      });

  Future<void> _transferTo(String op, List<String> items, String dest) async {
    Future<Map<String, dynamic>?> run(String conflict) => runWithProgress<Map<String, dynamic>>(
          context,
          op == 'copy' ? 'Copying' : 'Moving',
          (c) async {
            c.update(null, 'Please wait...');
            return ApiClient.I.transfer(op, items, dest, conflict);
          },
        );
    var r = await run('ask');
    if (r == null) return;
    if (r['status'] == 2) {
      final names = (r['conflicts'] as List? ?? const []).map((x) => '$x').toList();
      if (!mounted) return;
      final mode = await showDialog<String>(
        context: context,
        builder: (ctx) => SimpleDialog(
          title: Text('${names.length} item(s) already exist'),
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
              child: Text(names.take(4).join(', ') + (names.length > 4 ? ' ...' : '')),
            ),
            SimpleDialogOption(onPressed: () => Navigator.pop(ctx, 'overwrite'), child: const Text('Overwrite')),
            SimpleDialogOption(onPressed: () => Navigator.pop(ctx, 'rename'), child: const Text('Keep both')),
            SimpleDialogOption(onPressed: () => Navigator.pop(ctx, 'skip'), child: const Text('Skip these')),
          ],
        ),
      );
      if (mode == null) return;
      r = await run(mode);
      if (r == null) return;
    }
    if (mounted) _report(r, '${op == 'copy' ? 'Copied' : 'Moved'} ${r['done'] ?? ''} item(s)');
    await _refresh();
  }

  Future<void> _transferPick(String op, List<FileEntry> items) => _guard(() async {
        if (op == 'move' && await _blockedByLock(items, 'moved')) return;
        final dest = await pickFolder(context, start: cwd, title: op == 'copy' ? 'Copy to' : 'Move to');
        if (dest == null) return;
        await _transferTo(op, _paths(items), dest);
      });

  // ------------------------------------------------------ zip / unzip

  Future<void> _compress(List<FileEntry> items) => _guard(() async {
        final base = items.length == 1 ? items.first.name : 'archive';
        final name = await promptText(context, 'Create zip', label: 'Archive name', initial: '$base.zip', action: 'Next');
        if (name == null || name.isEmpty) return;
        final paths = _paths(items);
        final scan = await runWithProgress<Map<String, dynamic>>(context, 'Scanning', (c) async {
          c.update(null, 'Counting files...');
          return ApiClient.I.zipScan(paths, cwd, name);
        });
        if (scan == null || !mounted) return;
        final job = '${scan['job']}';
        final opts = await _zipOptions(scan);
        if (opts == null) {
          await ApiClient.I.zipCancel(job);
          return;
        }
        final r = await runWithProgress<Map<String, dynamic>>(
          context,
          'Creating zip',
          (c) => ApiClient.I.zipRun(
            items: paths,
            dir: cwd,
            name: name,
            job: job,
            skip: opts.skip,
            mode: opts.mode,
            onProgress: c.update,
            cancelled: () => c.cancelled,
          ),
        );
        if (!mounted) return;
        toast(context, r == null ? 'Cancelled' : 'Created ${r['name'] ?? name}');
        await _refresh();
      });

  /// Asks which kinds of files to leave out and how much to compress. Used for Compress and for downloading folders as a zip.
  Future<({List<String> skip, String mode})?> _zipOptions(Map<String, dynamic> scan, {String title = 'Zip options', String action = 'Create zip'}) {
    final cats = <String, Map<String, dynamic>>{};
    final raw = scan['cats'];
    if (raw is Map) {
      raw.forEach((k, v) {
        if (v is Map && ((v['files'] as num?) ?? 0) > 0) cats['$k'] = Map<String, dynamic>.from(v);
      });
    }
    final include = <String, bool>{for (final k in cats.keys) k: true};
    final totalFiles = ((scan['files'] as num?) ?? 0).toInt();
    final totalBytes = (scan['bytes'] as num?) ?? 0;
    String mode = 'fast';
    const names = {'image': 'Images', 'video': 'Videos', 'audio': 'Audio files', 'archive': 'Archives (zip, rar, 7z...)'};
    String label(String s) => names[s] ?? (s.isEmpty ? s : s[0].toUpperCase() + s.substring(1));
    return showDialog<({List<String> skip, String mode})>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) {
          var exFiles = 0;
          num exBytes = 0;
          for (final e in cats.entries) {
            if (include[e.key] == false) {
              exFiles += ((e.value['files'] as num?) ?? 0).toInt();
              exBytes += (e.value['bytes'] as num?) ?? 0;
            }
          }
          final left = totalFiles - exFiles;
          return AlertDialog(
            title: Text(title),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('${scan['dirs'] ?? 0} folders. Will include $left of $totalFiles files (${fmtBytes(totalBytes - exBytes)})'),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    value: mode,
                    decoration: const InputDecoration(labelText: 'Compression'),
                    items: const [
                      DropdownMenuItem(value: 'fast', child: Text('Fast (recommended)')),
                      DropdownMenuItem(value: 'small', child: Text('Smallest file')),
                      DropdownMenuItem(value: 'store', child: Text('No compression')),
                    ],
                    onChanged: (v) => setS(() => mode = v ?? 'fast'),
                  ),
                  if (cats.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    const Text('Include these file types', style: TextStyle(fontWeight: FontWeight.w600)),
                    for (final e in cats.entries)
                      CheckboxListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        value: include[e.key],
                        onChanged: (v) => setS(() => include[e.key] = v ?? true),
                        title: Text(label(e.key)),
                        subtitle: Text('${e.value['files']} files, ${fmtBytes((e.value['bytes'] as num?) ?? 0)}'),
                      ),
                  ],
                  if (left <= 0)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text('Every file is of a type you left out.', style: TextStyle(color: Colors.red.shade400, fontSize: 12)),
                    ),
                ],
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
              FilledButton(
                onPressed: left <= 0
                    ? null
                    : () => Navigator.pop(ctx, (skip: include.entries.where((e) => !e.value).map((e) => e.key).toList(), mode: mode)),
                child: Text(action),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _previewArchive(FileEntry e) async {
    final r = await Navigator.push<bool>(context, MaterialPageRoute<bool>(builder: (_) => ArchivePreviewScreen(entry: e)));
    if (r == true && mounted) await _extractFlow(e);
  }

  Future<void> _extractFlow(FileEntry e) => _guard(() async {
        final choice = await showModalBottomSheet<String>(
          context: context,
          builder: (ctx) => SafeArea(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ListTile(title: Text(e.name, style: const TextStyle(fontWeight: FontWeight.w600)), subtitle: const Text('Archive')),
                ListTile(leading: const Icon(Icons.list_alt), title: const Text('Preview contents'), onTap: () => Navigator.pop(ctx, 'preview')),
                ListTile(leading: const Icon(Icons.folder_open), title: const Text('Extract here'), onTap: () => Navigator.pop(ctx, 'here')),
                ListTile(leading: const Icon(Icons.create_new_folder_outlined), title: const Text('Extract to a new folder'), onTap: () => Navigator.pop(ctx, 'folder')),
                ListTile(leading: const Icon(Icons.drive_file_move_outline), title: const Text('Extract to...'), onTap: () => Navigator.pop(ctx, 'path')),
                ListTile(leading: const Icon(Icons.download), title: const Text('Download archive'), onTap: () => Navigator.pop(ctx, 'download')),
              ],
            ),
          ),
        );
        if (choice == null) return;
        if (choice == 'preview') {
          await _previewArchive(e);
          return;
        }
        if (choice == 'download') {
          await _download([e]);
          return;
        }
        var dest = '';
        if (choice == 'path') {
          if (!mounted) return;
          final d = await pickFolder(context, start: cwd, title: 'Extract to');
          if (d == null) return;
          dest = d;
        }
        if (!mounted) return;
        Map<String, dynamic>? plan;
        try {
          plan = await runWithProgress<Map<String, dynamic>>(context, 'Checking archive', (c) async {
            c.update(null, e.name);
            return ApiClient.I.archivePlan(e.path, choice, dest);
          });
        } catch (_) {
          plan = null; // the server has no archive_plan yet: extract anyway, with a shorter summary
        }
        if (!mounted) return;
        final willReplace = (plan?['replace'] as List?) ?? const [];
        if (willReplace.isNotEmpty) {
          final names = willReplace.take(8).map((x) => '- ${(x as Map)['name']}').join('\n');
          final more = willReplace.length > 8 ? '\n...and ${willReplace.length - 8} more' : '';
          final go = await confirmDialog(context, '${willReplace.length} file(s) will be replaced',
              'Files with the same names already exist in the destination:\n\n$names$more',
              action: 'Extract and replace', danger: true);
          if (!go) return;
        }
        final r = await runWithProgress<Map<String, dynamic>>(
          context,
          'Extracting',
          (c) => ApiClient.I.extractRun(entry: e, mode: choice, dest: dest, onProgress: c.update, cancelled: () => c.cancelled),
        );
        if (!mounted) return;
        if (r == null) {
          toast(context, 'Cancelled');
          return;
        }
        await _refresh();
        if (!mounted) return;
        final openDest = await Navigator.push<String>(
          context,
          MaterialPageRoute<String>(builder: (_) => ExtractSummaryScreen(archiveName: e.name, result: r, plan: plan)),
        );
        if (openDest != null && mounted) await _open(openDest);
      });

  // ---------------------------------------------------- info / permissions

  Widget _kv(String k, String v) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(flex: 2, child: Text(k, style: TextStyle(color: context.muted))),
            Expanded(flex: 3, child: SelectableText(v)),
          ],
        ),
      );

  Future<void> _info(List<FileEntry> items) => _guard(() async {
        final r = await runWithProgress<Map<String, dynamic>>(context, 'Reading properties', (c) async {
          c.update(null, '');
          return ApiClient.I.info(_paths(items));
        });
        if (r == null || !mounted) return;
        final rows = (r['items'] as List? ?? const []).map((x) => Map<String, dynamic>.from(x as Map)).toList();
        final tot = Map<String, dynamic>.from((r['total'] as Map?) ?? const {});
        final partial = tot['partial'] == true ? ' (partial)' : '';
        final kids = <Widget>[];
        if (rows.length == 1) {
          final x = rows.first;
          kids.addAll([
            _kv('Path', '${x['path']}'),
            _kv('Type', '${x['type'] == 'dir' ? 'Folder' : x['mime'] ?? 'File'}'),
            _kv('Size', '${fmtBytes((x['size'] as num?) ?? 0)}$partial'),
            if (x['type'] == 'dir') _kv('Contains', '${x['files']} files, ${x['dirs']} folders'),
            _kv('Permissions', '${x['perm']}'),
            _kv('Owner', '${x['owner']}'),
            _kv('Modified', fmtDate(((x['mtime'] as num?) ?? 0).toInt())),
            _kv('Writable', x['writable'] == true ? 'Yes' : 'No'),
          ]);
        } else {
          kids.addAll([
            _kv('Items', '${rows.length}'),
            _kv('Total size', '${fmtBytes((tot['size'] as num?) ?? 0)}$partial'),
            _kv('Files', '${tot['files']}'),
            _kv('Folders', '${tot['dirs']}'),
          ]);
        }
        await showDialog<void>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: Text(rows.length == 1 ? '${rows.first['name']}' : 'Properties'),
            content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: kids)),
            actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Close'))],
          ),
        );
      });

  Future<void> _chmod(List<FileEntry> items) => _guard(() async {
        var initial = items.length == 1 ? items.first.perm : '644';
        if (initial.length == 4 && initial.startsWith('0')) initial = initial.substring(1);
        final ctl = TextEditingController(text: initial);
        var fix = false;
        final res = await showDialog<({String mode, bool fix})>(
          context: context,
          builder: (ctx) => StatefulBuilder(
            builder: (ctx, setS) => AlertDialog(
              title: const Text('Permissions'),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  TextField(
                    controller: ctl,
                    enabled: !fix,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(labelText: 'Mode (octal)', hintText: '644'),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    children: [
                      for (final m in const ['644', '755', '600', '700'])
                        ActionChip(label: Text(m), onPressed: fix ? null : () => setS(() => ctl.text = m)),
                    ],
                  ),
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    value: fix,
                    onChanged: (v) => setS(() => fix = v ?? false),
                    title: const Text('Reset everything inside'),
                    subtitle: const Text('Folders 755, files 644'),
                  ),
                ],
              ),
              actions: [
                TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
                FilledButton(onPressed: () => Navigator.pop(ctx, (mode: ctl.text.trim(), fix: fix)), child: const Text('Apply')),
              ],
            ),
          ),
        );
        if (res == null) return;
        await ApiClient.I.chmod(_paths(items), res.mode, res.fix);
        if (mounted) toast(context, 'Permissions updated');
        await _refresh();
      });

  // ----------------------------------------------------------- menus

  void _showActions(FileEntry e) {
    final trash = isTrashPath(cwd);
    final acts = <_Act>[];
    if (trash) {
      acts.addAll([
        _Act(Icons.restore, 'Restore', () => _restore([e])),
        _Act(Icons.delete_forever, 'Delete forever', () => _deleteForever([e])),
        _Act(Icons.info_outline, 'Properties', () => _info([e])),
      ]);
    } else {
      acts.add(_Act(Icons.open_in_new, 'Open', () => _openEntry(e)));
      if (!e.isDir && isTextEntry(e)) acts.add(_Act(Icons.edit_outlined, 'Edit', () => _edit(e)));
      if (!e.isDir && const {'md', 'markdown', 'html', 'htm'}.contains(e.ext.toLowerCase())) acts.add(_Act(Icons.visibility_outlined, 'Preview', () => _previewText(e)));
      if (!e.isDir && const {'csv', 'tsv'}.contains(e.ext.toLowerCase())) acts.add(_Act(Icons.table_chart_outlined, 'View as table', () => _openEntry(e)));
      if (!e.isDir && (isVideoEntry(e) || isAudioEntry(e))) acts.add(_Act(Icons.play_circle_outline, 'Play', () => _play(e)));
      if (!e.isDir && e.extractable) acts.add(_Act(Icons.list_alt, 'Preview contents', () => _previewArchive(e)));
      if (!e.isDir && e.extractable) acts.add(_Act(Icons.unarchive_outlined, 'Extract', () => _extractFlow(e)));
      acts.addAll([
        _Act(Icons.download, 'Download', () => _download([e])),
        _Act(Icons.drive_file_rename_outline, 'Rename', () => _rename(e)),
        _Act(Icons.copy, 'Copy', () => _setClip('copy', [e])),
        _Act(Icons.content_cut, 'Cut', () => _setClip('move', [e])),
        _Act(Icons.file_copy_outlined, 'Copy to...', () => _transferPick('copy', [e])),
        _Act(Icons.control_point_duplicate, 'Duplicate', () => _duplicate(e)),
        _Act(Icons.link, 'Copy path', () => _copyPath([e])),
        _Act(Icons.drive_file_move_outline, 'Move to...', () => _transferPick('move', [e])),
        _Act(Icons.archive_outlined, 'Compress to zip', () => _compress([e])),
        if (e.isDir) _Act(FolderLocks.I.isLocked(e.path) ? Icons.lock_open : Icons.lock_outline, FolderLocks.I.isLocked(e.path) ? 'Unlock folder' : 'Lock folder', () => _toggleLock(e)),
        _Act(Icons.lock_outline, 'Permissions', () => _chmod([e])),
        _Act(Icons.info_outline, 'Properties', () => _info([e])),
        _Act(Icons.delete_outline, 'Move to trash', () => _trashItems([e])),
      ]);
    }
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.of(ctx).size.height * 0.8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: FileBadge(e),
                title: Text(e.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600)),
                subtitle: Text(e.isDir ? fmtDate(e.mtime) : '${fmtBytes(e.size)}  -  ${fmtDate(e.mtime)}'),
              ),
              const Divider(height: 1),
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    for (final a in acts)
                      ListTile(
                        leading: Icon(a.icon, color: context.accent),
                        title: Text(a.label),
                        onTap: () {
                          Navigator.pop(ctx);
                          a.fn();
                        },
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _sortSheet() {
    showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const ListTile(title: Text('Sort by', style: TextStyle(fontWeight: FontWeight.w600))),
              for (final o in const [['name', 'Name'], ['size', 'Size'], ['date', 'Date modified'], ['type', 'Type']])
                ListTile(
                  leading: Icon(_sortKey == o[0] ? Icons.radio_button_checked : Icons.radio_button_off, color: context.accent),
                  title: Text(o[1]),
                  onTap: () {
                    setState(() => _sortKey = o[0]);
                    setS(() {});
                  },
                ),
              SwitchListTile(
                title: const Text('Ascending'),
                value: _asc,
                onChanged: (v) {
                  setState(() => _asc = v);
                  setS(() {});
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ------------------------------------------------------------- build

  AppBar _appBar() {
    final trash = isTrashPath(cwd);
    if (_sel.isNotEmpty) {
      final items = _selected;
      return AppBar(
        leading: IconButton(icon: const Icon(Icons.close), onPressed: () => setState(() => _sel.clear())),
        title: Text('${_sel.length} selected'),
        actions: [
          if (!trash) ...[
            IconButton(tooltip: 'Copy', icon: const Icon(Icons.copy), onPressed: () => _setClip('copy', items)),
            IconButton(tooltip: 'Cut', icon: const Icon(Icons.content_cut), onPressed: () => _setClip('move', items)),
            IconButton(tooltip: 'Download', icon: const Icon(Icons.download), onPressed: () => _download(items)),
            IconButton(tooltip: 'Move to trash', icon: const Icon(Icons.delete_outline), onPressed: () => _trashItems(items)),
          ] else ...[
            IconButton(tooltip: 'Restore', icon: const Icon(Icons.restore), onPressed: () => _restore(items)),
            IconButton(tooltip: 'Delete forever', icon: const Icon(Icons.delete_forever), onPressed: () => _deleteForever(items)),
          ],
          PopupMenuButton<String>(
            onSelected: (v) {
              switch (v) {
                case 'all':
                  setState(() => _sel.addAll(_view.map((e) => e.path)));
                  break;
                case 'zip':
                  _compress(items);
                  break;
                case 'extract':
                  _extractFlow(items.first);
                  break;
                case 'rename':
                  _rename(items.first);
                  break;
                case 'copyto':
                  _transferPick('copy', items);
                  break;
                case 'moveto':
                  _transferPick('move', items);
                  break;
                case 'perm':
                  _chmod(items);
                  break;
                case 'dup':
                  _duplicate(items.first);
                  break;
                case 'path':
                  _copyPath(items);
                  break;
                case 'info':
                  _info(items);
                  break;
              }
            },
            itemBuilder: (_) => [
              const PopupMenuItem(value: 'all', child: Text('Select all')),
              if (!trash) const PopupMenuItem(value: 'zip', child: Text('Compress to zip')),
              if (!trash && items.length == 1 && items.first.extractable) const PopupMenuItem(value: 'extract', child: Text('Extract')),
              if (!trash && items.length == 1) const PopupMenuItem(value: 'rename', child: Text('Rename')),
              if (!trash) const PopupMenuItem(value: 'copyto', child: Text('Copy to...')),
              if (!trash) const PopupMenuItem(value: 'moveto', child: Text('Move to...')),
              if (!trash && items.length == 1) const PopupMenuItem(value: 'dup', child: Text('Duplicate')),
              const PopupMenuItem(value: 'path', child: Text('Copy path')),
              if (!trash) const PopupMenuItem(value: 'perm', child: Text('Permissions')),
              const PopupMenuItem(value: 'info', child: Text('Properties')),
            ],
          ),
        ],
      );
    }
    return AppBar(
      title: const Row(children: [Icon(Icons.folder, color: kYellow), SizedBox(width: 8), Text('KFiles', style: TextStyle(fontWeight: FontWeight.w600))]),
      actions: [
        const ThemeToggleButton(color: Colors.white),
        IconButton(tooltip: 'Search', icon: const Icon(Icons.search), onPressed: () => _openSearch(_searchCtl.text.trim())),
        PopupMenuButton<String>(
          onSelected: (v) {
            switch (v) {
              case 'file':
                _mkfile();
                break;
              case 'structure':
                _structure();
                break;
              case 'trash':
                _open('.trash');
                break;
              case 'sort':
                _sortSheet();
                break;
              case 'size':
                _sizeSheet();
                break;
              case 'all':
                setState(() => _sel.addAll(_view.map((e) => e.path)));
                break;
            }
          },
          itemBuilder: (_) => const [
            PopupMenuItem(value: 'file', child: Text('New file')),
            PopupMenuItem(value: 'structure', child: Text('Create structure')),
            PopupMenuItem(value: 'sort', child: Text('Sort by...')),
            PopupMenuItem(value: 'size', child: Text('Item size...')),
            PopupMenuItem(value: 'all', child: Text('Select all')),
            PopupMenuItem(value: 'trash', child: Text('Open trash')),
          ],
        ),
      ],
    );
  }

  Widget _quotaBar() {
    final used = (_stats['used'] as num?)?.toDouble();
    final limit = (_stats['limit'] as num?)?.toDouble();
    if (used == null || limit == null || limit <= 0) return const SizedBox.shrink();
    final frac = (used / limit).clamp(0.0, 1.0).toDouble();
    final account = '${_stats['source']}' == 'account';
    final color = frac > 0.95 ? Colors.red.shade400 : (frac > 0.85 ? Colors.orange.shade600 : context.accent);
    return InkWell(
      onTap: _loadStats,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 0, 14, 6),
        child: Column(children: [
          Row(children: [
            Icon(Icons.storage_outlined, size: 14, color: context.muted),
            const SizedBox(width: 6),
            Text(account ? 'Account quota' : 'Server disk', style: TextStyle(fontSize: 12, color: context.muted)),
            const Spacer(),
            Text('${fmtBytes(used)} of ${fmtBytes(limit)}  (${(frac * 100).round()}%)', style: TextStyle(fontSize: 12, color: frac > 0.85 ? color : context.muted, fontWeight: frac > 0.85 ? FontWeight.w600 : FontWeight.w400)),
          ]),
          const SizedBox(height: 3),
          LinearProgressIndicator(value: frac, minHeight: 4, color: color, borderRadius: BorderRadius.circular(3)),
        ]),
      ),
    );
  }

  Future<void> _copyPath(List<FileEntry> items) async {
    final text = items.map((e) {
      final n = normPath(e.path);
      return n == '.' ? '/' : '/$n';
    }).join('\n');
    await Clipboard.setData(ClipboardData(text: text));
    if (mounted) toast(context, items.length == 1 ? 'Path copied' : '${items.length} paths copied');
  }

  /// Makes a copy next to the original (name conflicts get a new name), then selects the new item.
  Future<void> _duplicate(FileEntry e) => _guard(() async {
        final dest = parentOf(e.path);
        final r = await runWithProgress<Map<String, dynamic>>(context, 'Duplicating', (c) async {
          c.update(null, e.name);
          return ApiClient.I.transfer('copy', [e.path], dest, 'rename');
        });
        if (r == null || !mounted) return;
        if (r['status'] != 1) {
          toast(context, 'The item could not be duplicated.');
          return;
        }
        toast(context, 'Duplicated');
        await _refresh();
        final made = ((r['paths'] as List?) ?? const []).map((x) => normPath('$x')).toSet();
        if (made.isNotEmpty && mounted) {
          setState(() {
            _sel
              ..clear()
              ..addAll(_all.where((x) => made.contains(normPath(x.path))).map((x) => x.path));
          });
        }
      });

  Widget _breadcrumb({bool onDark = false}) {
    final segs = pathSegments(cwd);
    if (_crumbFor != cwd) {
      _crumbFor = cwd;
      // A deep path scrolls so the newest folder is in view.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_crumbSc.hasClients) _crumbSc.jumpTo(_crumbSc.position.maxScrollExtent);
      });
    }
    return SizedBox(
      width: double.infinity,
      child: SingleChildScrollView(
      controller: _crumbSc,
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          InkWell(onTap: () => _open('.'), child: Padding(padding: const EdgeInsets.all(6), child: Icon(Icons.home, color: onDark ? Colors.white : context.accent))),
          for (var i = 0; i < segs.length; i++) ...[
            Icon(Icons.chevron_right, size: 18, color: onDark ? Colors.white70 : context.muted),
            InkWell(
              onTap: () => _open(segs.sublist(0, i + 1).join('/')),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
                child: Text(segs[i], style: TextStyle(color: onDark ? Colors.white : null, fontSize: 14, fontWeight: i == segs.length - 1 ? FontWeight.w800 : FontWeight.w500)),
              ),
            ),
          ],
        ],
      ),
      ),
    );
  }

  // ---------- modern header, buttons and rows ----------
  Widget _hdrBtn(IconData icon, VoidCallback onTap, {String? tip}) => Tooltip(
        message: tip ?? '',
        child: Material(
          color: Colors.white.withAlpha(30),
          borderRadius: BorderRadius.circular(14),
          child: InkWell(borderRadius: BorderRadius.circular(14), onTap: onTap, child: SizedBox(width: 42, height: 42, child: Icon(icon, color: Colors.white, size: 23))),
        ),
      );

  Widget _diskPill() {
    final used = (_stats['used'] as num?)?.toDouble();
    final limit = (_stats['limit'] as num?)?.toDouble();
    if (used == null || limit == null || limit <= 0) return const SizedBox.shrink();
    return InkWell(
      onTap: _loadStats,
      borderRadius: BorderRadius.circular(22),
      child: Container(
        padding: const EdgeInsets.fromLTRB(10, 7, 8, 7),
        decoration: BoxDecoration(color: Colors.white.withAlpha(30), borderRadius: BorderRadius.circular(22), border: Border.all(color: Colors.white24)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          const Icon(Icons.dns_outlined, color: Colors.white, size: 24),
          const SizedBox(width: 8),
          Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(fmtBytes(used), style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 13.5)),
            Text('of ${fmtBytes(limit)}', style: const TextStyle(color: Color(0xFFE4DAFF), fontSize: 11)),
          ]),
          const SizedBox(width: 8),
          DiskRing(frac: used / limit, size: 38),
        ]),
      ),
    );
  }

  Widget _header() {
    return Container(
      padding: EdgeInsets.fromLTRB(12, MediaQuery.of(context).padding.top + 10, 12, 16),
      decoration: BoxDecoration(
        gradient: LinearGradient(colors: context.isDark ? const [Color(0xFF2A1670), Color(0xFF0D0A1F)] : const [Color(0xFF7A2BF0), Color(0xFF5B21D6)], begin: Alignment.topCenter, end: Alignment.bottomCenter),
        borderRadius: const BorderRadius.vertical(bottom: Radius.circular(30)),
      ),
      child: Column(children: [
        Row(children: [
          _hdrBtn(Icons.menu, () => _sk.currentState?.openDrawer(), tip: 'File tree'),
          const SizedBox(width: 10),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
            decoration: BoxDecoration(color: Colors.white.withAlpha(24), borderRadius: BorderRadius.circular(16)),
            child: const Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(Icons.folder, color: kYellow, size: 24),
              SizedBox(width: 8),
              Text('KFiles', style: TextStyle(color: Colors.white, fontSize: 19, fontWeight: FontWeight.w800)),
            ]),
          ),
          const Spacer(),
          Container(
            decoration: BoxDecoration(color: Colors.white.withAlpha(30), borderRadius: BorderRadius.circular(14)),
            child: const ThemeToggleButton(color: Colors.white),
          ),
          const SizedBox(width: 8),
          _hdrBtn(Icons.search, () => _openSearch(_searchCtl.text.trim()), tip: 'Search'),
          const SizedBox(width: 8),
          PopupMenuButton<String>(
            onSelected: (v) {
              switch (v) {
                case 'file':
                  _mkfile();
                  break;
                case 'structure':
                  _structure();
                  break;
                case 'trash':
                  _open('.trash');
                  break;
                case 'sort':
                  _sortSheet();
                  break;
                case 'size':
                  _sizeSheet();
                  break;
                case 'all':
                  setState(() => _sel.addAll(_view.map((e) => e.path)));
                  break;
              }
            },
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'file', child: Text('New file')),
              PopupMenuItem(value: 'structure', child: Text('Create structure')),
              PopupMenuItem(value: 'sort', child: Text('Sort by...')),
              PopupMenuItem(value: 'size', child: Text('Item size...')),
              PopupMenuItem(value: 'all', child: Text('Select all')),
              PopupMenuItem(value: 'trash', child: Text('Open trash')),
            ],
            child: Container(width: 42, height: 42, decoration: BoxDecoration(color: Colors.white.withAlpha(30), borderRadius: BorderRadius.circular(14)), child: const Icon(Icons.more_vert, color: Colors.white, size: 23)),
          ),
        ]),
        const SizedBox(height: 12),
        Row(children: [
          Expanded(
            child: Container(
              height: 50,
              padding: const EdgeInsets.symmetric(horizontal: 8),
              alignment: Alignment.centerLeft,
              decoration: BoxDecoration(color: Colors.white.withAlpha(30), borderRadius: BorderRadius.circular(24), border: Border.all(color: Colors.white24)),
              child: _breadcrumb(onDark: true),
            ),
          ),
          const SizedBox(width: 10),
          _diskPill(),
        ]),
      ]),
    );
  }

  Widget _sq(IconData i, VoidCallback? f, {bool on = false, String tip = ''}) => Tooltip(
        message: tip,
        child: Material(
          color: on ? context.soft : context.panel,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: BorderSide(color: on ? context.accent : context.line)),
          child: InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: f,
            child: SizedBox(height: 42, width: double.infinity, child: Icon(i, size: 21, color: f == null ? context.muted.withAlpha(110) : (on ? context.accent : null))),
          ),
        ),
      );

  Widget _navRow() {
    Widget w(Widget c) => Expanded(child: Padding(padding: const EdgeInsets.symmetric(horizontal: 3), child: c));
    return Row(children: [
      w(_sq(Icons.arrow_back, _back.isEmpty ? null : _goBack, tip: 'Back')),
      w(_sq(Icons.arrow_forward, _fwd.isEmpty ? null : _goFwd, tip: 'Forward')),
      w(_sq(Icons.arrow_upward, cwd == '.' ? null : () => _open(parentOf(cwd)), tip: 'Up')),
      w(_sq(Icons.refresh, _refresh, tip: 'Refresh')),
      w(_sq(_hidden ? Icons.visibility : Icons.visibility_off, () {
        setState(() => _hidden = !_hidden);
        _refresh();
      }, on: _hidden, tip: 'Hidden files')),
    ]);
  }

  Widget _pillBtn(String label, IconData icon, VoidCallback onTap) => Material(
        color: context.panel,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: BorderSide(color: context.line)),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: onTap,
          child: SizedBox(
            height: 48,
            child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              Icon(icon, size: 20, color: context.accent),
              const SizedBox(width: 6),
              Flexible(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5, color: context.accent))),
            ]),
          ),
        ),
      );

  Widget _newButton() => PopupMenuButton<String>(
        onSelected: (v) {
          if (v == 'folder') _mkdir();
          if (v == 'file') _mkfile();
          if (v == 'structure') _structure();
        },
        itemBuilder: (_) => const [
          PopupMenuItem(value: 'folder', child: Text('New folder')),
          PopupMenuItem(value: 'file', child: Text('New file')),
          PopupMenuItem(value: 'structure', child: Text('Create structure')),
        ],
        child: Container(
          height: 48,
          decoration: BoxDecoration(gradient: kBrandGradient, borderRadius: BorderRadius.circular(16), boxShadow: [BoxShadow(color: const Color(0xFF6D28D9).withAlpha(80), blurRadius: 12, offset: const Offset(0, 5))]),
          child: const Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            Icon(Icons.add, color: Colors.white, size: 22),
            SizedBox(width: 4),
            Text('New', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 14.5)),
            Icon(Icons.keyboard_arrow_down, color: Colors.white, size: 20),
          ]),
        ),
      );

  Widget _row(FileEntry e) {
    final selected = _sel.contains(e.path);
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      decoration: BoxDecoration(
        color: selected ? context.soft : context.panel,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: selected ? context.accent : context.line, width: selected ? 1.6 : 1),
      ),
      child: ListTile(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        dense: _density == 0,
        visualDensity: _density == 0 ? VisualDensity.compact : VisualDensity.standard,
        leading: FileBadge(e, size: const [30.0, 40.0, 54.0][_density], locked: e.isDir && FolderLocks.I.isLocked(e.path)),
        title: Text(e.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontWeight: FontWeight.w700, fontSize: const [12.5, 14.0, 16.0][_density])),
        subtitle: Text(e.isDir ? fmtDate(e.mtime) : '${fmtBytes(e.size)}  -  ${fmtDate(e.mtime)}', style: TextStyle(fontSize: const [10.5, 12.0, 13.0][_density])),
        trailing: _sel.isNotEmpty
            ? Checkbox(value: selected, onChanged: (_) => _toggle(e))
            : IconButton(icon: const Icon(Icons.more_vert), onPressed: () => _showActions(e)),
        onTap: () => _openEntry(e),
        onLongPress: () => _toggle(e),
      ),
    );
  }

  Widget _cell(FileEntry e) {
    final selected = _sel.contains(e.path);
    return InkWell(
      onTap: () => _openEntry(e),
      onLongPress: () => _toggle(e),
      child: Container(
        margin: const EdgeInsets.all(4),
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: selected ? context.soft : context.panel,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: selected ? context.accent : context.line, width: selected ? 2 : 1),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            FileBadge(e, size: const [34.0, 48.0, 72.0][_density], locked: e.isDir && FolderLocks.I.isLocked(e.path)),
            const SizedBox(height: 6),
            Text(e.name, maxLines: 2, textAlign: TextAlign.center, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: const [11.0, 12.0, 14.0][_density])),
          ],
        ),
      ),
    );
  }

  Widget _body() {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(_error!, textAlign: TextAlign.center),
              const SizedBox(height: 12),
              FilledButton(onPressed: _refresh, child: const Text('Try again')),
              TextButton(onPressed: () => _open('.'), child: const Text('Go to home folder')),
            ],
          ),
        ),
      );
    }
    final v = _view;
    return RefreshIndicator(
      onRefresh: _refresh,
      child: v.isEmpty
          ? ListView(children: const [SizedBox(height: 120), Center(child: Text('This folder is empty'))])
          : _grid
              ? GridView.builder(
                  controller: _scroll,
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.all(8),
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: const [5, 3, 2][_density], childAspectRatio: const [0.85, 0.95, 1.1][_density]),
                  itemCount: v.length,
                  itemBuilder: (_, i) => _cell(v[i]),
                )
              : ListView.builder(
                  controller: _scroll,
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.only(top: 2, bottom: 12),
                  itemCount: v.length,
                  itemBuilder: (_, i) => _row(v[i]),
                ),
    );
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final trash = isTrashPath(cwd);
    final clip = _clip;
    final selecting = _sel.isNotEmpty;
    return Scaffold(
      key: _sk,
      backgroundColor: context.bg,
      drawer: FileTreeDrawer(cwd: cwd, stats: _stats, hidden: _hidden, onOpen: _open),
      appBar: selecting ? _appBar() : null,
      body: Column(
        children: [
          if (!selecting) _header() else Padding(padding: const EdgeInsets.fromLTRB(12, 8, 12, 0), child: _breadcrumb()),
          Padding(padding: const EdgeInsets.fromLTRB(9, 10, 9, 0), child: _navRow()),
          if (_refreshing) const Padding(padding: EdgeInsets.only(top: 6), child: LinearProgressIndicator(minHeight: 2)),
          if (!trash)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
              child: Row(
                children: [
                  Expanded(flex: 4, child: _newButton()),
                  const SizedBox(width: 8),
                  Expanded(flex: 4, child: _pillBtn('Upload', Icons.cloud_upload_outlined, _upload)),
                  const SizedBox(width: 8),
                  Expanded(
                    flex: 4,
                    child: _pillBtn('Select', Icons.check_circle_outline, () => setState(() {
                          if (_sel.isEmpty && _all.isNotEmpty) _sel.add(_view.first.path);
                        })),
                  ),
                  const SizedBox(width: 8),
                  SizedBox(
                    width: 48,
                    child: Material(
                      color: _grid ? context.soft : context.panel,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: BorderSide(color: _grid ? context.accent : context.line)),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(16),
                        onTap: () {
                          setState(() => _grid = !_grid);
                          Prefs.saveGridView(_grid);
                        },
                        child: SizedBox(height: 48, child: Icon(_grid ? Icons.view_list : Icons.grid_view, color: context.accent)),
                      ),
                    ),
                  ),
                ],
              ),
            )
          else
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(backgroundColor: Colors.red.shade700, minimumSize: const Size.fromHeight(48)),
                  onPressed: _emptyTrash,
                  icon: const Icon(Icons.delete_forever),
                  label: const Text('Empty trash'),
                ),
              ),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 4),
            child: Row(children: [
              Expanded(
                child: TextField(
                  controller: _searchCtl,
                  textInputAction: TextInputAction.search,
                  onSubmitted: (q) => _openSearch(q.trim()),
                  decoration: const InputDecoration(hintText: 'Search files and folders...', prefixIcon: Icon(Icons.search)),
                ),
              ),
              const SizedBox(width: 10),
              SizedBox(width: 48, height: 48, child: _sq(Icons.filter_alt_outlined, _sortSheet, tip: 'Sort')),
            ]),
          ),
          if (selecting) _quotaBar(),
          const UploadPanel(),
          if (clip != null)
            Material(
              color: context.soft,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Row(
                  children: [
                    Icon(clip.op == 'copy' ? Icons.copy : Icons.content_cut, size: 18, color: context.accent),
                    const SizedBox(width: 8),
                    Expanded(child: Text('${clip.items.length} item(s) to ${clip.op == 'copy' ? 'copy' : 'move'}')),
                    TextButton(onPressed: _paste, child: const Text('Paste here')),
                    IconButton(icon: const Icon(Icons.close, size: 18), onPressed: () => setState(() => _clip = null)),
                  ],
                ),
              ),
            ),
          Expanded(child: _body()),
        ],
      ),
    );
  }
}
