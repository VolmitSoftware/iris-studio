part of 'recipes.dart';

/// The generated structures one can start from, and the layout each has.
const Map<String, String> layoutTemplates = <String, String>{
  'Stone circle': 'site',
  'Hamlet': 'town',
  'Border fort': 'compound',
  'Crypt': 'dungeon',
  'Sunken vaults': 'assembly',
  'Cloister': 'assembly',
  'Keep over crypts': 'assembly',
};

/// The files of a new structure [key]: the structure first, then the recipes or objects that only
/// it uses. An assembly comes from [assemblies].
Map<String, Object> layoutTemplate(String name, String key, [AssemblyTemplates? assemblies]) {
  if (layoutTemplates[name] == 'assembly') return assemblies!.files(name, key);
  final (Json structure, Map<String, Json> recipes) = switch (name) {
    'Stone circle' => _stoneCircle(key),
    'Hamlet' => _hamlet(key),
    'Border fort' => _fort(key),
    'Crypt' => _crypt(key),
    _ => throw ArgumentError.value(name),
  };
  return <String, Object>{
    'structures/$key.json': structure,
    for (final MapEntry<String, Json> recipe in recipes.entries) 'procedural/$key/${recipe.key}.json': recipe.value,
  };
}

Json _entry(String key, String recipe, [Json rest = const <String, dynamic>{}]) => <String, dynamic>{
  'place': <String>['procedural/$key/$recipe'],
  ...rest,
};

Json _paving(List<String> blocks) => <String, dynamic>{
  'palette': <Json>[for (final String block in blocks) <String, dynamic>{'block': 'minecraft:$block'}],
};

List<Json> _themesOf(Json recipe, [String? name]) => <Json>[
  for (final Json theme in (recipe['themes'] as List<dynamic>).cast<Json>())
    if (name == null || theme['name'] == name) theme,
];

(Json, Map<String, Json>) _stoneCircle(String key) => (
  <String, dynamic>{
    'maxSizeChunks': 2,
    'layout': <String, dynamic>{
      'decay': <double>[0, .3],
      'site': <String, dynamic>{
        'pattern': 'RING',
        'count': <int>[9, 14],
        'spacing': 2,
        'gaps': .1,
        'objects': <Json>[_entry(key, 'stone')],
        'center': <Json>[_entry(key, 'altar')],
      },
    },
  },
  <String, Json>{
    'stone': <String, dynamic>{
      'variants': 12,
      'materials': <Json>[
        <String, dynamic>{
          'role': 'stone',
          'block': 'minecraft:stone',
          'rules': <Json>[
            <String, dynamic>{
              'block': 'minecraft:mossy_cobblestone',
              'height': <String, dynamic>{'from': 0, 'to': .4},
              'chance': .4,
              'pattern': 'PATCHES',
            },
          ],
        },
      ],
      'parts': <Json>[
        <String, dynamic>{
          'role': 'stone',
          'field': <String, dynamic>{
            'radius': 1.6,
            'height': <int>[4, 7],
            'profile': <List<num>>[<num>[0, 1], <num>[.8, .9], <num>[1, .5]],
            'facets': 5,
            'erosion': .2,
            'lean': <int>[0, 1],
          },
        },
      ],
    },
    'altar': <String, dynamic>{
      'variants': 1,
      'materials': _materials(<String, String>{'stone': 'polished_andesite', 'lid': 'smooth_stone'}),
      'parts': <Json>[
        <String, dynamic>{'role': 'stone', 'box': <String, dynamic>{'width': 5, 'depth': 5, 'height': 1, 'form': 'SLAB'}},
        <String, dynamic>{'role': 'stone', 'box': <String, dynamic>{'width': 3, 'depth': 1, 'height': 1}},
        <String, dynamic>{
          'role': 'lid',
          'offset': <String, dynamic>{'y': 1},
          'box': <String, dynamic>{'width': 3, 'depth': 1, 'height': 1, 'form': 'SLAB'},
        },
      ],
    },
  },
);

Json _well() => <String, dynamic>{
  'variants': 1,
  'materials': _materials(<String, String>{
    'stone': 'cobblestone',
    'water': 'water',
    'post': 'oak_planks',
    'trim': 'oak_planks',
    'roof': 'spruce_planks',
  }),
  'parts': <Json>[
    <String, dynamic>{'role': 'stone', 'box': <String, dynamic>{'width': 4, 'height': 2, 'depth': 4, 'walls': 1, 'floor': false}},
    <String, dynamic>{'role': 'water', 'box': <String, dynamic>{'width': 2, 'height': 1, 'depth': 2}},
    <String, dynamic>{
      'role': 'post',
      'offset': <String, dynamic>{'y': 2},
      'blocks': <Json>[
        for (final int side in <int>[-2, 1])
          for (final int up in <int>[0, 1]) _cut('FENCE', right: side, up: up),
      ],
    },
    <String, dynamic>{
      'offset': <String, dynamic>{'y': 4},
      'roof': <String, dynamic>{'width': 4, 'depth': 4, 'shape': 'GABLE', 'ridge': 'SIDEWAYS', 'overhang': 0},
    },
  ],
};

