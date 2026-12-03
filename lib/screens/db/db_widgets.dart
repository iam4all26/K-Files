import 'dart:math' as math;

import 'package:flutter/material.dart';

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
    return w;
  }

  @override
  Widget build(BuildContext context) {
    final ws = _widths();
    final selW = selected != null ? 48.0 : 0.0;
    final total = ws.fold<double>(selW, (a, b) => a + b);
    return LayoutBuilder(builder: (ctx, box) {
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
                              Expanded(child: Text(columns[c], maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13))),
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
                    return InkWell(
                      onTap: onTapRow == null ? null : () => onTapRow!(r),
                      child: Container(
                        height: 40,
                        decoration: BoxDecoration(
                          color: isSel ? context.soft : (r.isEven ? null : context.soft2),
                          border: Border(bottom: BorderSide(color: Theme.of(context).dividerColor.withOpacity(0.4))),
                        ),
                        child: Row(
                          children: [
                            if (selected != null)
                              SizedBox(width: selW, child: Checkbox(value: isSel, onChanged: onTapRow == null ? null : (_) => onTapRow!(r))),
                            for (var c = 0; c < columns.length; c++)
                              SizedBox(
                                width: ws[c],
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(horizontal: 8),
                                  child: Builder(builder: (_) {
                                    final v = c < rows[r].length ? rows[r][c] : null;
                                    return Text(
                                      DataGrid.cellText(v),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(fontSize: 13, fontStyle: v == null ? FontStyle.italic : null, color: v == null ? context.muted : null),
                                    );
                                  }),
                                ),
                              ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      );
    });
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
            Text(message, textAlign: TextAlign.center),
            const SizedBox(height: 12),
            FilledButton(onPressed: onRetry, child: const Text('Try again')),
          ],
        ),
      ),
    );
  }
}

String errText(Object e) => e.toString();
