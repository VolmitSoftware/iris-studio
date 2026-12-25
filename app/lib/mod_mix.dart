/// Gives a block of a mod a share of the places of another block, so that both can be told apart again.
library;

import 'dart:math' as math;

import 'atlas.dart' show Json;
import 'iris_values.dart' show IrisBlockData;
import 'mod_draft.dart';
import 'mod_facts.dart';
import 'mod_home.dart' show referencesIn;
import 'mod_json.dart';
import 'pack.dart';

/// Palettes of one file that hold a block.
class BlockSpot {
  final String file, block;
  final int palettes;

  /// Whether it is an object placement, which swaps blocks of its objects.
  final bool objects;
  const BlockSpot(this.file, this.block, this.palettes, {this.objects = false});
}

const int _heaviest = 1000, _longest = 64;

/// Iris picks from the blocks of a deposit without their weights, so there a share is a number of entries.
bool _unweighted(String file, List<String> trail) =>
    file.startsWith('snippet/deposit') || trail.any((String step) => step == 'deposits' || step == 'variants' && trail.contains('deposits'));

int _weight(Object? entry) => math.max(1, asNumber(asJson(entry)?['weight'])?.round() ?? IrisBlockData.weight);

/// A weight that was not there comes first, so that it goes again as soon as it is 1.
void _weigh(Json entry, int weight) {
  if (entry.containsKey('weight')) {
    weight == 1 && entry.keys.first == 'weight' ? entry.remove('weight') : entry['weight'] = weight;
  } else if (weight != 1) {
    final Json rest = <String, dynamic>{...entry};
    entry
      ..clear()
      ..['weight'] = weight
      ..addAll(rest);
  }
}

bool _isMix(Object? entry, String block) => paletteBlock(entry) == block && asJson(entry)?['backup'] is Json;

/// Walks every palette in [node] with the settings that lead to it.
void eachPalette(Object? node, void Function(Json owner, String field, List<String> trail) visit, [List<String> trail = const <String>[]]) {
  if (node is List) {
    for (final Object? each in node) {
      eachPalette(each, visit, trail);
    }
  } else if (node is Json) {
    for (final String field in paletteFields) {
      if (node[field] is List<Object?>) visit(node, field, trail);
    }
    node.forEach((String key, Object? each) => eachPalette(each, visit, <String>[...trail, key]));
  }
}

class ModMix {
  /// The block that comes in, and the values of its properties.
  final String block;
  final Map<String, List<String>> values;
  const ModMix(this.block, this.values);

  /// [host] as the entry of the new block, which gives way to [host] where the mod is missing.
  /// [original] is what tells later how much the palette was scaled.
  Json _entry(Json host, int original) {
    final Json data = <String, dynamic>{
      for (final MapEntry<String, dynamic> each in (asJson(host['data']) ?? const <String, dynamic>{}).entries)
        if (values[each.key]?.contains('${each.value}') ?? false) each.key: each.value,
    };
    final Json backup = asJson(copyOf(host))!;
    _weigh(backup, original);
    return <String, dynamic>{'block': block, if (data.isNotEmpty) 'data': data, 'backup': backup};
  }

  /// The smallest scale with the least error for [share] of hosts that weigh [weights].
  static int _scale(double share, List<int> weights, int most) {
    int best = 1;
    double least = double.infinity;
    for (int scale = 1; scale <= most; scale++) {
      double worst = 0;
      for (final int weight in weights) {
        worst = math.max(worst, ((share * weight * scale).round() / (weight * scale) - share).abs());
      }
      if (worst < least - 1e-9) {
        least = worst;
        best = scale;
      }
      if (worst < 1e-9) break;
    }
    return best;
  }

  void into(Json owner, String field, String host, double share, {required bool weighted}) {
    outOf(owner, field, (Object? entry) => _isMix(entry, block) && paletteBlock(asJson(entry)!['backup']) == host, weighted: weighted);
    if (share <= 0) return;
    final List<Object?> palette = owner[field] as List<Object?>;
    bool isHost(Object? entry) => entry is Json && entry['backup'] is! Json && paletteBlock(entry) == host;
    if (!palette.any(isHost)) return;
    owner[field] = weighted ? _byWeight(palette, isHost, share) : _byNumber(palette, isHost, share);
  }

  List<Object?> _byWeight(List<Object?> palette, bool Function(Object? entry) isHost, double share) {
    final int scale = share >= 1 ? 1 : _scale(share, palette.where(isHost).map(_weight).toList(), math.max(1, _heaviest ~/ palette.map(_weight).reduce(math.max)));
    final List<Object?> next = <Object?>[];
    for (int i = 0; i < palette.length; i++) {
      final Object? each = palette[i];
      final int whole = _weight(each) * scale, taken = isHost(each) ? (whole * share).round().clamp(0, whole) : 0;
      if (taken > 0) {
        final Object? beside = i + 1 < palette.length ? palette[i + 1] : null;
        final Object? earlier = asJson(beside)?['backup'];
        final Json added = _entry(each! as Json, _alike(earlier, each) ? _weight(earlier) : _weight(each));
        if (taken < whole) {
          _weigh(each as Json, whole - taken);
          next.add(each);
        }
        _weigh(added, taken);
        next.add(added);
      } else {
        if (each is Json) _weigh(each, whole);
        next.add(each);
      }
    }
    return next;
  }

