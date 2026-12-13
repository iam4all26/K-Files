import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/workspace.dart';
import '../ui/theme.dart';
import 'files_screen.dart';
import 'home_screen.dart';
import 'more_screens.dart';

class Shell extends StatefulWidget {
  const Shell({super.key});

  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> {
  int _tab = 0;
  final GlobalKey<FilesScreenState> _filesKey = GlobalKey<FilesScreenState>();
  final Workspace _ws = Workspace.I;

  @override
  void initState() {
    super.initState();
    _ws.openFolderHook = (dir) {
      if (!mounted) return;
      setState(() => _tab = 1);
      _filesKey.currentState?.goTo(dir);
    };
  }

  @override
  void dispose() {
    _ws.openFolderHook = null;
    _ws.clear();
    super.dispose();
  }

  Future<void> _back() async {
    final t = _ws.activeTab;
    if (t != null) {
      // Back inside an open tab: closes its top screen (an editor with unsaved changes asks first).
      await t.nav.currentState?.maybePop();
      return;
    }
    if (_tab == 1 && (_filesKey.currentState?.handleBack() ?? false)) return;
    if (_tab != 0) {
      setState(() => _tab = 0);
      return;
    }
    SystemNavigator.pop();
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        _back();
      },
      child: AnimatedBuilder(
        animation: _ws,
        builder: (context, _) {
          final active = _ws.activeTab;
          final inTab = active != null;
          final keyboard = MediaQuery.of(context).viewInsets.bottom > 0;
          final stackIndex = inTab ? 1 + _ws.tabs.indexOf(active) : 0;
          return Scaffold(
            body: IndexedStack(
              index: stackIndex,
              children: [
                KeyedSubtree(
                  key: const ValueKey<String>('main'),
                  child: TickerMode(
                    enabled: !inTab,
                    child: IndexedStack(
                      index: _tab,
                      children: [
                        HomeScreen(
                          onOpenFiles: () => setState(() => _tab = 1),
                          onOpenTab: (i) => setState(() => _tab = i),
                          onOpenFolder: (dir) {
                            setState(() => _tab = 1);
                            _filesKey.currentState?.goTo(dir);
                          },
                          onOpenFile: (e) {
                            setState(() => _tab = 1);
                            _filesKey.currentState?.openEntry(e);
                          },
                          onDownloadFile: (e) => _filesKey.currentState?.downloadEntry(e),
                        ),
                        FilesScreen(key: _filesKey),
                        const ToolsScreen(),
                        const BackupsScreen(),
                        const MoreScreen(),
                      ],
                    ),
                  ),
                ),
                for (final t in _ws.tabs)
                  KeyedSubtree(
                    key: ValueKey<int>(t.id),
                    child: TickerMode(enabled: t.id == _ws.activeId, child: _TabHost(tab: t)),
                  ),
              ],
            ),
            bottomNavigationBar: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (_ws.tabs.isNotEmpty && !(inTab && keyboard)) _TabStrip(ws: _ws, bottomSafe: inTab),
                if (!inTab) _FloatNav(index: _tab, onTap: (i) => setState(() => _tab = i)),
              ],
            ),
          );
        },
      ),
    );
  }
}

/// Holds one tab's screen in its own Navigator. The empty page underneath lets the screen pop itself and return a result.
class _TabHost extends StatelessWidget {
  final WorkTab tab;
  const _TabHost({required this.tab});

  @override
  Widget build(BuildContext context) {
    return Navigator(
      key: tab.nav,
      onGenerateInitialRoutes: (navigator, initialRoute) => <Route<dynamic>>[
        PageRouteBuilder<void>(pageBuilder: (_, __, ___) => const SizedBox.shrink()),
        tab.root,
      ],
    );
  }
}

Color _idle(ColorScheme cs) => Color.alphaBlend(cs.onSurface.withAlpha(22), cs.surface);

