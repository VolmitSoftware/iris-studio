/// The objects of a pack whose leaves somebody wants to fix, and what comes of it before
/// anything is saved.
library;

import 'dart:typed_data';

import 'leaf_fix.dart';
import 'pack.dart';
import 'problem.dart';
import 'resources.dart' show loadKey;
import 'sketches.dart';

class LeafObject {
  final String path;
  final Uint8List before;
  LeafFix? fix;
  String problem = '';

  /// Left out by hand.
  bool out = false;
  LeafObject(this.path, this.before);

  bool get isRead => fix != null || problem.isNotEmpty;
  bool get needed => fix?.needed ?? false;
}

class LeafFixes {
  static const int _lanes = 4;

  /// Many small objects would draw the list anew all the time.
  static const Duration _pause = Duration(milliseconds: 80);

  final Sketches sketches;
  final void Function() changed;
  final Map<String, LeafObject> _objects = <String, LeafObject>{};
  int reach = leafReach;

  /// Counts the runs. One that another took the place of has no say any more.
  int _run = 0;
  final Set<SketchJob<LeafFix>> _jobs = <SketchJob<LeafFix>>{};
  Pack _pack;
  LeafFixes(Pack pack, List<String> paths, this.sketches, this.changed) : _pack = pack {
    for (final String path in paths) {
      if (pack.files[path] case final Uint8List file?) _objects[path] = LeafObject(path, file);
    }
  }

  LeafObject? operator [](String path) => _objects[path];
  int get length => _objects.length;
  int get read => _objects.values.where((LeafObject each) => each.isRead).length;
  bool get done => _objects.values.every((LeafObject each) => each.isRead);

  /// Those that were looked at: the ones that change, then the ones with a problem that stays,
  /// then the others.
  List<LeafObject> get listed {
    final List<List<LeafObject>> ranks = <List<LeafObject>>[<LeafObject>[], <LeafObject>[], <LeafObject>[]];
    for (final LeafObject each in _objects.values) {
      if (each.isRead) ranks[each.needed ? 0 : (each.fix?.unreached ?? 1) > 0 ? 1 : 2].add(each);
    }
    return ranks.expand((List<LeafObject> rank) => rank).toList();
  }

  Iterable<LeafObject> get _chosen => _objects.values.where((LeafObject each) => each.needed && !each.out);

  /// What happens to all objects that change.
  LeafFix get sum {
    final List<int> counts = LeafFix(Uint8List(0)).counts;
    for (final LeafObject each in _chosen) {
      for (final (int i, int count) in each.fix!.counts.indexed) {
        counts[i] += count;
      }
    }
    return LeafFix.of(Uint8List(0), counts);
  }

  Map<String, Uint8List?> get edit => <String, Uint8List?>{for (final LeafObject each in _chosen) each.path: each.fix!.object};

  /// Looks at all objects, and with another [reach] once more.
  Future<void> start({int? reach}) {
    if (reach != null && reach != this.reach) {
      this.reach = reach;
      for (final LeafObject each in _objects.values) {
        each
          ..fix = null
          ..problem = '';
      }
    }
    return _look();
  }

  /// Looks again at the objects that are different in [pack].
  Future<void> follow(Pack pack) async {
    if (identical(pack, _pack)) return;
    _pack = pack;
    final List<LeafObject> old = _objects.values.where((LeafObject each) => !identical(pack.files[each.path], each.before)).toList();
    if (old.isEmpty) return;
    for (final LeafObject each in old) {
      final Uint8List? file = pack.files[each.path];
      if (file == null) {
        _objects.remove(each.path);
      } else {
        _objects[each.path] = LeafObject(each.path, file)..out = each.out;
      }
    }
    await _look();
  }

  void stop() {
    _run++;
    for (final SketchJob<LeafFix> job in _jobs.toList()) {
      job.cancel();
    }
    _jobs.clear();
  }

  Future<void> _look() async {
    stop();
    final int run = _run;
    final List<LeafObject> left = _objects.values.where((LeafObject each) => !each.isRead).toList().reversed.toList();
    final Stopwatch shown = Stopwatch()..start();
    Future<void> lane() async {
      while (left.isNotEmpty && run == _run) {
        final LeafObject object = left.removeLast();
        final SketchJob<LeafFix> job = sketches.leaves(loadKey(object.path), object.before, reach);
        _jobs.add(job);
        try {
          final LeafFix fix = await job.result;
          if (run == _run) object.fix = fix;
        } catch (error) {
          if (run == _run) object.problem = problemText(error);
        } finally {
          _jobs.remove(job);
        }
        if (run != _run || shown.elapsed < _pause) continue;
        shown.reset();
        changed();
      }
    }

    await Future.wait(<Future<void>>[for (int i = 0; i < _lanes; i++) lane()]);
    if (run == _run) changed();
  }
}