  List<Object?> _byNumber(List<Object?> palette, bool Function(Object? entry) isHost, double share) {
    final int scale = share >= 1 ? 1 : _scale(share, <int>[1], math.max(1, _longest ~/ palette.length));
    final int taken = (scale * share).round();
    final Object? earlier = palette.where(_mixed).firstOrNull;
    final int original = earlier == null ? palette.length : _weight(asJson(earlier)!['backup']);
    return <Object?>[
      for (final Object? each in palette)
        for (int i = 0; i < scale; i++)
          if (isHost(each) && i >= scale - taken) _entry(<String, dynamic>{...each! as Json}..remove('weight'), original) else copyOf(each),
    ];
  }

  static bool _mixed(Object? entry) => asJson(entry)?['backup'] is Json;

  /// Takes the entries that [mine] picks out of a palette and gives their part back.
  static bool outOf(Json owner, String field, bool Function(Object? entry) mine, {required bool weighted}) {
    final List<Object?> palette = owner[field] as List<Object?>;
    if (!palette.any(mine)) return false;
    if (!weighted) {
      owner[field] = _fewer(palette, mine);
      return true;
    }
    int divisor = 0;
    for (int at = palette.length - 1; at >= 0; at--) {
      if (!mine(palette[at])) continue;
      final Json entry = palette[at]! as Json, backup = asJson(copyOf(entry['backup']))!;
      final int weight = _weight(entry), original = _weight(backup);
      Json? host = _hostOf(palette, at, backup);
      int all = weight + (host == null ? 0 : _weight(host));
      for (final int step in const <int>[-1, 1]) {
        for (int i = at + step; i >= 0 && i < palette.length && _besides(palette[i], entry); i += step) {
          all += _weight(palette[i]);
        }
      }
      if (host == null) {
        palette[at] = host = backup;
        _weigh(host, weight);
      } else {
        _weigh(host, _weight(host) + weight);
        palette.removeAt(at);
      }
      divisor = divisor.gcd(all % original == 0 ? all ~/ original : 1);
    }
    for (final Object? each in palette) {
      divisor = divisor.gcd(_weight(each));
    }
    if (divisor > 1) {
      for (final Object? each in palette) {
        if (each is Json) _weigh(each, _weight(each) ~/ divisor);
      }
    }
    return true;
  }

  /// The entries of a palette without weights, once each as soon as nothing is mixed into them.
  static List<Object?> _fewer(List<Object?> palette, bool Function(Object? entry) mine) {
    int original = palette.length;
    final List<Object?> next = <Object?>[
      for (final Object? each in palette)
        if (mine(each)) copyOf(asJson(each)!['backup']) else each,
    ];
    for (int i = 0; i < next.length; i++) {
      if (!mine(palette[i])) continue;
      original = _weight(next[i]);
      final Json? same = asJson(palette.where((Object? each) => !_mixed(each) && _alike(each, next[i])).firstOrNull);
      next[i] = same == null ? (asJson(next[i])!..remove('weight')) : copyOf(same);
    }
    if (next.any(_mixed) || next.length % original != 0) return next;
    final int times = next.length ~/ original;
    for (int i = 0; i < next.length; i++) {
      if (!sameJson(next[i], next[i - i % times])) return next;
    }
    return <Object?>[for (int i = 0; i < next.length; i += times) next[i]];
  }

  /// The entry that the one at [at] was cut from, which comes before it.
  static Json? _hostOf(List<Object?> palette, int at, Json backup) {
    for (int i = at - 1; i >= 0; i--) {
      if (_alike(palette[i], backup)) return palette[i]! as Json;
      if (!_besides(palette[i], palette[at])) return null;
    }
    return null;
  }

  /// Whether both were cut from one entry, which has every block only once.
  static bool _besides(Object? a, Object? b) =>
      _mixed(a) && paletteBlock(a) != paletteBlock(b) && _alike(asJson(a)!['backup'], asJson(b)!['backup']);

  /// Whether two entries are the same but for their weight.
  static bool _alike(Object? a, Object? b) {
    Json bare(Object? entry) => <String, dynamic>{...?asJson(entry)}..remove('weight');
    return a is Json && b is Json && sameJson(bare(a), bare(b));
  }