/// The row of open tabs. The first button goes back to the main screens.
class _TabStrip extends StatelessWidget {
  final Workspace ws;
  final bool bottomSafe;
  const _TabStrip({required this.ws, required this.bottomSafe});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final mainOn = ws.activeId == 0;
    return Material(
      color: cs.surface,
      elevation: 3,
      child: SafeArea(
        top: false,
        bottom: bottomSafe,
        child: SizedBox(
          height: 46,
          child: Row(
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
                child: InkWell(
                  borderRadius: BorderRadius.circular(18),
                  onTap: ws.showMain,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    decoration: BoxDecoration(color: mainOn ? cs.primaryContainer : _idle(cs), borderRadius: BorderRadius.circular(18)),
                    child: Icon(Icons.grid_view_rounded, size: 20, color: mainOn ? cs.onPrimaryContainer : cs.onSurfaceVariant),
                  ),
                ),
              ),
              Expanded(
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.only(right: 6),
                  children: [for (final t in ws.tabs) _chip(context, t)],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _chip(BuildContext context, WorkTab t) {
    final cs = Theme.of(context).colorScheme;
    final on = ws.activeId == t.id;
    final fg = on ? cs.onPrimaryContainer : cs.onSurfaceVariant;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 6),
      child: Material(
        color: on ? cs.primaryContainer : _idle(cs),
        borderRadius: BorderRadius.circular(18),
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: () => ws.show(t),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 170),
            child: Padding(
              padding: const EdgeInsets.only(left: 10),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(t.icon, size: 16, color: fg),
                  const SizedBox(width: 6),
                  Flexible(child: Text(t.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, color: fg, fontWeight: on ? FontWeight.w600 : FontWeight.w500))),
                  InkWell(
                    borderRadius: BorderRadius.circular(18),
                    onTap: () => ws.requestClose(t),
                    child: Padding(padding: const EdgeInsets.all(8), child: Icon(Icons.close, size: 15, color: fg)),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The floating bottom bar: a rounded panel, the active tab is a gradient pill.
class _FloatNav extends StatelessWidget {
  final int index;
  final ValueChanged<int> onTap;
  const _FloatNav({required this.index, required this.onTap});

  static const List<(IconData, IconData, String)> _items = [
    (Icons.home_outlined, Icons.home_rounded, 'Home'),
    (Icons.folder_outlined, Icons.folder_rounded, 'Files'),
    (Icons.apps_outlined, Icons.apps_rounded, 'Tools'),
    (Icons.cloud_upload_outlined, Icons.cloud_upload_rounded, 'Backups'),
    (Icons.more_horiz, Icons.more_horiz, 'More'),
  ];

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(12, 6, 12, MediaQuery.of(context).padding.bottom + 8),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 6),
        decoration: BoxDecoration(
          color: context.panel,
          borderRadius: BorderRadius.circular(30),
          border: Border.all(color: context.line),
          boxShadow: [BoxShadow(color: const Color(0xFF6D28D9).withAlpha(context.isDark ? 40 : 34), blurRadius: 18, offset: const Offset(0, 6))],
        ),
        child: Row(children: [
          for (var i = 0; i < _items.length; i++)
            Expanded(
              child: InkWell(
                borderRadius: BorderRadius.circular(22),
                onTap: () => onTap(i),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 180),
                    padding: EdgeInsets.symmetric(horizontal: i == index ? 20 : 12, vertical: 8),
                    decoration: BoxDecoration(
                      gradient: i == index ? kBrandGradient : null,
                      borderRadius: BorderRadius.circular(20),
                      boxShadow: i == index ? [BoxShadow(color: const Color(0xFF6D28D9).withAlpha(90), blurRadius: 10, offset: const Offset(0, 4))] : null,
                    ),
                    child: Icon(i == index ? _items[i].$2 : _items[i].$1, size: 24, color: i == index ? Colors.white : context.muted),
                  ),
                  const SizedBox(height: 3),
                  Text(_items[i].$3, style: TextStyle(fontSize: 11.5, fontWeight: i == index ? FontWeight.w800 : FontWeight.w600, color: i == index ? context.accent : context.muted)),
                ]),
              ),
            ),
        ]),
      ),
    );
  }
}
