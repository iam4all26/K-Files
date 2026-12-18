import 'package:flutter/material.dart';

import '../core/models.dart';
import 'theme.dart';

/// File type icons come from the Material Icon Theme set (MIT licence), see assets/icons.
const Map<String, String> _iconFor = {
  'php': 'php', 'phtml': 'php',
  'html': 'html', 'htm': 'html',
  'css': 'css',
  'js': 'javascript', 'mjs': 'javascript',
  'ts': 'typescript', 'tsx': 'typescript',
  'json': 'json',
  'pdf': 'pdf',
  'zip': 'zip', 'gz': 'zip', 'tgz': 'zip', 'tar': 'zip', 'rar': 'zip', '7z': 'zip', 'bz2': 'zip',
  'png': 'image', 'jpg': 'image', 'jpeg': 'image', 'gif': 'image', 'webp': 'image', 'bmp': 'image', 'ico': 'image', 'avif': 'image',
  'svg': 'svg',
  'sql': 'database',
  'md': 'markdown',
  'xml': 'xml', 'rss': 'xml',
  'txt': 'document',
  'log': 'log',
  'csv': 'table', 'xls': 'table', 'xlsx': 'table',
  'doc': 'word', 'docx': 'word',
  'ppt': 'powerpoint', 'pptx': 'powerpoint',
  'sh': 'console',
  'env': 'tune',
  'ini': 'settings', 'conf': 'settings', 'cfg': 'settings', 'htaccess': 'settings', 'toml': 'settings',
  'yml': 'yaml', 'yaml': 'yaml',
  'mp4': 'video', 'mkv': 'video', 'avi': 'video', 'mov': 'video', 'webm': 'video',
  'mp3': 'audio', 'wav': 'audio', 'ogg': 'audio', 'm4a': 'audio',
  'pem': 'certificate', 'crt': 'certificate',
};

class FileBadge extends StatelessWidget {
  final FileEntry entry;
  final double size;
  final bool locked;
  const FileBadge(this.entry, {super.key, this.size = 40, this.locked = false});

  @override
  Widget build(BuildContext context) {
    if (entry.isDir) {
      return SizedBox(
        width: size,
        height: size,
        child: Stack(
          clipBehavior: Clip.none,
          alignment: Alignment.center,
          children: [
            Icon(entry.link ? Icons.drive_file_move : Icons.folder, color: kYellow, size: size * 0.95),
            if (locked)
              Positioned(
                right: -size * 0.04,
                bottom: size * 0.02,
                child: Container(
                  padding: EdgeInsets.all(size * 0.06),
                  decoration: const BoxDecoration(color: Color(0xFF5B21D6), shape: BoxShape.circle),
                  child: Icon(Icons.lock, size: size * 0.3, color: Colors.white),
                ),
              ),
          ],
        ),
      );
    }
    final name = _iconFor[entry.ext.toLowerCase()];
    if (name == null) {
      return SizedBox(
        width: size,
        height: size,
        child: Icon(Icons.insert_drive_file_outlined, color: context.muted, size: size * 0.8),
      );
    }
    return SizedBox(
      width: size,
      height: size,
      child: Image.asset('assets/icons/$name.png', width: size * 0.9, height: size * 0.9, filterQuality: FilterQuality.medium),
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
    return _ToolRow(
      icon: icon,
      title: title,
      subtitle: subtitle,
      trailing: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
        decoration: BoxDecoration(color: kYellow.withAlpha(70), borderRadius: BorderRadius.circular(99)),
        child: const Text('Coming soon', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800)),
      ),
    );
  }
}

class LiveToolCard extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  const LiveToolCard({super.key, required this.icon, required this.title, required this.subtitle, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return _ToolRow(icon: icon, title: title, subtitle: subtitle, onTap: onTap, trailing: Icon(Icons.chevron_right, color: context.muted));
  }
}

/// One rounded row: icon tile, title, small text and something on the right.
class _ToolRow extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback? onTap;
  final Widget trailing;
  const _ToolRow({required this.icon, required this.title, required this.subtitle, this.onTap, required this.trailing});

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: context.panel,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: context.line),
        boxShadow: [BoxShadow(color: const Color(0xFF6D28D9).withAlpha(context.isDark ? 0 : 16), blurRadius: 12, offset: const Offset(0, 4))],
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(20),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
            child: Row(children: [
              Container(width: 50, height: 50, decoration: BoxDecoration(color: context.soft, borderRadius: BorderRadius.circular(15)), child: Icon(icon, color: context.accent, size: 26)),
              const SizedBox(width: 14),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(title, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
                  const SizedBox(height: 2),
                  Text(subtitle, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(color: context.muted, fontSize: 12.5)),
                ]),
              ),
              const SizedBox(width: 8),
              trailing,
            ]),
          ),
        ),
      ),
    );
  }
}
