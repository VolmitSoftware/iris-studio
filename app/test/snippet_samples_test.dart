import 'package:iris_studio/creation.dart';
import 'package:iris_studio/mojang_io.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/preview.dart';
import 'package:iris_studio/recipes.dart';
import 'package:iris_studio/resource_render.dart';
import 'package:test/test.dart';

import 'smooth_iris.dart';

typedef Doc = Map<String, dynamic>;

Doc block(String name) => <String, dynamic>{'block': 'minecraft:$name'};
Doc palette(String name) => <String, dynamic>{'palette': <Doc>[block(name)]};

/// One example of every kind of snippet that recipes and generated structures are made of.
final Map<String, Doc> snippets = <String, Doc>{
  'procedural-part/post': <String, dynamic>{'stem': <String, dynamic>{'length': 5, 'radius': .4}},
  'procedural-material/masonry': <String, dynamic>{'role': 'wall', ...block('bricks')},
  'procedural-theme/clay': <String, dynamic>{
    'name': 'clay',
    'materials': <Doc>[<String, dynamic>{'role': 'wall', ...block('red_terracotta')}],
  },
  'procedural-room/kitchen': <String, dynamic>{
    'furniture': <Doc>[
      <String, dynamic>{'at': 'CORNER', 'blocks': <Doc>[<String, dynamic>{'fixture': block('chest')}]},
      <String, dynamic>{'at': 'WALL', 'count': 2, 'blocks': <Doc>[<String, dynamic>{'fixture': block('furnace')}]},
      <String, dynamic>{'at': 'CEILING', 'blocks': <Doc>[<String, dynamic>{'role': 'light'}]},
      <String, dynamic>{'at': 'HIGH_ON_WALL', 'blocks': <Doc>[<String, dynamic>{'fixture': block('wall_torch')}]},
      <String, dynamic>{'at': 'MIDDLE', 'blocks': <Doc>[<String, dynamic>{'form': 'STAIRS'}]},
    ],
  },
  'procedural-furniture/shelf': <String, dynamic>{
    'row': 3,
    'blocks': <Doc>[
      <String, dynamic>{'fixture': block('bookshelf')},
      <String, dynamic>{'up': 1, 'fixture': block('bookshelf')},
    ],
  },
  'layout-piece/posts': <String, dynamic>{'place': <String>['procedural/post']},
  'town-road/gravel': <String, dynamic>{'surface': palette('gravel'), 'width': 5, 'steps': palette('cobblestone_stairs')},
  'town-field/wheat': <String, dynamic>{
    'width': 7,
    'depth': 5,
    'ground': palette('farmland'),
    'plants': palette('wheat[age=7]'),
    'furrow': palette('water'),
    'furrowSpacing': 2,
    'fence': 'snippet/layout-fence/oak',
  },
  'layout-fence/oak': <String, dynamic>{'blocks': palette('oak_fence'), 'posts': palette('oak_log'), 'postSpacing': 4, 'gate': 2},
  'dungeon-room/hall': <String, dynamic>{
    'width': 9,
    'length': 7,
    'height': 5,
    'furniture': <Doc>[<String, dynamic>{'at': 'FAR_WALL', 'blocks': <Doc>[<String, dynamic>{'fixture': block('chest')}]}],
  },
  'dungeon-basin/pool': <String, dynamic>{'fluid': 'minecraft:water'},
  'dungeon-corridor/canal': <String, dynamic>{'style': 'CANAL', 'width': 5},
  'layout-wall/fort': <String, dynamic>{'battlements': 'POINTED', 'towers': <String, dynamic>{'width': 5}},
  'dungeon-content/webs': <String, dynamic>{
    'furniture': <Doc>[<String, dynamic>{'at': 'CORNER', 'blocks': <Doc>[<String, dynamic>{'fixture': block('cobweb')}]}],
  },
};

