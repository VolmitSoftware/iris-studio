import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:iris_studio/bundle_io.dart';
import 'package:iris_studio/atlas.dart' show Json;
import 'package:iris_studio/creation.dart';
import 'package:iris_studio/image_map.dart';
import 'package:iris_studio/landscapes.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/resources.dart';
import 'package:iris_studio/schema.dart';
import 'package:iris_studio/water_config.dart';
import 'package:test/test.dart';

String _link(Link link) =>
    '${link.from} ${link.trail} ${link.type} ${link.key} ${link.to}';

Map<String, List<String>> _links(Map<String, List<Link>> source) =>
    <String, List<String>>{
      for (final String path in source.keys.toList()..sort())
        path: source[path]!.map(_link).toList(),
    };

/// Everything the editor can ask of an index, with the order of each list.
String describe(ResourceIndex index) => jsonEncode(<String, Object?>{
  'files': index.files,
  'visible': index.visibleFiles,
  'types': <Object>[
    for (final MapEntry<String, List<String>> e in index.byType.entries)
      <Object>[e.key, e.value],
  ],
  'children': <String, Object>{
    for (final String path in index.children.keys.toList()..sort())
      path: index.children[path]!,
  },
  'uses': _links(index.uses),
  'usedBy': _links(index.usedBy),
  'blocks': <String, Object>{
    for (final String block in index.blocks.keys.toList()..sort())
      block: index.blocks[block]!.toList(),
  },
  'errors': index.errors,
  'notes': index.notes,
  'compatibility': index.compatibility,
  'broken': index.broken.map(
    (String k, Link v) => MapEntry<String, String>(k, _link(v)),
  ),
  'locations': <String, String>{
    for (final String key in index.locations.keys.toList()..sort())
      key: '${index.locations[key]}',
  },
  'exportErrors': index.exportErrors.toList(),
  'warnings': index.warnings.toList(),
  'reachable': index.reachable.toList()..sort(),
  'unrecognized': index.unrecognized.map(
    (String k, Set<String> v) => MapEntry<String, List<String>>(k, v.toList()),
  ),
  'height': index.heightIssues,
  'layout': index.layoutErrors.toList(),
  'design': index.designNotes.toList(),
  'detached': index.detached,
  'fluids': <String, Object?>{
    for (final String path in index.files)
      if (path.startsWith('biomes/') || path.startsWith('regions/'))
        path: index.sharedFluids(path)?.toList(),
  },
});

