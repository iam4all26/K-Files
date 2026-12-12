import 'dart:async';

import 'package:flutter/material.dart';

import '../ui/dialogs.dart';

/// One open screen (an editor, a viewer, the database tool...). It has its own Navigator, so screens it opens stay inside it.
class WorkTab {
  final int id;
  final String key;
  final String title;
  final IconData icon;
  final GlobalKey<NavigatorState> nav = GlobalKey<NavigatorState>();
  final Completer<Object?> done = Completer<Object?>();
  late final Route<Object?> root;
  WorkTab(this.id, this.key, this.title, this.icon);
}

/// Keeps several screens open at once. Switching away does not close them, so scroll position, unsaved text and zoom stay as they were.
class Workspace extends ChangeNotifier {
  Workspace._();
  static final Workspace I = Workspace._();

  static const int maxTabs = 8;

  final List<WorkTab> tabs = [];

  /// Set by the main shell: switch to the Files tab and show this folder.
  void Function(String dir)? openFolderHook;

  void openFolder(String dir) {
    showMain();
    openFolderHook?.call(dir);
  }
  int activeId = 0; // 0 = the main screens (Home, Files, Tools, Backups, More)
  int _next = 1;

  WorkTab? get activeTab {
    if (activeId == 0) return null;
    for (final t in tabs) {
      if (t.id == activeId) return t;
    }
    return null;
  }

  /// Opens [builder] in a tab. If the same [key] is already open, that tab is shown instead.
  /// The returned future completes with whatever the screen passes to Navigator.pop, when the tab closes.
  Future<T?> open<T>(
    BuildContext context, {
    required String key,
    required String title,
    required IconData icon,
    required WidgetBuilder builder,
  }) {
    for (final t in tabs) {
      if (t.key == key) {
        show(t);
        return Future<T?>.value(null);
      }
    }
    if (tabs.length >= maxTabs) {
      toast(context, 'Too many tabs are open ($maxTabs). Close one first.');
      return Future<T?>.value(null);
    }
    final tab = WorkTab(_next++, key, title, icon);
    final route = MaterialPageRoute<Object?>(builder: builder);
    tab.root = route;
    route.popped.then((v) => _finish(tab, v));
    tabs.add(tab);
    activeId = tab.id;
    notifyListeners();
    return tab.done.future.then((v) => v is T ? v : null);
  }

  void show(WorkTab t) {
    if (activeId == t.id) return;
    activeId = t.id;
    notifyListeners();
  }

  void showMain() {
    if (activeId == 0) return;
    activeId = 0;
    notifyListeners();
  }

  /// Same as pressing Back inside the tab, so an editor with unsaved changes still asks first.
  Future<void> requestClose(WorkTab t) async {
    show(t);
    await Future<void>.delayed(const Duration(milliseconds: 60));
    await t.nav.currentState?.maybePop();
  }

  void _finish(WorkTab t, Object? result) {
    if (!tabs.remove(t)) return;
    if (activeId == t.id) activeId = 0;
    if (!t.done.isCompleted) t.done.complete(result);
    notifyListeners();
  }

  /// Used when the person logs out: drops every tab without asking.
  void clear() {
    final old = List<WorkTab>.of(tabs);
    tabs.clear();
    activeId = 0;
    for (final t in old) {
      if (!t.done.isCompleted) t.done.complete(null);
    }
  }
}
