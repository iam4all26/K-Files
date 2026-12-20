import 'package:flutter/material.dart';

import '../../core/git_api.dart';
import '../../ui/dialogs.dart';
import '../../ui/kit.dart';
import '../../ui/theme.dart';
import '../db/db_widgets.dart';
import 'git_screen.dart';
import 'git_views.dart';
import 'git_views2.dart';

/// One repository: files, commits, branches, pull requests, Actions and deploy.
class RepoScreen extends StatefulWidget {
  final GhRepo repo;
  const RepoScreen({super.key, required this.repo});

  @override
  State<RepoScreen> createState() => _RepoScreenState();
}

class _RepoScreenState extends State<RepoScreen> {
  late String _branch = widget.repo.branch;
  List<String> _branches = [];

  String get full => widget.repo.full;

  @override
  void initState() {
    super.initState();
    _loadBranches();
  }

  Future<void> _loadBranches() async {
    try {
      final b = await GitApi.branches(full);
      if (mounted) setState(() => _branches = [for (final x in b) '${x['name']}']);
    } catch (_) {}
  }

  Future<void> _switch() async {
    final names = _branches.isEmpty ? [_branch] : _branches;
    final r = await pickBranch(context, names, _branch);
    if (r != null && mounted) setState(() => _branch = r);
  }

  Future<void> _menu(String v) async {
    final repo = widget.repo;
    if (v == 'archive') {
      final ok = await confirmDialog(context, repo.archived ? 'Unarchive?' : 'Archive?', repo.archived ? 'The repository becomes writable again.' : 'The repository becomes read-only.', action: repo.archived ? 'Unarchive' : 'Archive');
      if (!ok || !mounted) return;
      try {
        await GitApi.archive(full, !repo.archived);
        if (mounted) Navigator.pop(context);
      } catch (e) {
        if (mounted) await showError(context, e);
      }
    }
    if (v == 'delete') {
      final c = await promptText(context, 'Delete ${repo.name}', label: 'Type "$full" to confirm', action: 'Delete');
      if (c == null || !mounted) return;
      try {
        await GitApi.deleteRepo(full, c);
        if (mounted) {
          toast(context, 'Deleted');
          Navigator.pop(context);
        }
      } catch (e) {
        if (mounted) await showError(context, e);
      }
    }
    if (v == 'visibility') {
      try {
        await GitApi.updateRepo(full, private: repo.private ? '0' : '1');
        if (mounted) {
          toast(context, repo.private ? 'Now public' : 'Now private');
          Navigator.pop(context);
        }
      } catch (e) {
        if (mounted) await showError(context, e);
      }
    }
    if (v == 'zip') {
      try {
        copyText(context, await GitApi.zipLink(full, _branch));
      } catch (e) {
        if (mounted) await showError(context, e);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final repo = widget.repo;
    return DefaultTabController(
      length: 6,
      child: Scaffold(
        backgroundColor: context.bg,
        appBar: AppBar(
          title: Text(repo.name, overflow: TextOverflow.ellipsis),
          actions: [
            PopupMenuButton<String>(
              onSelected: _menu,
              itemBuilder: (_) => [
                const PopupMenuItem(value: 'zip', child: Text('Copy download link (ZIP)')),
                PopupMenuItem(value: 'visibility', child: Text(repo.private ? 'Make public' : 'Make private')),
                PopupMenuItem(value: 'archive', child: Text(repo.archived ? 'Unarchive' : 'Archive')),
                const PopupMenuItem(value: 'delete', child: Text('Delete repository')),
              ],
            ),
          ],
          bottom: const TabBar(isScrollable: true, tabs: [Tab(text: 'Files'), Tab(text: 'Commits'), Tab(text: 'Branches'), Tab(text: 'Pull requests'), Tab(text: 'Actions'), Tab(text: 'Deploy')]),
        ),
        body: Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
            child: Panel(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              onTap: _switch,
              child: Row(children: [
                Icon(Icons.call_split, color: context.accent, size: 20),
                const SizedBox(width: 10),
                Expanded(child: Text(_branch, style: const TextStyle(fontWeight: FontWeight.w800))),
                Text(repo.push ? 'Switch branch' : 'Read only', style: TextStyle(color: context.accent, fontSize: 12.5, fontWeight: FontWeight.w700)),
                Icon(Icons.keyboard_arrow_down, color: context.accent),
              ]),
            ),
          ),
          Expanded(
            child: TabBarView(children: [
              FilesTab(key: ValueKey('f$_branch'), repo: full, branch: _branch, canPush: repo.push),
              CommitsTab(key: ValueKey('c$_branch'), repo: full, branch: _branch, canPush: repo.push),
              BranchesTab(repo: full, current: _branch, defaultBranch: repo.branch, canPush: repo.push, onSwitch: (b) => setState(() => _branch = b), onChanged: _loadBranches),
              PrsTab(repo: full, branch: _branch, base: repo.branch, canPush: repo.push),
              ActionsTab(key: ValueKey('a$_branch'), repo: full, branch: _branch),
              DeployTab(key: ValueKey('d$_branch'), repo: full, branch: _branch),
            ]),
          ),
        ]),
      ),
    );
  }
}

/// Small helpers shared by the tabs.
Widget gitCard(BuildContext context, {required Widget child, VoidCallback? onTap}) => Container(
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(color: context.panel, borderRadius: BorderRadius.circular(18), border: Border.all(color: context.line)),
      child: Material(color: Colors.transparent, child: InkWell(borderRadius: BorderRadius.circular(18), onTap: onTap, child: Padding(padding: const EdgeInsets.fromLTRB(14, 10, 8, 10), child: child))),
    );

Widget gitTag(BuildContext context, String t, {Color? c}) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(color: (c ?? context.accent).withAlpha(34), borderRadius: BorderRadius.circular(99)),
      child: Text(t, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: c ?? context.accent)),
    );

Widget gitPatch(BuildContext context, String patch) => Container(
      width: double.infinity,
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(color: context.soft2, borderRadius: BorderRadius.circular(10)),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          for (final l in patch.split('\n'))
            Text(l.isEmpty ? ' ' : l,
                style: TextStyle(
                    fontFamily: 'JetBrainsMono',
                    fontSize: 11,
                    color: l.startsWith('+') ? const Color(0xFF16A34A) : (l.startsWith('-') ? const Color(0xFFDC2626) : (l.startsWith('@@') ? context.accent : null)))),
        ]),
      ),
    );

Widget gitLoading(String error, VoidCallback retry) => ErrorPanel(message: error, onRetry: retry);
