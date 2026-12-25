import 'dart:math' as math;

import 'atlas.dart' show Json;
import 'schema.dart';

const noiseTemplates = {
  'Continents': [
    {
      'style': {'style': 'IRIS', 'zoom': 5.5},
      'seed': 411,
    },
    {
      'style': {'style': 'PERLIN'},
      'opacity': .23,
      'seed': 897,
    },
  ],
  'Ridges': [
    {
      'style': {'style': 'SIMPLEX', 'zoom': 2},
      'seed': 351,
      'sinCentered': true,
      'exponent': 3,
    },
  ],
  'Valleys': [
    {
      'style': {'style': 'FRACTAL_FBM_SIMPLEX'},
      'seed': 513,
      'negative': true,
      'exponent': 1.7,
    },
  ],
  'Dunes': [
    {
      'style': {'style': 'SIMPLEX', 'zoom': .7},
      'seed': 147,
      'bezier': true,
      'sinCentered': true,
    },
  ],
  'Eroded cliffs': [
    {
      'style': {'style': 'CELLULAR_HEIGHT', 'zoom': 2},
      'seed': 39,
      'fracture': [
        {
          'seed': 86,
          'style': {'style': 'PERLIN'},
          'zoom': .6,
        },
      ],
    },
    {
      'style': {'style': 'SIMPLEX'},
      'seed': 202,
      'opacity': .17,
    },
  ],
};

class NoiseGraph {
  final Json doc;
  NoiseGraph(this.doc);
  static const root = 'composite';
  static List<dynamic> trail(List<int> indices) => [
    for (final (i, index) in indices.indexed) ...[
      i == 0 ? root : 'fracture',
      index,
    ],
  ];
  dynamic at(List<int> indices) {
    dynamic value = doc;
    for (final key in trail(indices)) {
      if (value is Map && key is String) {
        value = value[key];
      } else if (value is List &&
          key is int &&
          key >= 0 &&
          key < value.length) {
        value = value[key];
      } else {
        return null;
      }
    }
    return value;
  }

  Iterable<List<int>> nodes([List<int> parent = const []]) sync* {
    final holder = at(parent);
    if (holder is! Json) return;
    final entries = holder[parent.isEmpty ? root : 'fracture'];
    if (entries is! List) return;
    for (int i = 0; i < entries.length; i++) {
      final node = [...parent, i];
      yield node;
      yield* nodes(node);
    }
  }

  List _list(List<int> parent) {
    final owner = at(parent);
    if (owner is! Json) throw const FormatException('Select a layer to edit.');
    final value = owner.putIfAbsent(
      parent.isEmpty ? root : 'fracture',
      () => <dynamic>[],
    );
    if (value is! List) {
      throw const FormatException('Expected a noise layer list.');
    }
    return value;
  }

  List<int> add(List<int> parent, Json layer) {
    final entries = _list(parent);
    entries.add(Schemas.copy(layer));
    return [...parent, entries.length - 1];
  }

  /// A layer may feed the output directly or displace a different branch.
  /// Paths are expressed in the tree before the move.
  bool canConnect(List<int> node, List<int> parent) {
    final owner = at(parent);
    if (node.isEmpty || at(node) == null || owner is! Json) return false;
    final field = parent.isEmpty ? root : 'fracture';
    if (owner.containsKey(field) && owner[field] is! List) return false;
    final common = math.min(node.length, parent.length);
    for (int i = 0; i < common; i++) {
      if (node[i] != parent[i]) return true;
    }
    return parent.length < node.length - 1;
  }

  List<int> connect(List<int> node, List<int> parent) {
    if (!canConnect(node, parent)) {
      throw const FormatException('Choose a different branch or the output.');
    }
    final old = node.sublist(0, node.length - 1);
    final origin = _list(old);
    final target = _list(parent);
    final next = List<int>.of(parent);
    if (next.length > old.length &&
        old.indexed.every((e) => next[e.$1] == e.$2) &&
        next[old.length] > node.last) {
      next[old.length]--;
    }
    target.add(origin[node.last]);
    origin.removeAt(node.last);
    if (origin.isEmpty) at(old).remove(old.isEmpty ? root : 'fracture');
    return [...next, target.length - 1];
  }

  List<int> move(
    List<int> indices,
    int delta, {
    bool duplicate = false,
    bool remove = false,
  }) {
    final parent = indices.sublist(0, indices.length - 1);
    final list = _list(parent);
    final at = indices.last;
    final item = list[at];
    if (!duplicate) list.removeAt(at);
    if (remove) {
      if (list.isEmpty) {
        this.at(parent).remove(parent.isEmpty ? root : 'fracture');
        return parent;
      }
      return [...parent, math.min(list.length - 1, at)];
    }
    final next = (at + delta).clamp(0, list.length);
    list.insert(next, duplicate ? Schemas.copy(item) : item);
    return [...parent, next];
  }

  void replace(String template) {
    final list = noiseTemplates[template];
    if (list == null) throw FormatException('Unknown template $template');
    doc[root] = Schemas.copy(list);
  }
}
