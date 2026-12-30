import 'package:iris_studio/atlas.dart';
import 'package:iris_studio/bundle_io.dart';
import 'package:iris_studio/object_graph.dart';
import 'package:iris_studio/object_markers.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/preview.dart';
import 'package:iris_studio/recipes.dart';
import 'package:iris_studio/schema.dart';
import 'package:iris_studio/server/pairing.dart';
import 'package:iris_studio/server/server_state.dart';
import 'package:test/test.dart';

void main() {
  const id = 'f0123456789abcde', watch = '8776de2b-7d2d-409a-a363-0c715f3156a8';
  const route = '#/pregen/$id/$watch';
  final pack = Pack('test', {});
  Recipe gallery() => Recipe(Schemas.copy(recipeTemplate('Fitted gallery')) as Json);

  test('watch links carry a fixed destination across platforms and cannot set a connection address', () {
    final link = PregenLink.parse(route)!;
    expect(link.server, id);
    expect(link.watch, watch);
    expect(desktopLink(route), 'iris-studio://pregen/$id/$watch');
    expect(PregenLink.parse(desktopLink(route))!.watch, watch);
    for (final invalid in [
      '#/pair/$id/$watch',
      '#/pregen/$id/not-a-job',
      '#/pregen/$id/../$watch',
      '#/pregen/127.0.0.1/$watch',
      '$route?token=secret',
      '$route/extra',
      route.toUpperCase(),
      'iris-studio://pregen/localhost/$watch',
    ]) {
      expect(PregenLink.parse(invalid), isNull);
    }
  });

  test('the monitor can report rates with no access to controls or world name', () {
    final task = ServerMonitor.read({
      'pregen': {
        'watch': watch,
        'rate': 18,
        'rate30': 20.2,
        'rate60': 23,
        'overallRate': 9.3,
        'elapsed': 30001,
        'generated': 20,
        'total': 40,
      },
    })!.pregen!;
    expect(task.watch, watch);
    expect(task.fraction, .5);
    expect([task.rate, task.rate30, task.rate60, task.overallRate], [18, 20.2, 23, 9.3]);
    expect(task.elapsed, 30001);
    expect(task.job, isNull);
    expect(task.world, isNull);
    expect(PregenStatus.read({'rate': 1})!.watch, isNull);
    expect(PregenStatus.read({'rate30': double.infinity})!.rate30, isNull);
  });

  test('picking uses the offset of the actual blocks and respects the cut', () {
    final model = Model()
      ..voxels.addAll([
        for (final y in [-5, 2]) (x: 11, y: y, z: -10, block: 'minecraft:stone'),
      ]);
    const ray = (through: (x: 11.5, y: 9.5, z: -9.5), along: (x: 0.0, y: -1.0, z: 0.0));
    expect(recipeHit(model, ray), (11, 2, -10));
    expect(recipeHit(model, ray, visible: (v) => v.y < 0), (11, -5, -10));
    expect(recipeHit(model, ray, visible: (_) => false), isNull);
  });

  test('a picked block has a source and the first matching rule explains its paint', () {
    final recipe = gallery();
    final view = Growth(pack, recipe, recipe.seed, 0);
    final voxel = view.model().voxels.firstWhere((v) => v.block == 'minecraft:mossy_stone_bricks');
    final at = (voxel.x, voxel.y, voxel.z);
    final picked = Growth(pack, recipe, recipe.seed, 0, inspect: at);
    expect(picked.model().voxels, view.model().voxels);
    expect(picked.sourceAt(at)!.role, 'wall');
    expect(picked.decisions, ['Rule 1 · outside CORNER', 'Rule 2 · matched']);
    expect(recipe.ownerOf(picked.sourceAt(at)!.part), isNotNull);
    expect(Growth(pack, recipe, recipe.seed, 0, roots: 1, through: 0).model().materials.keys, ['minecraft:deepslate_tiles']);
  });

  test('a protected foundation stays outside the brush and the projected mask can be erased', () {
    final recipe = gallery();
    final mask = recipe.warps.first['mask'] as Json;
    Growth brush() => Growth(pack, recipe, recipe.seed, 0, through: 0, showSelection: true);
    final incoming = brush();
    expect(incoming.selection, isNotEmpty);
    for (final v in incoming.model('parts.0').voxels) {
      expect(incoming.selection, isNot(contains((v.x, v.y, v.z))));
    }
    final at = incoming.selection.first;
    mask['stencil'] = incoming.paintCell(mask, at, erase: false);
    final after = brush();
    expect(after.selection, contains(at));
    expect(after.selection.length, lessThan(incoming.selection.length));
    mask['stencil'] = after.paintCell(mask, at, erase: true);
    expect(brush().selection, isEmpty);
  });

  test('an inverted access mask leaves a named anchor on a custom part in place', () {
    final recipe = Recipe({
      'materials': [
        {'role': 'stone', 'block': 'minecraft:stone'},
      ],
      'parts': [
        {
          'role': 'stone',
          'anchor': 'entrance',
          'offset': {'y': 5},
          'box': {'width': 3, 'depth': 3, 'height': 1},
        },
      ],
      'warps': [
        {
          'mode': 'SHEAR',
          'span': 5,
          'amount': 4,
          'mask': {'bottom': 10, 'invert': true, 'protectAccess': true},
        },
      ],
    });
    final before = Growth(pack, recipe, 4, 0, through: 0, showSelection: true);
    expect(before.selection, isNotEmpty);
    expect(before.selection, isNot(contains((0, 5, 0))));
    final after = Growth(pack, recipe, 4, 0);
    expect(after.sourceAt((0, 5, 0))?.role, 'stone');

    final warp = recipe.warps.single;
    warp['mode'] = 'TAPER';
    warp['amount'] = 100;
    expect(Growth(pack, recipe, 4, 0).model().voxels, hasLength(9));
    warp.remove('mask');
    final tapered = Growth(pack, recipe, 4, 0);
    expect(tapered.model().voxels, hasLength(1));
    expect(tapered.sourceAt((0, 5, 0))?.role, 'stone');
  });

  test('a rule can move, receive a value and take a copy of a noise pattern', () {
    final recipe = gallery();
    recipe.doc['warps'] = [
      {
        'mode': 'NOISE',
        'noise': {'style': 'SIMPLEX', 'zoom': 0.4},
      },
    ];
    final graph = ObjectGraph(recipe);
    final schemas = Schemas(repositoryBundle('..', 'iris/editor'));
    expect(graph.connect('noise0', 'rule0.0'), 'rule0.0');
    graph.bind(schemas, graph.byName['damp']!, 'rule0.0', 'threshold');
    final first = graph.ruleAt(graph.nodes['rule0.0']!);
    expect(first['threshold']['param'], 'damp');
    recipe.warps.first['noise']['zoom'] = 1.2;
    expect(first['field']['zoom'], 0.4);
    graph.connect('rule0.1', 'rule0.0');
    expect(recipe.materials.first['rules'][1], same(first));
  });

  test('two references can override one named parameter independently without changing the linked file', () {
    final source = <String, dynamic>{
      'materials': [
        {'role': 'wall', 'block': 'minecraft:stone'},
      ],
      'params': [
        {'name': 'rise', 'value': 6},
      ],
      'parts': [
        {
          'role': 'wall',
          'box': {
            'width': 1,
            'depth': 1,
            'height': {'param': 'rise'},
          },
        },
      ],
    };
    final project = pack.write('procedural/pier.json', source);
    final parent = Recipe({
      'materials': source['materials'],
      'parts': [
        for (final n in [3, 9])
          {
            'role': 'wall',
            'offset': {'x': n},
            'object': {
              'place': ['procedural/pier'],
              'inputs': [
                {'name': 'rise', 'value': n},
              ],
            },
          },
      ],
    });
    final result = Growth(project, parent, 1, 0);
    expect(result.model('parts.0').size.height, 3);
    expect(result.model('parts.1').size.height, 9);
    expect(project.read('procedural/pier.json'), source);
  });
}