  /// Swaps [host] in the objects of a placement.
  void swap(Json placement, String host, double share) {
    unswap(placement, (Json rule) => _swaps(rule, host));
    if (share <= 0) return;
    listIn(placement, 'edit').add(<String, dynamic>{
      'find': <Json>[<String, dynamic>{'block': host}],
      'replace': <String, dynamic>{
        'palette': <Json>[
          <String, dynamic>{
            'block': block,
            'backup': <String, dynamic>{'block': host},
          },
        ],
      },
      if (share < 1) 'chance': (share * 1000).round() / 1000,
    });
  }

  bool _swaps(Json rule, String host) {
    final List<Object?> palette = asList(asJson(rule['replace'])?['palette']);
    return palette.length == 1 && _isMix(palette.single, block) && paletteBlock(asJson(palette.single)!['backup']) == host;
  }

  static bool unswap(Json placement, bool Function(Json rule) mine) =>
      placement['edit'] is List<Object?> && dropFrom(placement, 'edit', (Object? rule) => rule is Json && mine(rule));
}

/// The blocks of a pack and where they are.
class PackBlocks {
  final Pack pack;
  PackBlocks(this.pack);

  /// By block, the number of palettes and of object placements of each file.
  late final Map<String, Map<String, (int, int)>> _found = () {
    final Map<String, Map<String, (int, int)>> found = <String, Map<String, (int, int)>>{};
    void add(String block, String file, int palettes, int objects) {
      final Map<String, (int, int)> files = found[block] ??= <String, (int, int)>{};
      final (int, int) before = files[file] ?? (0, 0);
      files[file] = (before.$1 + palettes, before.$2 + objects);
    }

    for (final String file in pack.files.keys) {
      if (!file.endsWith('.json')) continue;
      final FileFacts facts = FileFacts.of(pack, file);
      facts.palettes.forEach((String block, int count) => add(block, file, count, 0));
      for (final Set<String> place in facts.placements) {
        for (final String block in <String>{for (final String key in place) ...FileFacts.inObject(pack, key)}) {
          add(block, file, 0, 1);
        }
      }
    }
    return found;
  }();

  late final Map<String, int> held = <String, int>{
    for (final MapEntry<String, Map<String, (int, int)>> each in _found.entries)
      each.key: each.value.values.fold<int>(0, (int sum, (int, int) count) => sum + count.$1 + count.$2),
  };

  List<BlockSpot> holding(String block, int Function(String file) order) {
    final Map<String, (int, int)> files = _found[fullId(block)] ?? const <String, (int, int)>{};
    final List<(int, String)> sorted = <(int, String)>[for (final String file in files.keys) (order(file), file)]
      ..sort(((int, String) a, (int, String) b) => a.$1 == b.$1 ? a.$2.compareTo(b.$2) : a.$1.compareTo(b.$1));
    return <BlockSpot>[
      for (final (_, String file) in sorted) ...<BlockSpot>[
        if (files[file]!.$1 > 0) BlockSpot(file, fullId(block), files[file]!.$1),
        if (files[file]!.$2 > 0) BlockSpot(file, fullId(block), files[file]!.$2, objects: true),
      ],
    ];
  }

  Pack mix(ModMix mix, List<BlockSpot> spots, double share) {
    final PackDraft draft = PackDraft(pack);
    for (final BlockSpot spot in spots) {
      if (spot.block == mix.block) continue;
      final Object? document = draft.open(spot.file);
      if (spot.objects) {
        _eachPlacement(document, (Json placement) {
          if (referencesIn(placement['place'], '').any((String key) => FileFacts.inObject(pack, key).contains(spot.block))) {
            mix.swap(placement, spot.block, share);
          }
        });
      } else {
        eachPalette(document, (Json owner, String field, List<String> trail) {
          mix.into(owner, field, spot.block, share, weighted: !_unweighted(spot.file, trail));
        });
      }
    }
    return draft.finish();
  }
}

void _eachPlacement(Object? node, void Function(Json placement) visit) {
  if (node is List) {
    for (final Object? each in node) {
      _eachPlacement(each, visit);
    }
  } else if (node is Json) {
    if (node['place'] is List<Object?>) visit(node);
    node.values.toList().forEach((Object? each) => _eachPlacement(each, visit));
  }
}

/// Takes every entry with a backup out of [document] whose block [mine] picks.
bool unmix(String file, Object? document, bool Function(String block) mine) {
  bool changed = false;
  bool isMine(Object? entry) => asJson(entry)?['backup'] is Json && mine(paletteBlock(entry) ?? '');
  _eachPlacement(document, (Json placement) {
    changed = ModMix.unswap(placement, (Json rule) {
          final List<Object?> palette = asList(asJson(rule['replace'])?['palette']);
          return palette.length == 1 && isMine(palette.single) && sameJson(rule['find'], <Object?>[asJson(palette.single)!['backup']]);
        }) || changed;
  });
  eachPalette(document, (Json owner, String field, List<String> trail) {
    changed = ModMix.outOf(owner, field, isMine, weighted: !_unweighted(file, trail)) || changed;
  });
  return changed;
}
