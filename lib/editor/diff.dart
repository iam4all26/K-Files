import 'dart:math' as math;
import 'dart:typed_data';

enum DiffKind { same, add, del }

class DiffLine {
  final DiffKind kind;
  final String text;
  final int? oldNo;
  final int? newNo;
  const DiffLine(this.kind, this.text, this.oldNo, this.newNo);
}

/// Line by line comparison. Returns null when the two versions differ too much to compare quickly on a phone.
List<DiffLine>? diffLines(List<String> a, List<String> b) {
  var start = 0;
  while (start < a.length && start < b.length && a[start] == b[start]) {
    start++;
  }
  var endA = a.length;
  var endB = b.length;
  while (endA > start && endB > start && a[endA - 1] == b[endB - 1]) {
    endA--;
    endB--;
  }
  final n = endA - start;
  final m = endB - start;
  if (n * m > 9000000) return null;

  final out = <DiffLine>[];
  for (var i = 0; i < start; i++) {
    out.add(DiffLine(DiffKind.same, a[i], i + 1, i + 1));
  }

  final w = m + 1;
  final t = Int32List((n + 1) * w);
  for (var i = n - 1; i >= 0; i--) {
    for (var j = m - 1; j >= 0; j--) {
      t[i * w + j] = a[start + i] == b[start + j] ? t[(i + 1) * w + j + 1] + 1 : math.max(t[(i + 1) * w + j], t[i * w + j + 1]);
    }
  }
  var i = 0;
  var j = 0;
  while (i < n && j < m) {
    if (a[start + i] == b[start + j]) {
      out.add(DiffLine(DiffKind.same, a[start + i], start + i + 1, start + j + 1));
      i++;
      j++;
    } else if (t[(i + 1) * w + j] >= t[i * w + j + 1]) {
      out.add(DiffLine(DiffKind.del, a[start + i], start + i + 1, null));
      i++;
    } else {
      out.add(DiffLine(DiffKind.add, b[start + j], null, start + j + 1));
      j++;
    }
  }
  while (i < n) {
    out.add(DiffLine(DiffKind.del, a[start + i], start + i + 1, null));
    i++;
  }
  while (j < m) {
    out.add(DiffLine(DiffKind.add, b[start + j], null, start + j + 1));
    j++;
  }
  for (var k = endA; k < a.length; k++) {
    out.add(DiffLine(DiffKind.same, a[k], k + 1, endB + (k - endA) + 1));
  }
  return out;
}
