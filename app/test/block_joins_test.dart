import 'dart:typed_data';

import 'package:iris_studio/atlas.dart';
import 'package:iris_studio/block_joins.dart';
import 'package:iris_studio/mojang_io.dart';
import 'package:iris_studio/pixels.dart';
import 'package:iris_studio/preview.dart';
import 'package:iris_studio/region.dart';
import 'package:test/test.dart';

import 'render_scene.dart';

final JoinLists _lists = JoinLists(
  refusing: <String>['minecraft:pumpkin'],
  posts: <String>['minecraft:torch'],
  sides: <String>['minecraft:honey_block'],
  soil: <String>['minecraft:end_stone'],
  wooden: <String>['minecraft:oak_fence', 'minecraft:birch_fence'],
);

typedef _At = (int x, int y, int z);

Model _model(Map<_At, String> blocks) {
  final Model model = Model();
  blocks.forEach((_At at, String block) => model.voxels.add((x: at.$1, y: at.$2, z: at.$3, block: block)));
  return model;
}

/// The sides that a state has, by their first letters, with the other values that tell how it connects.
String _short(String state) {
  final Map<String, String> values = <String, String>{
    if (state.contains('['))
      for (final String pair in state.substring(state.indexOf('[') + 1, state.length - 1).split(',')) pair.split('=').first: pair.split('=').last,
  };
  String out = '';
  for (final String side in const <String>['north', 'east', 'south', 'west', 'up', 'down']) {
    out += switch (values[side]) {
      'true' || 'low' || 'side' => side[0],
      'tall' || 'up' => side[0].toUpperCase(),
      _ => '',
    };
  }
  return out;
}

/// What the block in the middle becomes between the others.
String _middle(String block, Map<_At, String> others) {
  // The box of an object starts at its lowest block.
  final Map<_At, String> blocks = <_At, String>{(0, 0, 0): block, ...others};
  final RegionVolume area = RegionVolume.model(_model(blocks)).joinedBy(_lists);
  final int x = area.startX, z = area.startZ;
  return area.block(-x, -z, 0);
}

const _At _north = (0, 0, -1), _east = (1, 0, 0), _south = (0, 0, 1), _west = (-1, 0, 0), _above = (0, 1, 0), _below = (0, -1, 0);
const String _fence = 'minecraft:oak_fence', _wall = 'minecraft:brick_wall', _stone = 'minecraft:stone';

