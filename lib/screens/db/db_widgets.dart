import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../ui/kit.dart';
import '../../ui/theme.dart';

class DataGrid extends StatelessWidget {
  final List<String> columns;
  final List<List<dynamic>> rows;
  final Set<String> keyColumns;
  final int? sortIndex;
  final bool sortAsc;
  final ValueChanged<int>? onSort;
  final Set<int>? selected;
  final ValueChanged<int>? onTapRow;
  final void Function(int row, int col)? onDoubleTapCell;
  final void Function(int row, int col)? onLongPressCell;

  // A cell being edited in place (a text box replaces the cell).
  final int? editRow;
  final int? editCol;
  final TextEditingController? editController;
  final FocusNode? editFocus;
  final bool editEnabled;
  final VoidCallback? onEditSubmit;

  const DataGrid({
    super.key,
    required this.columns,
    required this.rows,
    this.keyColumns = const {},
    this.sortIndex,
    this.sortAsc = true,
    this.onSort,
    this.selected,
    this.onTapRow,
    this.onDoubleTapCell,
    this.onLongPressCell,
    this.editRow,
    this.editCol,
    this.editController,
    this.editFocus,
    this.editEnabled = true,
    this.onEditSubmit,
  });

  static String cellText(dynamic v) => v == null ? 'NULL' : '$v';

  List<double> _widths() {
    final w = <double>[];
    for (var c = 0; c < columns.length; c++) {
      var m = columns[c].length + 3;
      for (var r = 0; r < rows.length && r < 40; r++) {
        final v = c < rows[r].length ? cellText(rows[r][c]) : '';
        if (v.length > m) m = v.length;
      }
      w.add((m * 8.0 + 28).clamp(90.0, 280.0).toDouble());
    }
    final ec = editCol;
    if (ec != null && ec < w.length) w[ec] = math.max(w[ec], 190.0);
    return w;
  }

  Widget _cell(BuildContext context, int r, int c, double width) {
    final v = c < rows[r].length ? rows[r][c] : null;
    final editing = editRow == r && editCol == c && editController != null;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTapRow == null ? null : () => onTapRow!(r),
      onDoubleTap: onDoubleTapCell == null ? null : () => onDoubleTapCell!(r, c),
      onLongPress: onLongPressCell == null ? null : () => onLongPressCell!(r, c),
      child: SizedBox(
        width: width,
        height: 40,
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: editing ? 3 : 8, vertical: editing ? 3 : 0),
          child: editing
              ? TextField(
                  controller: editController,
                  focusNode: editFocus,
                  enabled: editEnabled,
                  autofocus: true,
                  maxLines: 1,
                  textInputAction: TextInputAction.done,
                  onSubmitted: (_) => onEditSubmit?.call(),
                  style: const TextStyle(fontSize: 13),
                  decoration: InputDecoration(
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                    hintText: editEnabled ? null : 'NULL',
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(6), borderSide: BorderSide(color: context.accent, width: 1.5)),
                    enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(6), borderSide: BorderSide(color: context.accent, width: 1.5)),
                  ),
                )
              : Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    DataGrid.cellText(v),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 13, fontStyle: v == null ? FontStyle.italic : null, color: v == null ? context.muted : null),
                  ),
                ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final ws = _widths();
    final selW = selected != null ? 48.0 : 0.0;
    final total = ws.fold<double>(selW, (a, b) => a + b);
    return Container(
      margin: const EdgeInsets.fromLTRB(10, 6, 10, 6),
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(color: context.panel, borderRadius: BorderRadius.circular(16), border: Border.all(color: context.line)),
      child: LayoutBuilder(builder: (ctx, box) {
      final width = math.max(total, box.maxWidth);
      return SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: SizedBox(
          width: width,
          child: Column(
            children: [
              Container(
                height: 42,
                color: context.soft,
                child: Row(
                  children: [
                    if (selected != null) SizedBox(width: selW),
                    for (var c = 0; c < columns.length; c++)
                      SizedBox(
                        width: ws[c],
                        child: InkWell(
                          onTap: onSort == null ? null : () => onSort!(c),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 8),
                            child: Row(children: [
                              if (keyColumns.contains(columns[c])) const Padding(padding: EdgeInsets.only(right: 4), child: Icon(Icons.vpn_key, size: 13, color: kYellow)),
                              Expanded(child: Text(columns[c], maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13, color: context.accent))),
                              if (sortIndex == c) Icon(sortAsc ? Icons.arrow_upward : Icons.arrow_downward, size: 14),
                            ]),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              Expanded(
                child: ListView.builder(
                  itemCount: rows.length,
                  itemBuilder: (_, r) {
                    final isSel = selected?.contains(r) ?? false;
                    final isEditRow = editRow == r;
                    return Container(
                      height: 40,
                      decoration: BoxDecoration(
                        color: isEditRow ? context.soft : (isSel ? context.soft : (r.isEven ? null : context.soft2)),
                        border: Border(bottom: BorderSide(color: context.line)),
                      ),
                      child: Row(
                        children: [
                          if (selected != null)
                            SizedBox(width: selW, child: Checkbox(value: isSel, onChanged: onTapRow == null ? null : (_) => onTapRow!(r))),
                          for (var c = 0; c < columns.length; c++) _cell(context, r, c, ws[c]),
                        ],
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      );
    }),
    );
  }
}

class ErrorPanel extends StatelessWidget {
  final String message;
  final VoidCallback onRetry;
  const ErrorPanel({super.key, required this.message, required this.onRetry});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(width: 64, height: 64, decoration: BoxDecoration(color: const Color(0x26EF4444), shape: BoxShape.circle), child: const Icon(Icons.error_outline, color: Color(0xFFEF4444), size: 34)),
            const SizedBox(height: 14),
            SelectableText(message, textAlign: TextAlign.center),
            const SizedBox(height: 16),
            SizedBox(width: 200, child: GradientButton(label: 'Try again', icon: Icons.refresh, onPressed: onRetry)),
          ],
        ),
      ),
    );
  }
}

String errText(Object e) => e.toString();
