import 'package:flutter/material.dart';

import '../core/filetypes.dart';
import '../core/models.dart';
import 'theme.dart';

class _Badge {
  final String label;
  final Color color;
  final Color fg;
  const _Badge(this.label, this.color, [this.fg = Colors.white]);
}

const Map<String, _Badge> _badges = {
  'php': _Badge('PHP', Color(0xFF7C4DFF)),
  'phtml': _Badge('PHP', Color(0xFF7C4DFF)),
  'html': _Badge('HTML', Color(0xFFFF9800)),
  'htm': _Badge('HTML', Color(0xFFFF9800)),
  'css': _Badge('CSS', Color(0xFF1E88E5)),
  'js': _Badge('JS', Color(0xFFFFC107), Colors.black87),
  'json': _Badge('JSON', Color(0xFF607D8B)),
  'pdf': _Badge('PDF', Color(0xFFE53935)),
  'sql': _Badge('SQL', Color(0xFF00897B)),
  'xml': _Badge('XML', Color(0xFF8D6E63)),
  'txt': _Badge('TXT', Color(0xFF78909C)),
  'md': _Badge('MD', Color(0xFF78909C)),
  'log': _Badge('LOG', Color(0xFF78909C)),
  'csv': _Badge('CSV', Color(0xFF43A047)),
  'zip': _Badge('ZIP', Color(0xFF6D4C41)),
  'gz': _Badge('GZ', Color(0xFF6D4C41)),
  'tar': _Badge('TAR', Color(0xFF6D4C41)),
  'rar': _Badge('RAR', Color(0xFF6D4C41)),
  '7z': _Badge('7Z', Color(0xFF6D4C41)),
  'mp4': _Badge('MP4', Color(0xFFD81B60)),
  'mp3': _Badge('MP3', Color(0xFF8E24AA)),
};

class FileBadge extends StatelessWidget {
  final FileEntry entry;
  final double size;
  const FileBadge(this.entry, {super.key, this.size = 40});

  @override
  Widget build(BuildContext context) {
    if (entry.isDir) {
      return SizedBox(
        width: size,
        height: size,
        child: Icon(entry.link ? Icons.drive_file_move : Icons.folder, color: kYellow, size: size * 0.95),
      );
    }
    if (isImageEntry(entry)) {
      return Container(
        width: size,
        height: size,
        decoration: BoxDecoration(color: const Color(0xFFE3F2FD), borderRadius: BorderRadius.circular(8)),
        child: Icon(Icons.image_outlined, color: const Color(0xFF1E88E5), size: size * 0.6),
      );
    }
    final b = _badges[entry.ext.toLowerCase()];
    if (b == null) {
      return Container(
        width: size,
        height: size,
        decoration: BoxDecoration(color: const Color(0xFFF1F1F4), borderRadius: BorderRadius.circular(8)),
        child: Icon(Icons.insert_drive_file_outlined, color: Colors.black45, size: size * 0.55),
      );
    }
    return Container(
      width: size,
      height: size * 0.72,
      margin: EdgeInsets.symmetric(vertical: size * 0.14),
      alignment: Alignment.center,
      decoration: BoxDecoration(color: b.color, borderRadius: BorderRadius.circular(6)),
      child: Text(b.label,
          style: TextStyle(color: b.fg, fontSize: size * 0.28, fontWeight: FontWeight.w800)),
    );
  }
}

class ComingSoonCard extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  const ComingSoonCard({super.key, required this.icon, required this.title, required this.subtitle});

  @override
  Widget build(BuildContext context) {
    return Card(
      elevation: 0,
      color: const Color(0xFFF7F5FF),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      child: ListTile(
        leading: CircleAvatar(backgroundColor: kPurpleSoft, child: Icon(icon, color: kPurple)),
        title: Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
        subtitle: Text(subtitle),
        trailing: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          decoration: BoxDecoration(color: kYellow.withOpacity(0.25), borderRadius: BorderRadius.circular(20)),
          child: const Text('Coming soon', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700)),
        ),
      ),
    );
  }
}
