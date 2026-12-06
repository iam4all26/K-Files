import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import 'api.dart';

enum UpStatus { pending, uploading, paused, done, failed, cancelled }

class UploadTask {
  final int id;
  final String dir;
  final String name;
  final String path;
  final int size;
  final String uid;
  final bool overwrite; // replace a file that has the same name
  int sent = 0;
  double speed = 0; // bytes per second
  UpStatus status = UpStatus.pending;
  String? error;
  bool pauseRequested = false;
  bool cancelRequested = false;
  CancelToken? token;

  UploadTask({required this.id, required this.dir, required this.name, required this.path, required this.size, required this.uid, this.overwrite = false});

  double get fraction => size <= 0 ? (status == UpStatus.done ? 1.0 : 0.0) : (sent / size).clamp(0.0, 1.0).toDouble();
  bool get active => status == UpStatus.pending || status == UpStatus.uploading || status == UpStatus.paused;
}

/// Keeps the upload queue for the whole app. Uploads run while the app is open.
class UploadManager extends ChangeNotifier {
  UploadManager._();
  static final UploadManager I = UploadManager._();

  final List<UploadTask> tasks = [];
  int maxParallel = 2;
  int doneTick = 0;
  String lastDoneDir = '.';
  int _nextId = 1;

  int get running => tasks.where((t) => t.status == UpStatus.uploading).length;
  int get activeCount => tasks.where((t) => t.active).length;
  int get doneCount => tasks.where((t) => t.status == UpStatus.done).length;
  int get pendingCount => tasks.where((t) => t.status == UpStatus.pending || t.status == UpStatus.paused).length;
  int get uploadingCount => tasks.where((t) => t.status == UpStatus.uploading).length;
  int get failedCount => tasks.where((t) => t.status == UpStatus.failed || t.status == UpStatus.cancelled).length;

  String _uid() {
    final r = Random.secure();
    return List.generate(24, (_) => r.nextInt(16).toRadixString(16)).join();
  }

  void enqueue(String dir, List<({String path, String name, int size})> files, {bool overwrite = false}) {
    for (final f in files) {
      tasks.add(UploadTask(id: _nextId++, dir: dir, name: f.name, path: f.path, size: f.size, uid: _uid(), overwrite: overwrite));
    }
    notifyListeners();
    _pump();
  }

  void pause(UploadTask t) {
    if (t.status == UpStatus.uploading) {
      t.pauseRequested = true;
    } else if (t.status == UpStatus.pending) {
      t.status = UpStatus.paused;
    }
    notifyListeners();
  }

  void resume(UploadTask t) {
    if (t.status == UpStatus.paused) {
      t.pauseRequested = false;
      t.status = UpStatus.pending;
      notifyListeners();
      _pump();
    }
  }

  void cancel(UploadTask t) {
    if (t.status == UpStatus.uploading) {
      t.cancelRequested = true;
      t.token?.cancel('cancelled');
    } else if (t.active) {
      t.status = UpStatus.cancelled;
    }
    notifyListeners();
  }

  void retry(UploadTask t) {
    if (t.status == UpStatus.failed || t.status == UpStatus.cancelled) {
      t.error = null;
      t.cancelRequested = false;
      t.pauseRequested = false;
      t.status = UpStatus.pending;
      notifyListeners();
      _pump();
    }
  }

  void clearFinished() {
    tasks.removeWhere((t) => !t.active);
    notifyListeners();
  }

  void _pump() {
    for (final t in tasks) {
      if (running >= maxParallel) break;
      if (t.status == UpStatus.pending) {
        t.status = UpStatus.uploading;
        _run(t);
      }
    }
    notifyListeners();
  }

  Future<void> _run(UploadTask t) async {
    t.token = CancelToken();
    RandomAccessFile? raf;
    try {
      final file = File(t.path);
      if (!await file.exists()) throw ApiException('The file is no longer available on this phone.');
      raf = await file.open();
      final chunk = ApiClient.I.chunkSize;
      var offset = t.sent;
      while (true) {
        if (t.cancelRequested) {
          t.status = UpStatus.cancelled;
          break;
        }
        if (t.pauseRequested) {
          t.status = UpStatus.paused;
          t.pauseRequested = false;
          t.speed = 0;
          break;
        }
        await raf.setPosition(offset);
        final want = min(chunk, t.size - offset);
        final Uint8List bytes = want > 0 ? await raf.read(want) : Uint8List(0);
        final last = offset + bytes.length >= t.size;
        final t0 = DateTime.now();
        await ApiClient.I.uploadChunk(
          dir: t.dir,
          name: t.name,
          uid: t.uid,
          offset: offset,
          total: t.size,
          last: last,
          bytes: bytes,
          overwrite: t.overwrite,
          cancel: t.token,
        );
        final secs = max(0.05, DateTime.now().difference(t0).inMilliseconds / 1000.0);
        final inst = bytes.length / secs;
        t.speed = t.speed == 0 ? inst : (t.speed * 0.6 + inst * 0.4);
        offset += bytes.length;
        t.sent = offset;
        notifyListeners();
        if (last) {
          t.status = UpStatus.done;
          t.speed = 0;
          lastDoneDir = t.dir;
          doneTick++;
          break;
        }
      }
    } on DioException catch (e) {
      if (CancelToken.isCancel(e)) {
        t.status = UpStatus.cancelled;
      } else {
        t.status = UpStatus.failed;
        t.error = 'Network error.';
      }
    } on ApiException catch (e) {
      t.status = UpStatus.failed;
      t.error = e.message;
    } catch (e) {
      t.status = UpStatus.failed;
      t.error = '$e';
    } finally {
      await raf?.close();
      t.speed = 0;
      notifyListeners();
      _pump();
    }
  }
}
