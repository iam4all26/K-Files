import 'package:dio/dio.dart';
import 'package:flutter/material.dart';

import '../core/api.dart';

void toast(BuildContext context, String msg) {
  if (!context.mounted) return;
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(msg), behavior: SnackBarBehavior.floating));
}

Future<void> showError(BuildContext context, Object e) async {
  if (!context.mounted) return;
  if (e is ApiException && e.auth) return; // the app is already returning to the sign-in screen
  final msg = e is ApiException ? e.message : (e is DioException ? 'Network error. Please try again.' : '$e');
  await showDialog<void>(
    context: context,
    builder: (_) => AlertDialog(
      title: const Text('Something went wrong'),
      content: SingleChildScrollView(child: Text(msg)),
      actions: [TextButton(onPressed: () => Navigator.of(context, rootNavigator: true).pop(), child: const Text('OK'))],
    ),
  );
}

Future<String?> promptText(
  BuildContext context,
  String title, {
  String label = '',
  String initial = '',
  String action = 'OK',
  bool multiline = false,
  String? hint,
}) {
  final c = TextEditingController(text: initial);
  if (initial.isNotEmpty && !multiline) {
    final dot = initial.lastIndexOf('.');
    c.selection = TextSelection(baseOffset: 0, extentOffset: dot > 0 ? dot : initial.length);
  }
  return showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: TextField(
        controller: c,
        autofocus: true,
        minLines: multiline ? 6 : 1,
        maxLines: multiline ? 12 : 1,
        keyboardType: multiline ? TextInputType.multiline : TextInputType.text,
        decoration: InputDecoration(labelText: label.isEmpty ? null : label, hintText: hint),
        style: multiline ? const TextStyle(fontFamily: 'monospace', fontSize: 13) : null,
        onSubmitted: multiline ? null : (v) => Navigator.pop(ctx, v.trim()),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
        FilledButton(onPressed: () => Navigator.pop(ctx, c.text.trim()), child: Text(action)),
      ],
    ),
  );
}

Future<bool> confirmDialog(
  BuildContext context,
  String title,
  String message, {
  String action = 'OK',
  bool danger = false,
}) async {
  final r = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: Text(message),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
        FilledButton(
          style: danger ? FilledButton.styleFrom(backgroundColor: Colors.red.shade700) : null,
          onPressed: () => Navigator.pop(ctx, true),
          child: Text(action),
        ),
      ],
    ),
  );
  return r == true;
}

class ProgressCtl {
  final ValueNotifier<double?> value = ValueNotifier<double?>(null);
  final ValueNotifier<String> label = ValueNotifier<String>('');
  final CancelToken token = CancelToken();
  bool cancelled = false;

  void cancel() {
    cancelled = true;
    if (!token.isCancelled) token.cancel('cancelled');
  }

  void update(double? v, String l) {
    value.value = v == null ? null : v.clamp(0.0, 1.0).toDouble();
    label.value = l;
  }
}

/// Shows a modal progress dialog while [work] runs. Returns null when the user cancelled.
Future<T?> runWithProgress<T>(BuildContext context, String title, Future<T> Function(ProgressCtl c) work) async {
  final ctl = ProgressCtl();
  showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => PopScope(
      canPop: false,
      child: AlertDialog(
        title: Text(title),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ValueListenableBuilder<double?>(
              valueListenable: ctl.value,
              builder: (_, v, __) => LinearProgressIndicator(value: v, minHeight: 6),
            ),
            const SizedBox(height: 10),
            ValueListenableBuilder<String>(
              valueListenable: ctl.label,
              builder: (_, l, __) => Text(l, maxLines: 2, overflow: TextOverflow.ellipsis),
            ),
          ],
        ),
        actions: [TextButton(onPressed: ctl.cancel, child: const Text('Cancel'))],
      ),
    ),
  );
  T? result;
  Object? err;
  try {
    result = await work(ctl);
  } catch (e) {
    err = e;
  }
  if (context.mounted) Navigator.of(context, rootNavigator: true).pop();
  if (ctl.cancelled) return null;
  if (err != null) throw err;
  return result;
}
