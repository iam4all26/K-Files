import 'models.dart';

const _imageExts = {'png', 'jpg', 'jpeg', 'gif', 'webp', 'bmp', 'ico', 'avif'};
const _textExts = {
  'php', 'phtml', 'html', 'htm', 'css', 'js', 'mjs', 'json', 'xml', 'txt', 'md', 'log', 'sql',
  'ini', 'env', 'htaccess', 'yml', 'yaml', 'csv', 'svg', 'sh', 'py', 'dart', 'ts', 'tsx', 'jsx',
  'vue', 'conf', 'cfg', 'toml', 'gitignore', 'tpl', 'twig', 'rss', 'htpasswd',
};
const _textNames = {'license', 'readme', 'makefile', 'dockerfile', 'error_log'};

bool isImageEntry(FileEntry e) => !e.isDir && _imageExts.contains(e.ext.toLowerCase());

const _videoExts = {'mp4', 'm4v', 'mkv', 'webm', '3gp', 'mov', 'ts'};
const _audioExts = {'mp3', 'm4a', 'aac', 'wav', 'ogg', 'oga', 'flac', 'opus', 'amr'};

bool isVideoEntry(FileEntry e) => !e.isDir && _videoExts.contains(e.ext.toLowerCase());
bool isAudioEntry(FileEntry e) => !e.isDir && _audioExts.contains(e.ext.toLowerCase());

bool isTextEntry(FileEntry e) {
  if (e.isDir) return false;
  final x = e.ext.toLowerCase();
  if (_textExts.contains(x)) return true;
  if (x.isEmpty) {
    final n = e.name.toLowerCase();
    return n.startsWith('.') || _textNames.contains(n);
  }
  return e.kind == 'code' || e.kind == 'text';
}