void main() {
  final Schemas schemas = Schemas(repositoryBundle('..', 'iris/editor'));
  final LandscapeCatalog catalog = LandscapeCatalog(
    repositoryBundle('..', 'landscapes'),
  );

  Pack world() {
    final Pack start =
        (Creation(Foundation.overworld, catalog: catalog)
              ..key = 'valley'
              ..name = 'Valley'
              ..rivers = true
              ..caves = true
              ..spawns = true)
            .build();
    final String region = start.files.keys.firstWhere(
      (String path) => path.startsWith('regions/'),
    );
    final Json dimension = start.read(start.dimension);
    MapBindings(dimension)
      ..add('sectors', 'colors', 'REGION')
      ..add('ground', 'ground', 'SURFACE_BLOCK');
    dimension['dimensionHeight'] = 'snippet/range/tall';
    return start.edit(<String, Uint8List?>{
      start.dimension: encodeDocument(dimension),
      'dimensions/twin.json': encodeDocument(<String, Object?>{
        ...start.read(start.dimension),
        'name': 'Twin',
      }),
      'snippet/range/tall.json': encodeDocument(<String, int>{
        'min': -64,
        'max': 320,
      }),
      'image-maps/colors.json': encodeDocument(<String, Object>{
        'type': 'COLOR_MAP',
        'source': 'plan',
        'colors': <String, String>{
          '#000103': loadKey(region),
          '#0a0b0c': 'nowhere',
        },
      }),
      'image-maps/ground.json': encodeDocument(<String, Object>{
        'type': 'COLOR_MAP',
        'source': 'plan',
        'colors': <String, String>{'#ffffff': 'steps'},
      }),
      'blocks/steps.json': encodeDocument(<String, Object>{
        'block': 'minecraft:stone_stairs',
      }),
      'LICENSE': Uint8List(3),
      '.github/hidden.json': utf8.encode('{}'),
      'objects/readme.json': utf8.encode('['),
    });
  }

  // Changes one setting somewhere in a document, or its shape.
  Json mutate(Json doc, Random random, List<String> files) {
    dynamic node = doc;
    while (true) {
      final List<Object> keys = <Object>[
        if (node is Map) ...node.keys.cast<Object>(),
        if (node is List)
          for (int i = 0; i < node.length; i++) i,
      ];
      if (keys.isEmpty) return doc..['n${random.nextInt(9)}'] = random.nextInt(9);
      final Object key = keys[random.nextInt(keys.length)];
      final dynamic value = node[key];
      if ((value is Map || value is List) && random.nextInt(5) > 0) {
        node = value;
        continue;
      }
      switch (random.nextInt(8)) {
        case 0 when node is Map:
          node.remove(key);
        case 1 when node is List:
          node.insert(0, value);
        case 2:
          node[key] = loadKey(files[random.nextInt(files.length)]);
        case 3:
          node[key] = 'missing-${random.nextInt(5)}';
        case 4:
          node[key] = random.nextInt(4000) - 2000;
        case 5 when node is Map:
          node['unknown${random.nextInt(4)}'] = 1;
        case 6:
          node[key] = random.nextBool();
        default:
          if (value is num) node[key] = value + random.nextInt(3) - 1;
      }
      return doc;
    }
  }

  test('200 random changes leave the same index as a new one', () {
    final PackInspector inspector = PackInspector(schemas);
    final PackInspector plain = PackInspector(schemas);
    final Random random = Random(11);
    final List<Pack> seen = <Pack>[world()];
    Pack pack = seen.first;
    final Set<String> states = <String>{};
    final Map<String, int> kinds = <String, int>{};
    for (int turn = 0; turn < 380; turn++) {
      final List<String> files = pack.files.keys.toList();
      final List<String> documents = files
          .where((String path) => path.endsWith('.json'))
          .toList();
      String pick(List<String> from) => from[random.nextInt(from.length)];
      final String path = random.nextInt(4) == 0
          ? pick(
              documents
                  .where(
                    (String p) =>
                        p.startsWith('dimensions/') ||
                        p.startsWith('image-maps/') ||
                        p.startsWith('regions/') ||
                        p.startsWith('blocks/') ||
                        p.startsWith('snippet/'),
                  )
                  .toList(),
            )
          : pick(documents);
      String kind;
      try {
        switch (random.nextInt(15)) {
          case 0:
            kind = 'remove';
            if (path != pack.dimension) pack = pack.remove(path);
          case 1:
            kind = 'rename';
            pack = inspector
                .index(pack)
                .rename(path, path.replaceFirst('.json', '-r$turn.json'));
          case 2:
            kind = 'copy';
            pack = inspector
                .index(pack)
                .rename(
                  path,
                  path.replaceFirst('.json', '-c$turn.json'),
                  duplicate: true,
                );
          case 3:
            kind = 'add';
            final String type = pick(const <String>['biomes', 'ores', 'loot']);
            pack = pack.write('$type/made-$turn.json', <String, Object>{
              'name': 'Made',
              'children': <String>[loadKey(path)],
              'hydrologyPolicy': <String, Object>{'fluid': 'lava'},
            });
          case 4:
            kind = 'undo';
            pack = seen[random.nextInt(seen.length)];
          case 5:
            kind = 'damage';
            pack = pack.write(path, utf8.encode('{"broken"'));
          case 6:
            kind = 'water';
            final Json dimension = pack.read(pack.dimension);
            final Json hydro = objectOrEmpty(dimension['hydrology']);
            dimension['hydrology'] = <String, Object?>{
              ...hydro,
              'enabled': hydro['enabled'] != true,
            };
            pack = pack.write(pack.dimension, dimension);
          case 7:
            kind = 'policy';
            final String owner = pick(
              documents
                  .where(inspector.index(pack).reachable.contains)
                  .where(
                    (String p) =>
                        p.startsWith('biomes/') || p.startsWith('regions/'),
                  )
                  .toList(),
            );
            pack = pack.write(owner, <String, Object?>{
              ...pack.read(owner),
              'hydrologyPolicy': <String, Object>{
                'fluid': pick(const <String>['water', 'lava', 'nothing']),
              },
            });
          case 8:
            kind = 'found';
            // A file without links of its own, where a link already leads.
            final Set<String> wanted = <String>{
              for (final Link link in inspector.index(pack).broken.values)
                if (link.to.endsWith('.json')) link.to,
            };
            if (wanted.isEmpty) throw StateError('Nothing is missing.');
            pack = pack.write(pick(wanted.toList()), <String, String>{
              'name': 'Found',
            });
          case 9:
            kind = 'block';
            pack = pack.files.containsKey('blocks/steps.json')
                ? pack.remove('blocks/steps.json')
                : pack.write('blocks/steps.json', <String, String>{
                    'block': 'minecraft:oak_stairs',
                  });
          default:
            kind = 'edit';
            pack = pack.write(path, mutate(pack.read(path), random, files));
        }
      } on FormatException {
        kind = 'unreadable';
      } on StateError {
        kind = 'refused';
      }
      kinds[kind] = (kinds[kind] ?? 0) + 1;
      seen.add(pack);
      final String updated = describe(inspector.index(pack));
      states.add(updated);
      expect(
        updated,
        describe(
          ResourceIndex(pack, turn % 20 == 0 ? PackInspector(schemas) : plain),
        ),
        reason: 'turn $turn, $kind of $path',
      );
    }
    expect(states.length, greaterThan(200));
    expect(kinds.keys, containsAll(<String>['remove', 'rename', 'copy', 'add', 'undo', 'damage', 'water', 'policy', 'found', 'block', 'edit']));
  });

  test('one edit reads one document and shares the rest', () async {
    final PackInspector inspector = PackInspector(schemas);
    final Pack pack = world();
    await inspector.prepare(pack);
    final ResourceIndex before = inspector.index(pack);
    final String biome = pack.files.keys.firstWhere(
      (String path) => path.startsWith('biomes/'),
    );
    final Pack next = pack.write(biome, <String, Object?>{
      ...pack.read(biome),
      'name': 'Other',
    });
    final ResourceIndex after = inspector.index(next);
    expect(after.tree, same(before.tree));
    expect(after.reachable, same(before.reachable));
    expect(after.uses[biome], same(before.uses[biome]));
    expect(inspector.index(next), same(after));
    expect(
      inspector.inspect(biome, pack.files[biome]!),
      same(inspector.inspect(biome, pack.files[biome]!)),
    );
  });
}
