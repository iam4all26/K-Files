import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:video_player/video_player.dart';

import '../core/api.dart';
import '../core/filetypes.dart';
import '../core/models.dart';

/// Plays video and audio straight from the server (supports seeking). Pops 'download' if the file cannot be played.
class MediaPlayerScreen extends StatefulWidget {
  final FileEntry entry;
  const MediaPlayerScreen({super.key, required this.entry});

  @override
  State<MediaPlayerScreen> createState() => _MediaPlayerScreenState();
}

class _MediaPlayerScreenState extends State<MediaPlayerScreen> {
  VideoPlayerController? _c;
  String? _error;
  double? _drag;
  double _speed = 1.0;
  bool _landscape = false;

  bool get _audio => isAudioEntry(widget.entry);

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    try {
      final headers = {'Cookie': await ApiClient.I.cookieHeader(), 'User-Agent': ApiClient.I.userAgent};
      final url = Uri.parse('${ApiClient.I.base}/download.php').replace(queryParameters: {'file': widget.entry.path});
      final c = VideoPlayerController.networkUrl(url, httpHeaders: headers);
      await c.initialize();
      c.addListener(() {
        if (mounted) setState(() {});
      });
      await c.play();
      if (!mounted) {
        await c.dispose();
        return;
      }
      setState(() => _c = c);
    } catch (e) {
      if (mounted) setState(() => _error = 'This file cannot be played inside the app.');
    }
  }

  @override
  void dispose() {
    _c?.dispose();
    SystemChrome.setPreferredOrientations(const []);
    super.dispose();
  }

  String _fmt(Duration d) {
    String two(int n) => n.toString().padLeft(2, '0');
    final h = d.inHours;
    final m = d.inMinutes.remainder(60);
    final s = d.inSeconds.remainder(60);
    return h > 0 ? '$h:${two(m)}:${two(s)}' : '${two(m)}:${two(s)}';
  }

  void _skip(int seconds) {
    final c = _c;
    if (c == null) return;
    final target = c.value.position + Duration(seconds: seconds);
    final max = c.value.duration;
    c.seekTo(target < Duration.zero ? Duration.zero : (target > max ? max : target));
  }

  void _toggleRotate() {
    setState(() => _landscape = !_landscape);
    SystemChrome.setPreferredOrientations(_landscape ? [DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight] : const []);
  }

  @override
  Widget build(BuildContext context) {
    final c = _c;
    final v = c?.value;
    final dur = v?.duration.inMilliseconds ?? 0;
    final pos = (_drag ?? (v?.position.inMilliseconds.toDouble() ?? 0)).clamp(0.0, dur > 0 ? dur.toDouble() : 1.0).toDouble();
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        title: Text(widget.entry.name, overflow: TextOverflow.ellipsis),
        actions: [
          PopupMenuButton<double>(
            tooltip: 'Speed',
            icon: const Icon(Icons.speed),
            onSelected: (s) {
              setState(() => _speed = s);
              c?.setPlaybackSpeed(s);
            },
            itemBuilder: (_) => [for (final s in const [0.5, 0.75, 1.0, 1.25, 1.5, 2.0]) PopupMenuItem(value: s, child: Text('${s}x${s == _speed ? '  (current)' : ''}'))],
          ),
          if (!_audio) IconButton(tooltip: 'Rotate', icon: const Icon(Icons.screen_rotation), onPressed: _toggleRotate),
        ],
      ),
      body: _error != null
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Text(_error!, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white)),
                  const SizedBox(height: 14),
                  FilledButton(onPressed: () => Navigator.pop(context, 'download'), child: const Text('Download instead')),
                ]),
              ),
            )
          : c == null
              ? const Center(child: CircularProgressIndicator())
              : Column(
                  children: [
                    Expanded(
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () => v!.isPlaying ? c.pause() : c.play(),
                        child: Center(
                          child: _audio || v!.size == Size.zero
                              ? Container(
                                  width: 160,
                                  height: 160,
                                  decoration: const BoxDecoration(shape: BoxShape.circle, color: Color(0xFF2B2250)),
                                  child: const Icon(Icons.music_note, size: 80, color: Color(0xFFB9A2FF)),
                                )
                              : AspectRatio(aspectRatio: v.aspectRatio, child: VideoPlayer(c)),
                        ),
                      ),
                    ),
                    SafeArea(
                      top: false,
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
                        child: Column(
                          children: [
                            Row(children: [
                              Text(_fmt(Duration(milliseconds: pos.toInt())), style: const TextStyle(color: Colors.white70, fontSize: 12)),
                              Expanded(
                                child: Slider(
                                  value: pos,
                                  max: dur > 0 ? dur.toDouble() : 1.0,
                                  onChanged: dur > 0 ? (x) => setState(() => _drag = x) : null,
                                  onChangeEnd: (x) {
                                    c.seekTo(Duration(milliseconds: x.toInt()));
                                    setState(() => _drag = null);
                                  },
                                ),
                              ),
                              Text(_fmt(v!.duration), style: const TextStyle(color: Colors.white70, fontSize: 12)),
                            ]),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                IconButton(iconSize: 34, color: Colors.white, icon: const Icon(Icons.replay_10), onPressed: () => _skip(-10)),
                                const SizedBox(width: 12),
                                IconButton(
                                  iconSize: 56,
                                  color: Colors.white,
                                  icon: Icon(v.isPlaying ? Icons.pause_circle_filled : Icons.play_circle_filled),
                                  onPressed: () => v.isPlaying ? c.pause() : c.play(),
                                ),
                                const SizedBox(width: 12),
                                IconButton(iconSize: 34, color: Colors.white, icon: const Icon(Icons.forward_10), onPressed: () => _skip(10)),
                              ],
                            ),
                            if (v.isBuffering) const Text('Buffering...', style: TextStyle(color: Colors.white54, fontSize: 12)),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
    );
  }
}
