import 'dart:async';

/// Largest power-of-two `inSampleSize` that still leaves the image's shorter
/// side at least [target] pixels after Android's subsampled decode.
///
/// Decoding a 6144x8160 photo at sample size 1 allocates ~100 MB; sampling at
/// decode time keeps thumbnail generation to a few MB per image.
int thumbnailSampleSize(int width, int height, int target) {
  if (width <= 0 || height <= 0 || target <= 0) return 1;
  final shortSide = width < height ? width : height;
  var sample = 1;
  while (shortSide ~/ (sample * 2) >= target) {
    sample *= 2;
  }
  return sample;
}

/// Runs keyed async jobs at most [maxConcurrent] at a time.
///
/// * Same key while pending or running: the existing future is shared, so a
///   tile rebuilt mid-scroll doesn't start a second decode of the same photo.
/// * `urgent` jobs (something on screen) go to the front of the queue, ahead
///   of background work; re-requesting a queued key as urgent promotes it.
/// * Once a job settles its key is forgotten, so a retry after failure
///   starts fresh.
class TaskQueue<T> {
  TaskQueue({required this.maxConcurrent}) : assert(maxConcurrent > 0);

  final int maxConcurrent;
  int _running = 0;
  final List<_QueuedTask<T>> _pending = [];
  final Map<String, _QueuedTask<T>> _byKey = {};

  Future<T> run(String key, Future<T> Function() job, {bool urgent = false}) {
    final existing = _byKey[key];
    if (existing != null) {
      if (urgent && _pending.remove(existing)) _pending.insert(0, existing);
      return existing.completer.future;
    }
    final task = _QueuedTask<T>(key, job);
    _byKey[key] = task;
    if (urgent) {
      _pending.insert(0, task);
    } else {
      _pending.add(task);
    }
    _pump();
    return task.completer.future;
  }

  void _pump() {
    while (_running < maxConcurrent && _pending.isNotEmpty) {
      final task = _pending.removeAt(0);
      _running++;
      // * _QueuedTask.start never throws; errors go to its completer.
      task.start().whenComplete(() {
        _running--;
        _byKey.remove(task.key);
        _pump();
      });
    }
  }
}

class _QueuedTask<T> {
  _QueuedTask(this.key, this.job);

  final String key;
  final Future<T> Function() job;
  final Completer<T> completer = Completer<T>();

  Future<void> start() async {
    try {
      completer.complete(await job());
    } catch (error, stack) {
      completer.completeError(error, stack);
    }
  }
}