Future<void> main() async {
  final Atlas repository = await repositoryAtlas('..');

  test('fences join their own kind, whole faces and gates that face across', () {
    String sides(Map<_At, String> others, [String block = _fence]) => _short(_middle(block, others));
    expect(sides(const <_At, String>{}), '');
    expect(sides(const <_At, String>{_north: _fence, _west: 'minecraft:birch_fence', _above: _fence}), 'nw');
    expect(sides(const <_At, String>{_east: _stone, _south: 'minecraft:oak_log[axis=x]'}), 'es');
    expect(sides(const <_At, String>{_east: 'minecraft:poppy', _south: 'minecraft:oak_leaves', _north: 'minecraft:pumpkin'}), '');
    expect(sides(const <_At, String>{_east: 'minecraft:nether_brick_fence'}), '');
    expect(sides(const <_At, String>{_east: 'minecraft:nether_brick_fence'}, 'minecraft:nether_brick_fence'), 'e');
    expect(sides(const <_At, String>{_east: _wall, _west: 'minecraft:glass_pane'}), '');
    expect(sides(const <_At, String>{
      _north: 'minecraft:oak_fence_gate[facing=north]', _east: 'minecraft:oak_fence_gate[facing=south]',
      _south: 'minecraft:oak_fence_gate[facing=east,open=true]', _west: 'minecraft:oak_fence_gate[facing=west]',
    }), 'es');
    expect(sides(const <_At, String>{
      _north: 'minecraft:oak_slab[type=top]', _east: 'minecraft:oak_slab[type=double]',
      _south: 'minecraft:oak_stairs[facing=north,half=bottom,shape=straight]',
      _west: 'minecraft:oak_stairs[facing=west,half=bottom,shape=straight]',
    }), 'es');
  });

  test('a state keeps the rest of its values and what it is connected to', () {
    expect(_middle('minecraft:oak_fence[east=false,north=false,south=false,waterlogged=true,west=false]', const <_At, String>{_east: _stone}),
        'minecraft:oak_fence[east=true,north=false,south=false,waterlogged=true,west=false]');
    const String known = 'minecraft:oak_fence[east=false,north=true,south=false,waterlogged=false,west=false]';
    expect(_middle(known, const <_At, String>{_east: _stone}), known);
    expect(_middle(_fence, const <_At, String>{}), _fence);
  });

  test('panes and bars join each other, walls and whole faces', () {
    for (final String block in const <String>['minecraft:glass_pane', 'minecraft:iron_bars', 'minecraft:copper_bars']) {
      expect(_short(_middle(block, const <_At, String>{
        _north: 'minecraft:red_stained_glass_pane', _east: _wall, _south: _stone, _west: _fence,
      })), 'nes');
    }
  });

  test('a wall is low or tall by what lies on it and has a post where it does not run straight', () {
    expect(_middle(_wall, const <_At, String>{}), _wall);
    for (final (Map<_At, String> others, String sides, bool post) in <(Map<_At, String>, String, bool)>[
      (<_At, String>{_north: _wall}, 'n', true),
      (<_At, String>{_north: _wall, _south: _wall}, 'ns', false),
      (<_At, String>{_north: _wall, _east: 'minecraft:iron_bars'}, 'ne', true),
      (<_At, String>{_north: _wall, _east: _stone, _south: _wall, _west: _wall}, 'nesw', false),
      (<_At, String>{_north: _wall, _south: _wall, _above: _stone}, 'NS', false),
      (<_At, String>{_north: _wall, _south: _wall, _above: 'minecraft:torch'}, 'ns', true),
      (<_At, String>{_north: _wall, _south: _wall, _above: 'minecraft:honey_block'}, 'NS', false),
      (<_At, String>{_north: _wall, _south: _wall, _above: 'minecraft:oak_leaves'}, 'NS', false),
      (<_At, String>{_north: _wall, _south: _wall, _above: 'minecraft:poppy'}, 'ns', false),
      // The wall above is a lone post, a run along this one and a run across it.
      (<_At, String>{_north: _wall, _south: _wall, _above: _wall}, 'ns', true),
      (<_At, String>{_north: _wall, _south: _wall, _above: _wall, (0, 1, -1): _wall, (0, 1, 1): _wall}, 'NS', false),
      (<_At, String>{_north: _wall, _south: _wall, _above: _wall, (1, 1, 0): _wall, (-1, 1, 0): _wall}, 'ns', true),
      (<_At, String>{_north: _wall, _south: _wall, _above: _fence, (0, 1, -1): _fence}, 'Ns', true),
      (<_At, String>{_north: _wall, _south: _wall, _above: 'minecraft:oak_fence_gate[facing=east]'}, 'NS', false),
      (<_At, String>{_north: _wall, _south: _wall, _above: 'minecraft:oak_fence_gate[facing=north]'}, 'ns', true),
      (<_At, String>{_north: 'minecraft:oak_fence_gate[facing=west]', _south: _fence}, 'n', true),
    ]) {
      final String made = _middle(_wall, others);
      expect((_short(made).replaceAll('u', ''), made.contains('up=true')), (sides, post), reason: '$others');
    }
    expect(_middle('minecraft:brick_wall[east=none,north=none,south=none,up=true,waterlogged=false,west=none]',
        const <_At, String>{_east: _wall, _west: _wall}),
        'minecraft:brick_wall[east=low,north=none,south=none,up=false,waterlogged=false,west=low]');
  });

  test('a gate sinks between walls', () {
    const String gate = 'minecraft:oak_fence_gate[facing=north,in_wall=false,open=false,powered=false]';
    expect(_middle(gate, const <_At, String>{_east: _wall}), gate.replaceFirst('in_wall=false', 'in_wall=true'));
    expect(_middle(gate, const <_At, String>{_north: _wall, _west: _fence}), gate);
  });

  test('stairs make corners with the ones behind and in front of them', () {
    String stairs(String facing, {String half = 'bottom', String shape = 'straight'}) =>
        'minecraft:oak_stairs[facing=$facing,half=$half,shape=$shape,waterlogged=false]';
    String shape(Map<_At, String> others) => RegExp(r'shape=(\w+)').firstMatch(_middle(stairs('north'), others))![1]!;
    expect(shape(<_At, String>{_north: stairs('west')}), 'outer_left');
    expect(shape(<_At, String>{_north: stairs('east')}), 'outer_right');
    expect(shape(<_At, String>{_south: stairs('west')}), 'inner_left');
    expect(shape(<_At, String>{_south: stairs('east')}), 'inner_right');
    expect(shape(<_At, String>{_north: stairs('west', half: 'top')}), 'straight');
    expect(shape(<_At, String>{_north: stairs('south'), _south: stairs('north')}), 'straight');
    // The row goes on beside it.
    expect(shape(<_At, String>{_north: stairs('west'), _east: stairs('north')}), 'straight');
    expect(_short(_middle(_fence, <_At, String>{
      _south: stairs('west'), (1, 0, 1): stairs('north'),
    })), 's', reason: 'the corner has a whole face to the fence');
  });

  test('vines and lichen hold on to what is beside them', () {
    expect(_short(_middle('minecraft:vine', const <_At, String>{_east: _stone, _south: 'minecraft:oak_leaves', _north: _fence, _above: _stone})), 'es');
    expect(_short(_middle('minecraft:vine', const <_At, String>{_above: _stone})), 'u');
    // The upper vine holds the lower one.
    expect(_short(_middle('minecraft:vine', const <_At, String>{_above: 'minecraft:vine', (-1, 1, 0): _stone})), 'w');
    expect(_middle('minecraft:vine', const <_At, String>{}), 'minecraft:vine');
    expect(_short(_middle('minecraft:glow_lichen', const <_At, String>{_below: _stone, _west: _stone})), 'wd');
  });

  test('chorus, string and redstone find their next part', () {
    expect(_short(_middle('minecraft:chorus_plant', const <_At, String>{
      _below: 'minecraft:end_stone', _above: 'minecraft:chorus_plant', _east: 'minecraft:chorus_flower', _west: _stone,
    })), 'eud');
    expect(_short(_middle('minecraft:tripwire', const <_At, String>{
      _north: 'minecraft:tripwire', _south: 'minecraft:tripwire_hook[facing=north]', _west: 'minecraft:tripwire_hook[facing=north]',
    })), 'ns');
    const String wire = 'minecraft:redstone_wire';
    expect(_short(_middle(wire, const <_At, String>{_north: wire, _east: wire})), 'ne');
    expect(_short(_middle(wire, const <_At, String>{_east: wire})), 'ew');
    expect(_short(_middle(wire, const <_At, String>{_east: _stone, (1, 1, 0): wire, _south: wire})), 'Es');
    expect(_short(_middle(wire, const <_At, String>{_east: _stone, (1, 1, 0): wire, _above: _stone})), '');
    expect(_short(_middle(wire, const <_At, String>{(0, -1, -1): wire, _west: wire})), 'nw');
  });

  group('a volume', () {
    /// Fences and walls through the runs of a land, against each block looked at on its own.
    test('joins every block of its runs and leaves the others alone', () {
      const List<String> palette = <String>['minecraft:air', _stone, _fence, _wall, 'minecraft:vine', 'minecraft:oak_leaves'];
      int id(int x, int y, int z) {
        final int mix = (x * 7919 + z * 104729 + y * 31337 + x * z * 31 + y * x * 17) >> 3 & 63;
        return y == 0 ? 1 : mix < 14 ? 2 : mix < 24 ? 3 : mix < 30 ? 4 : mix < 34 ? 5 : mix < 38 ? 1 : 0;
      }

      final RegionVolume area = RegionVolume.blocks(32, -8, palette, id);
      final RegionVolume joined = area.joinedBy(_lists);
      expect(joined.plain, same(area));
      expect(joined.joinedBy(_lists), same(joined));
      expect(area.palette, palette);
      expect(joined.palette.take(palette.length), palette);
      final BlockJoins alone = BlockJoins(palette, _lists);
      int changed = 0;
      for (int x = 0; x < 32; x++) {
        for (int z = 0; z < 32; z++) {
          int above = -1;
          for (int y = 31; y >= 0; y--) {
            int around(int dx, int dy, int dz) {
              final int a = x + dx, b = y + dy, c = z + dz;
              return a < 0 || b < 0 || c < 0 || a > 31 || b > 31 || c > 31 ? -1 : id(a, b, c);
            }

            final int own = id(x, y, z);
            above = alone.loose[own] ? alone.join(own, around, above) : own;
            if (above != own) changed++;
            expect(joined.block(x, z, y - 8), alone.palette[above], reason: '$x $y $z');
            expect(area.block(x, z, y - 8), palette[own]);
          }
        }
      }
      expect(changed, greaterThan(2000));
    });

    test('without such blocks stays the same one', () {
      final RegionVolume area = sceneVolume();
      expect(area.joined, same(area));
      final RegionVolume lone = RegionVolume.model(_model(const <_At, String>{(0, 0, 0): _fence}));
      expect(lone.joined, same(lone));
    });
  });

  test('every picture shows connected blocks', () {
    final Map<_At, String> bare = <_At, String>{for (int x = 0; x < 4; x++) (x, 0, 0): _fence};
    final Model object = _model(bare);
    expect(object.joined.voxels.map((Voxel voxel) => _short(voxel.block)), <String>['e', 'ew', 'ew', 'w']);
    expect(object.voxels.map((Voxel voxel) => voxel.block).toSet(), <String>{_fence});
    final Pixels shown = object.render(repository), known = object.joined.render(repository);
    expect(shown.rgba, known.rgba);
    final Pixels post = _model(<_At, String>{(0, 0, 0): _fence}).render(repository);
    expect(shown.rgba.where((int pixel) => pixel != 0).length, greaterThan(4.5 * post.rgba.where((int pixel) => pixel != 0).length));
    expect(ModelScene(repository, object, 0).overview(4).rgba, ModelScene(repository, object.joined, 0).overview(4).rgba);
    final RegionVolume area = RegionVolume.model(object);
    expect(RegionOrbit(area.renderer(repository)).render().rgba, RegionOrbit(RegionVolume.model(object.joined).renderer(repository)).render().rgba);
    expect(area.block(1, 1, 0), _fence);
  });

  test('a highlighted block is every one of its connected forms', () {
    // The cubes of this atlas have one color for each name, connected or not.
    final Model object = _model(<_At, String>{
      for (int x = 0; x < 5; x++) (x, 0, 0): 'minecraft:oak_fence',
      for (int x = 0; x < 5; x++) (x, 0, 1): 'minecraft:stone',
    });
    final RegionOrbit scene = RegionOrbit(RegionVolume.model(object).renderer(sceneAtlas()))..highlight = 'minecraft:oak_fence';
    expect(scene.area.palette.length, greaterThan(3));
    for (final bool perspective in const <bool>[false, true]) {
      scene.perspective = perspective;
      int strong(Pixels image) => image.rgba.where((int pixel) => pixel >>> 24 == 255).length;
      final int all = strong((scene..highlight = null).render()), marked = strong((scene..highlight = 'minecraft:oak_fence').render());
      expect(marked, inInclusiveRange(all ~/ 4, all * 3 ~/ 4));
    }
    final RegionLooks looks = RegionLooks(scene, only: 'minecraft:oak_fence')..read();
    final Uint8List kinds = looks.mesh.kinds;
    for (int id = 0; id < scene.area.palette.length; id++) {
      expect(kinds[id] != 0, scene.area.palette[id].contains('oak_fence'), reason: scene.area.palette[id]);
    }
  });
}