Future<void> main() async {
  Pack pack = (Creation(Foundation.overworld)
        ..key = 'sample'
        ..name = 'Sample')
      .build()
      .write('procedural/post.json', <String, dynamic>{
    'materials': <Doc>[<String, dynamic>{'role': 'wood', ...block('birch_log')}],
    'parts': <String>['snippet/procedural-part/post'],
  });
  for (final MapEntry<String, Doc> snippet in snippets.entries) {
    pack = pack.write('snippet/${snippet.key}.json', snippet.value);
  }
  Map<(int, int, int), String> sample(String key, [Pack? source]) {
    final Model model = snippetSample(source ?? pack, 'snippet/$key.json', 7)!;
    return <(int, int, int), String>{
      for (final Voxel v in model.voxels) (v.x, v.y, v.z): v.block.replaceFirst('minecraft:', ''),
    };
  }

  List<String> named(Map<(int, int, int), String> blocks, String name) =>
      <String>[for (final String block in blocks.values) if (block.split('[').first == name) block];

  test('a part is drawn in the materials of the recipe that uses it', () {
    expect(sample('procedural-part/post').values, List<String>.filled(5, 'birch_log'));
    // On its own it is still a shape.
    expect(sample('procedural-part/post', pack.remove('procedural/post.json')), hasLength(5));
  });

  test('a part of a part takes the materials of the recipe at the end', () {
    final Pack nested = pack
        .write('snippet/procedural-part/knot.json', <String, dynamic>{'blocks': <Doc>[<String, dynamic>{}]})
        .write('snippet/procedural-part/post.json', <String, dynamic>{
          'stem': <String, dynamic>{'length': 5, 'radius': .4},
          'branches': <String, dynamic>{'count': 1, 'part': 'snippet/procedural-part/knot'},
        });
    expect(sample('procedural-part/knot', nested).values, <String>['birch_log[axis=z]']);
  });

  test('a part file with several entries shows all of them', () {
    final Pack listed = pack.write('snippet/procedural-part/post.json', <Object>[
      <String, dynamic>{'stem': <String, dynamic>{'length': 5, 'radius': .4}},
      <String, dynamic>{'offset': <String, dynamic>{'x': 4}, 'stem': <String, dynamic>{'length': 3, 'radius': .4}},
    ]);
    expect(sample('procedural-part/post', listed), hasLength(8));
  });

  test('a material and a theme are shown on something built', () {
    expect(sample('procedural-material/masonry').values.toSet(), <String>{'bricks'});
    final Map<(int, int, int), String> house = sample('procedural-theme/clay');
    expect(named(house, 'red_terracotta'), isNotEmpty);
    expect(named(house, 'glass_pane'), isNotEmpty);
  });

  test('a room shows its furniture at the spots that it names', () {
    final Map<(int, int, int), String> room = sample('procedural-room/kitchen');
    expect(named(room, 'chest'), hasLength(1));
    expect(named(room, 'furnace'), hasLength(2));
    expect(named(room, 'lantern').single, contains('hanging=true'));
    expect(named(room, 'wall_torch'), hasLength(1));
    expect(room.values.where((String block) => block.contains('_stairs')), hasLength(1));
    int height(String name) => room.entries.singleWhere((MapEntry<(int, int, int), String> at) => at.value.startsWith(name)).key.$2;
    expect(height('lantern'), height('chest') + 2);
    expect(height('wall_torch'), height('chest') + 2);
    // Everything stands on the floor or at a wall.
    final int floor = height('chest') - 1;
    for (final MapEntry<(int, int, int), String> at in room.entries) {
      if (at.value.startsWith('furnace')) {
        final (int x, int y, int z) = at.key;
        expect(room[(x, floor, z)], isNotNull);
        final (int, int) back = at.value.contains('facing=south') ? (0, -1) : (-1, 0);
        expect(room[(x + back.$1, y, z + back.$2)], isNotNull, reason: at.value);
      }
    }
  });

  test('a piece of furniture has as many copies side by side as its row', () {
    expect(named(sample('procedural-furniture/shelf'), 'bookshelf'), hasLength(6));
  });

  test('a road has its width, steps that climb and a bridge', () {
    final Map<(int, int, int), String> road = sample('town-road/gravel');
    final Set<int> rows = <int>{for (final MapEntry<(int, int, int), String> at in road.entries) if (at.value == 'gravel') at.key.$3};
    expect(rows, hasLength(5));
    expect(named(road, 'cobblestone_stairs').toSet(), <String>{'cobblestone_stairs[facing=east]'});
    expect(named(road, 'spruce_planks'), isNotEmpty);
    expect(named(road, 'water'), isNotEmpty);
  });

  test('a field has plants between its furrows and a fence with a gate', () {
    final Map<(int, int, int), String> field = sample('town-field/wheat');
    expect(named(field, 'water'), hasLength(7));
    expect(named(field, 'farmland'), hasLength(28));
    expect(named(field, 'wheat'), hasLength(28));
    expect(named(field, 'oak_fence').length + named(field, 'oak_log').length, 2 * (9 + 5) - 2);
  });

  test('the rails of a fence meet', () {
    final Map<(int, int, int), String> fence = sample('layout-fence/oak');
    expect(named(fence, 'oak_log'), isNotEmpty);
    expect(named(fence, 'oak_fence').every((String rail) => rail.contains('=true')), isTrue);
  });

  test('a room of a dungeon has its size', () {
    final Map<(int, int, int), String> hall = sample('dungeon-room/hall');
    final Iterable<int> across = hall.keys.map(((int, int, int) at) => at.$1);
    expect(across.toSet(), hasLength(10));
    expect(named(hall, 'chest'), hasLength(1));
    expect(named(sample('dungeon-content/webs'), 'cobweb'), hasLength(1));
  });

  test('a piece shows one of its objects, also in a file with several entries', () {
    final Pack listed = pack.write('snippet/layout-piece/things.json', <Doc>[
      <String, dynamic>{'place': <String>['procedural/post']},
    ]);
    expect(sample('layout-piece/things', listed).values.toSet(), sample('procedural-part/post').values.toSet());
    expect(isSampled('snippet/layout-piece'), isTrue);
    expect(isSampled('snippet/decorator'), isFalse);
  });

  test('a snippet that is not built has no sample', () {
    expect(snippetSample(pack.write('snippet/time-block/day.json', <String, dynamic>{}), 'snippet/time-block/day.json', 7), isNull);
  });

  test('every snippet of a recipe or structure has a picture', () async {
    final ResourceRenderer renderer = ResourceRenderer(pack, await repositoryAtlas('..'), smoothSketches(), 7, small: true);
    for (final String key in snippets.keys) {
      final ResourceImage picture = await renderer.render('snippet/$key.json').result;
      expect(picture.title, isNot('Settings'), reason: key);
      expect(picture.image.png(), isNotEmpty, reason: key);
    }
  });
}
