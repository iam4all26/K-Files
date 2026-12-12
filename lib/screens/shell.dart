import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/workspace.dart';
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
                if (!inTab)
                  NavigationBar(
                    selectedIndex: _tab,
                    onDestinationSelected: (i) => setState(() => _tab = i),
                    destinations: const [
                      NavigationDestination(icon: Icon(Icons.home_outlined), selectedIcon: Icon(Icons.home), label: 'Home'),
                      NavigationDestination(icon: Icon(Icons.folder_outlined), selectedIcon: Icon(Icons.folder), label: 'Files'),
                      NavigationDestination(icon: Icon(Icons.apps_outlined), selectedIcon: Icon(Icons.apps), label: 'Tools'),
                      NavigationDestination(icon: Icon(Icons.cloud_upload_outlined), selectedIcon: Icon(Icons.cloud_upload), label: 'Backups'),
                      NavigationDestination(icon: Icon(Icons.more_horiz), selectedIcon: Icon(Icons.more_horiz), label: 'More'),
                    ],
                  ),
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
