import 'dart:math';
import 'dart:typed_data';

import 'package:iris_studio/atlas.dart' show Json;
import 'package:iris_studio/iob.dart';
import 'package:iris_studio/mod_draft.dart';
import 'package:iris_studio/mod_mix.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/preview.dart' show Voxel;
import 'package:test/test.dart';

const ModMix tin = ModMix('tin:tin_ore', <String, List<String>>{'lit': <String>['true', 'false']});

Json entry(String block, [int? weight]) => <String, dynamic>{'block': 'minecraft:$block', 'weight': ?weight};

List<Object?> mixed(List<Object?> palette, String host, double share, {bool weighted = true, ModMix mix = tin}) {
  final Json owner = <String, dynamic>{'palette': copyOf(palette)};
  mix.into(owner, 'palette', 'minecraft:$host', share, weighted: weighted);
  return owner['palette'] as List<Object?>;
}

int weightOf(Object? entry) => (entry! as Json)['weight'] as int? ?? 1;
int sum(Iterable<Object?> entries) => entries.map(weightOf).fold(0, (int a, int b) => a + b);

void main() {
  test('takes its share of the weight and keeps that of the others', () {
    final List<Object?> palette = mixed(<Json>[entry('stone', 2), entry('dirt', 3)], 'stone', 0.25);
    expect(palette, <Json>[
      <String, dynamic>{'block': 'minecraft:stone', 'weight': 3},
      <String, dynamic>{'weight': 1, 'block': 'tin:tin_ore', 'backup': entry('stone', 2)}..remove('weight'),
      <String, dynamic>{'block': 'minecraft:dirt', 'weight': 6},
    ]);
  });

  test('keeps the values that both blocks have', () {
    final Json furnace = <String, dynamic>{
      'block': 'minecraft:furnace',
      'data': <String, dynamic>{'lit': 'true', 'facing': 'north'},
    };
    final Object? added = mixed(<Json>[furnace], 'furnace', 0.5)[1];
    expect((added! as Json)['data'], <String, dynamic>{'lit': 'true'});
    expect((added as Json)['backup'], furnace);
  });

  test('replaces all of it, and nothing of it', () {
    expect(mixed(<Json>[entry('stone')], 'stone', 1), <Json>[
      <String, dynamic>{'block': 'tin:tin_ore', 'backup': entry('stone')},
    ]);
    expect(mixed(<Json>[entry('stone')], 'stone', 0), <Json>[entry('stone')]);
  });

  test('repeats entries where weights do not count', () {
    final List<Object?> palette = mixed(<Json>[entry('stone'), entry('dirt')], 'stone', 0.25, weighted: false);
    expect(palette.map((Object? each) => (each! as Json)['block']), <String>[
      'minecraft:stone', 'minecraft:stone', 'minecraft:stone', 'tin:tin_ore',
      'minecraft:dirt', 'minecraft:dirt', 'minecraft:dirt', 'minecraft:dirt',
    ]);
  });

  test('any share is as exact as the weights allow, and goes back to the same palette', () {
    final Random random = Random(7);
    const List<String> blocks = <String>['stone', 'dirt', 'sand', 'clay'];
    for (int run = 0; run < 2000; run++) {
      final bool weighted = random.nextBool();
      final List<Object?> palette = <Object?>[
        for (int i = 0; i <= random.nextInt(4); i++)
          entry(blocks[random.nextInt(4)], weighted && random.nextBool() ? 1 + random.nextInt(random.nextBool() ? 9 : 1000) : null),
      ];
      final double share = random.nextInt(101) / 100;
      final List<Object?> hosts = palette.where((Object? each) => (each! as Json)['block'] == 'minecraft:stone').toList();
      final List<Object?> after = mixed(palette, 'stone', share, weighted: weighted);
      expect(after.every((Object? each) => weightOf(each) >= 1 && weightOf(each) <= 1000), isTrue);
      final Iterable<Object?> tins = after.where((Object? each) => (each! as Json)['block'] == 'tin:tin_ore');
      if (hosts.isEmpty) {
        expect(tins, isEmpty);
      } else {
        final int stones = sum(after.where((Object? each) => (each! as Json)['block'] == 'minecraft:stone'));
        final int heaviest = palette.map(weightOf).reduce(max), lightest = hosts.map(weightOf).reduce(min);
        final int steps = weighted ? lightest * max(1, 1000 ~/ heaviest) : 64 ~/ palette.length;
        expect(sum(tins) / (sum(tins) + stones), closeTo(share, 0.5 / steps + 1e-9), reason: '$palette $share $after');
        // Everything else keeps its part.
        final int others = sum(palette) - sum(hosts);
        if (others > 0) expect((sum(after) - sum(tins) - stones) / others, closeTo((sum(tins) + stones) / sum(hosts), 1e-9));
      }
      final Json owner = <String, dynamic>{'palette': after};
      tin.into(owner, 'palette', 'minecraft:stone', 0, weighted: weighted);
      expect(owner['palette'], palette, reason: '$share $after');
    }
  });

  test('two mods in one block leave in any order', () {
    const ModMix lead = ModMix('lead:lead_ore', <String, List<String>>{});
    final Random random = Random(3);
    for (int run = 0; run < 500; run++) {
      final bool weighted = random.nextBool();
      final List<Object?> palette = <Object?>[entry('stone', weighted ? 1 + random.nextInt(5) : null), entry('dirt')];
      final Json owner = <String, dynamic>{'palette': copyOf(palette)};
      tin.into(owner, 'palette', 'minecraft:stone', (1 + random.nextInt(19)) / 20, weighted: weighted);
      lead.into(owner, 'palette', 'minecraft:stone', (1 + random.nextInt(9)) / 10, weighted: weighted);
      final List<ModMix> order = random.nextBool() ? <ModMix>[tin, lead] : <ModMix>[lead, tin];
      for (final ModMix mix in order) {
        mix.into(owner, 'palette', 'minecraft:stone', 0, weighted: weighted);
      }
      expect(owner['palette'], palette, reason: '$weighted');
    }
  });

  test('swaps blocks of objects with a rule of the placement', () {
    final Pack pack = Pack('p', <String, Uint8List>{})
        .write('objects/rock.iob', encodeFixedObject(1, 1, 1, const <Voxel>[(x: 0, y: 0, z: 0, block: 'minecraft:stone')]))
        .write('biomes/a.json', <String, dynamic>{
      'objects': <Json>[
        <String, dynamic>{'place': <String>['rock']},
      ],
    });
    final PackBlocks blocks = PackBlocks(pack);
    expect(blocks.held, <String, int>{'minecraft:stone': 1});
    final BlockSpot spot = blocks.holding('stone', (_) => 0).single;
    expect(spot.objects, isTrue);
    final Pack after = blocks.mix(tin, <BlockSpot>[spot], 0.4);
    expect((after.read('biomes/a.json')['objects'] as List<dynamic>).single, <String, dynamic>{
      'place': <String>['rock'],
      'edit': <Json>[
        <String, dynamic>{
          'find': <Json>[entry('stone')],
          'replace': <String, dynamic>{
            'palette': <Json>[
              <String, dynamic>{'block': 'tin:tin_ore', 'backup': entry('stone')},
            ],
          },
          'chance': 0.4,
        },
      ],
    });
    expect(PackBlocks(after).mix(tin, PackBlocks(after).holding('minecraft:stone', (_) => 0), 0).read('biomes/a.json'), pack.read('biomes/a.json'));
  });
}