Json _lampPost() => <String, dynamic>{
  'variants': 1,
  'materials': _materials(<String, String>{'post': 'oak_planks', 'light': 'lantern'}),
  'parts': <Json>[
    <String, dynamic>{
      'role': 'post',
      'blocks': <Json>[
        for (int up = 0; up < 3; up++) _cut('FENCE', up: up),
        <String, dynamic>{'up': 3, 'role': 'light'},
      ],
    },
  ],
};

(Json, Map<String, Json>) _hamlet(String key) {
  final Json cottage = _cottage();
  return (
    <String, dynamic>{
      'maxSizeChunks': 5,
      'layout': <String, dynamic>{
        'themes': _themesOf(cottage),
        'town': <String, dynamic>{
          'count': <int>[8, 12],
          'roads': <int>[2, 3],
          'square': 13,
          'center': <Json>[_entry(key, 'well')],
          'buildings': <Json>[
            _entry(key, 'cottage', <String, dynamic>{'weight': 5}),
            _entry(key, 'tower', <String, dynamic>{'max': 1, 'zone': <double>[.5, 1]}),
          ],
          'furniture': <Json>[_entry(key, 'lamp')],
          'fieldCount': <int>[3, 5],
          'fields': <Json>[
            <String, dynamic>{
              'ground': _paving(<String>['farmland[moisture=7]']),
              'plants': _paving(<String>['wheat[age=7]']),
              'furrow': _paving(<String>['water']),
              'furrowSpacing': 5,
              'fence': <String, dynamic>{'blocks': _paving(<String>['oak_fence']), 'gate': 1},
            },
          ],
        },
      },
    },
    <String, Json>{'cottage': cottage, 'tower': _tower(), 'well': _well(), 'lamp': _lampPost()},
  );
}

(Json, Map<String, Json>) _fort(String key) {
  final Json cottage = _cottage();
  return (
    <String, dynamic>{
      'maxSizeChunks': 4,
      'layout': <String, dynamic>{
        'themes': _themesOf(cottage, 'spruce'),
        'compound': <String, dynamic>{
          'outline': 'RECTANGLE',
          'main': <Json>[_entry(key, 'tower')],
          'buildings': <Json>[_entry(key, 'cottage')],
          'count': <int>[3, 5],
          'center': <Json>[_entry(key, 'well')],
          'wall': <String, dynamic>{
            'height': 6,
            'towers': <String, dynamic>{
              'shape': 'SQUARE',
              'width': 5,
              'roofs': <Json>[
                <String, dynamic>{'shape': 'HIP', 'pitch': 1.5},
              ],
            },
          },
          'path': _paving(<String>['gravel', 'dirt_path']),
        },
      },
    },
    <String, Json>{'tower': _tower(), 'cottage': cottage, 'well': _well()},
  );
}

(Json, Map<String, Json>) _crypt(String key) {
  const List<String> loot = <String>['minecraft:chests/simple_dungeon'];
  Json spawner(String entity) => <String, dynamic>{
    'fixture': <String, dynamic>{'block': 'minecraft:spawner', 'spawner': 'minecraft:$entity'},
  };
  return (
    <String, dynamic>{
      'maxSizeChunks': 4,
      'layout': <String, dynamic>{
        'themes': <Json>[
          <String, dynamic>{
            'name': 'crypt',
            'materials': _materials(<String, String>{
              'wall': 'stone_bricks',
              'floor': 'deepslate_tiles',
              'trim': 'polished_andesite',
              'light': 'soul_lantern',
            }),
          },
        ],
        'decay': <double>[0, .4],
        'dungeon': <String, dynamic>{
          'count': <int>[6, 8],
          'spacing': <int>[6, 10],
          'depth': 13,
          'chambers': <Json>[
            <String, dynamic>{
              'weight': 3,
              'furniture': <Json>[
                _piece('WALL', <Json>[_fixture('bookshelf'), _fixture('bookshelf', up: 1)], <String, dynamic>{
                  'count': <int>[0, 3],
                }),
                _piece('CORNER', <Json>[_fixture('decorated_pot')], <String, dynamic>{'chance': .6}),
              ],
            },
            <String, dynamic>{'shape': 'CROSS', 'max': 1, 'width': 11, 'length': 11, 'height': 6},
          ],
          'contents': <Json>[
            <String, dynamic>{
              'furniture': <Json>[
                _piece('CORNER', <Json>[_fixture('chest', loot: loot)], <String, dynamic>{
                  'count': <List<int>>[<int>[0, 0], <int>[1, 2]],
                }),
              ],
            },
            <String, dynamic>{
              'area': 'END',
              'furniture': <Json>[
                _piece('FAR_WALL', <Json>[_fixture('chest', loot: loot)]),
                _piece('MIDDLE', <Json>[spawner('skeleton')]),
              ],
            },
          ],
          'overgrowth': <Json>[
            <String, dynamic>{'block': 'minecraft:cobweb', 'at': 'BELOW', 'chance': .1},
          ],
        },
      },
    },
    const <String, Json>{},
  );
}
