/// Picks the separator that appears most in the first lines: comma, semicolon, tab or pipe.
String detectDelimiter(String text) {
  final sample = text.length > 4000 ? text.substring(0, 4000) : text;
  final lines = sample.split('\n').take(5).join('\n');
  var best = ',';
  var bestCount = -1;
  for (final d in const [',', ';', '\t', '|']) {
    final c = d.allMatches(lines).length;
    if (c > bestCount) {
      best = d;
      bestCount = c;
    }
  }
  return best;
}

/// Reads CSV text with quotes ("a,b" and doubled "" inside), any of \n, \r\n line endings.
List<List<String>> parseCsv(String text, {String? delimiter, int maxRows = 5000}) {
  final d = delimiter ?? detectDelimiter(text);
  final rows = <List<String>>[];
  var row = <String>[];
  final cell = StringBuffer();
  var inQuotes = false;
  final n = text.length;
  var i = 0;
  while (i < n) {
    final ch = text[i];
    if (inQuotes) {
      if (ch == '"') {
        if (i + 1 < n && text[i + 1] == '"') {
          cell.write('"');
          i++;
        } else {
          inQuotes = false;
        }
      } else {
        cell.write(ch);
      }
    } else if (ch == '"' && cell.isEmpty) {
      inQuotes = true;
    } else if (ch == d) {
      row.add(cell.toString());
      cell.clear();
    } else if (ch == '\n' || ch == '\r') {
      if (ch == '\r' && i + 1 < n && text[i + 1] == '\n') i++;
      row.add(cell.toString());
      cell.clear();
      if (row.length > 1 || row.first.isNotEmpty) rows.add(row);
      row = <String>[];
      if (rows.length >= maxRows) return rows;
    } else {
      cell.write(ch);
    }
    i++;
  }
  if (cell.isNotEmpty || row.isNotEmpty) {
    row.add(cell.toString());
    rows.add(row);
  }
  return rows;
}
