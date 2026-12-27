part of 'recipes.dart';

/// A weathered hand of rock with sinews like roots and grass on whatever looks up.
Json _handRecipe(Object size, Json hand, {List<Json> more = const <Json>[]}) => <String, dynamic>{
  'variants': 6,
  'params': <dynamic>[
    <String, dynamic>{'name': 'size', 'value': size},
  ],
  'materials': <dynamic>[
    for (final (String role, List<(String, int)> blocks) in const <(String, List<(String, int)>)>[
      ('skin', <(String, int)>[('stone', 4), ('andesite', 3), ('tuff', 2)]),
      ('joint', <(String, int)>[('andesite', 2), ('cobblestone', 1)]),
    ])
      <String, dynamic>{
        'role': role,
        'palette': <String, dynamic>{
          'style': <String, dynamic>{'style': 'SIMPLEX'},
          'zoom': .16,
          'palette': <dynamic>[
            for (final (String block, int weight) in blocks)
              <String, dynamic>{'block': 'minecraft:$block', if (weight > 1) 'weight': weight},
          ],
        },
        'rules': <dynamic>[
          <String, dynamic>{'face': 'UP', 'chance': .4, 'pattern': 'PATCHES', 'scale': 6, 'block': 'minecraft:moss_block'},
        ],
      },
    <String, dynamic>{'role': 'sinew', 'block': 'minecraft:spruce_wood'},
    <String, dynamic>{'role': 'nail', 'block': 'minecraft:cobbled_deepslate'},
    if (hand.containsKey('poolRole')) ...<dynamic>[
      <String, dynamic>{'role': 'water', 'block': 'minecraft:water'},
      <String, dynamic>{'role': 'fall', 'block': 'minecraft:water[level=8]'},
    ],
  ],
  'parts': <dynamic>[
    <String, dynamic>{
      'role': 'skin',
      'hand': <String, dynamic>{
        ...hand,
        'size': <String, dynamic>{'param': 'size'},
        'gnarl': .5,
        'roughness': .6,
        'sinews': 1,
        'jointRole': 'joint',
        'sinewRole': 'sinew',
        'nailRole': 'nail',
      },
    },
    ...more,
  ],
  'joined': true,
  'decorations': <dynamic>[
    <String, dynamic>{
      'on': <dynamic>['skin', 'joint'],
      'at': 'ABOVE',
      'block': 'minecraft:short_grass',
      'chance': .3,
      'pattern': 'PATCHES',
    },
    <String, dynamic>{
      'on': <dynamic>['skin'],
      'at': 'BELOW',
      'block': 'minecraft:hanging_roots',
      'chance': .1,
      'pattern': 'PATCHES',
    },
  ],
};

Json _giantHand() => _handRecipe(
  <int>[30, 44],
  <String, dynamic>{
    'pose': 'REACHING',
    'into': 'CLAW',
    'blend': <num>[0, .7],
    'elbow': <int>[15, 50],
    'broken': .1,
  },
);

Json _cuppedHand() => _handRecipe(
  <int>[30, 40],
  <String, dynamic>{
    'pose': 'CUPPED',
    'spread': <int>[4, 16],
    'poolRole': 'water',
    'fallRole': 'fall',
  },
);

Json _almostTouchingHands() => _handRecipe(
  <int>[26, 34],
  <String, dynamic>{
    'pose': 'CREATING',
    'gap': <int>[2, 4],
  },
);

/// Which way hands have to face for a small picture to show their pose.
const Map<String, int> _shown = <String, int>{
  'OPEN': 45, 'WAVING': 45, 'PRAYING': 45, 'CREATING': 45, //
  'REACHING': 135, 'GRASPING': 135, 'FIST': 90, 'POINTING': 270, 'CLAW': 135, 'BECKONING': 270, 'LIMP': 270, 'CRAWLING': 0, //
  'DIGGING': 0, 'BURIED': 270, 'WARDING': 90, 'CUPPED': 270, 'HOLDING': 270, 'AWAKENING': 90, //
};

/// A small bare hand with the settings of [hand], but held in [pose].
Json handInPose(Json hand, String pose, {List<dynamic> params = const <dynamic>[]}) {
  const Set<String> left = <String>{'part', 'pitch', 'azimuth', 'into', 'blend', 'sizeScale', 'apart'};
  final Object? arm = hand['arm'];
  return <String, dynamic>{
    if (params.isNotEmpty) 'params': params,
    'materials': <dynamic>[
      <String, dynamic>{'role': 'skin', 'block': 'minecraft:stone'},
      <String, dynamic>{'role': 'nail', 'block': 'minecraft:deepslate'},
    ],
    'parts': <dynamic>[
      <String, dynamic>{
        'role': 'skin',
        'hand': <String, dynamic>{
          for (final MapEntry<String, dynamic> own in hand.entries)
            if (!left.contains(own.key) && !own.key.endsWith('Role')) own.key: own.value,
          'pose': pose,
          'arm': <String, dynamic>{if (arm is Json) ...arm, 'length': .8},
          'size': 22,
          'side': 'RIGHT',
          'facing': _shown[pose] ?? 45,
          'gnarl': 0,
          'nailRole': 'nail',
        },
      },
    ],
  };
}
