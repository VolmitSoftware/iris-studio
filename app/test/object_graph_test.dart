import 'dart:convert';

import 'package:iris_studio/atlas.dart';
import 'package:iris_studio/schema.dart';
import 'package:iris_studio/bundle_io.dart';
import 'package:iris_studio/iris_values.dart';
import 'package:iris_studio/object_graph.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/recipes.dart';
import 'package:iris_studio/recipe_parents.dart';
import 'package:iris_studio/preview.dart';
import 'package:test/test.dart';

void main() {
  final pack = Pack('sample', {});
  test('changing the mix uses the graph cutoffs and undoes each continuous drag as one edit', () {
    const file = 'procedural/manor.json';
    final history = History(pack.write(file, recipeTemplate('Branching manor')));
    final edits = WarpSliderEdits();
    Recipe current() => Recipe(history.current.read(file));
    final index = current().params.indexWhere((p) => p['name'] == 'crookedness');
    Json pick() => current().params[index]['formula'];
    final initial = pick();
    edits.apply(history, file, index, 'low', .3, formula: true);
    edits.apply(history, file, index, 'low', .4, formula: true);
    edits.apply(history, file, index, 'high', .9, formula: true);
    expect(pick(), {...initial, 'low': .4, 'high': .9});
    expect(current().issues, isEmpty);
    history.undo();
    expect(pick(), {...initial, 'low': .4});
    history.undo();
    expect(pick(), initial);
  });

  Json model() => jsonDecode('''{
    "materials":[{"role":"wood","block":"minecraft:stone"}],
    "parts":[{"stem":{"length":14,"radius":2},"children":[{"blob":{"radius":4}}]},
             {"offset":{"x":14},"box":{"width":5,"depth":5,"height":3}}]
  }''');

  test('schema sockets fan out to a shape, later formula and stage without sharing another branch', () {
    final schemas = Schemas(repositoryBundle('..', 'iris/editor'));
    final doc = model();
    ObjectGraph graph() => ObjectGraph(Recipe(doc));
    graph().addValue('width', 'VALUE');
    graph().params.first['value'] = 3;
    graph().addValue('height', 'MULTIPLY');
    graph().params.last['value'] = 4;
    graph().addWarp('TWIST');
    expect(graph().inputs(schemas, 'parts.0'), contains('stem.length'));
    expect(graph().inputs(schemas, 'parts.0'), isNot(contains('children.0.blob.radius')));
    expect(graph().inputs(schemas, 'param1'), contains('formula.b'));
    expect(graph().inputs(schemas, 'warp0'), contains('amount'));
    graph().bind(schemas, 'param0', 'param1', 'formula.b');
    graph().bind(schemas, 'param0', 'parts.0.children.0', 'blob.radius');
    graph().bind(schemas, 'param1', 'parts.0', 'stem.length');
    graph().bind(schemas, 'param1', 'warp0', 'amount');
    expect(() => graph().bind(schemas, 'param1', 'param0', 'value'), throwsStateError);
    expect(() => graph().bind(schemas, 'param1', 'parts.0', 'role'), throwsStateError);
    graph().recipe.renameParam('width', 'size');
    final recipe = Recipe(jsonDecode(jsonEncode(doc)));
    expect(recipe.issues, isEmpty);
    expect(recipe.usualParams, {'size': 3, 'height': 12});
    expect(
      ObjectGraph(recipe).values,
      unorderedEquals([('param0', 'param1'), ('param0', 'parts.0.children.0'), ('param1', 'parts.0'), ('param1', 'warp0')]),
    );
    expect(recipe.template(recipe.byKey('parts.0'))['params'], hasLength(2));
    recipe.params.last['formula']['enabled'] = false;
    expect(recipe.usualParams['height'], 4);
  });

  test('gallery crosses independent snapshots and preserves links and theme renames', () {
    final doc = model();
    doc['params'] = jsonDecode(
      '[{"name":"a","value":[1,3]},{"name":"b","value":[4,6]},{"name":"c","value":{"param":"a"},"formula":{"operation":"ADD","b":{"param":"b"}}}]',
    );
    doc['themes'] = jsonDecode('[{"name":"t","params":[{"name":"b","value":8}]}]');
    final recipe = Recipe(doc);
    recipe.renameParam('b', 'span');
    expect(recipe.themes.single['params'][0]['name'], 'span');
    final parents = RecipeParents();
    final values = <String, double>{'a': 2, 'span': 5, 'c': 7};
    parents.toggle((0, 0), values);
    values['a'] = 3;
    expect(() => parents.cross(recipe), throwsStateError);
    parents.toggle((1, 0), {'a': 1, 'span': 8, 'c': 9});
    final cross = Recipe(parents.cross(recipe));
    expect(cross.rollParams(null, cross.themes.single), {'a': 2, 'span': 8, 'c': 10});
    expect(cross.params.last, recipe.params.last);
    expect(recipe.params.first['value'], [1, 3]);
    expect(recipe.themes.single.containsKey('params'), isTrue);
    parents.toggle((2, 0), values);
    expect(parents.saved.keys, [(1, 0), (2, 0)]);
    parents.toggle((2, 0), values);
    expect(parents.saved.keys, [(1, 0)]);
  });

  test('the seed scan distinguishes face contact, diagonal contact and empty objects', () {
    final model = Model();
    expect(componentCount(model), 0);
    void add(int x, int y) => model.voxels.add((x: x, y: y, z: 0, block: 'minecraft:stone'));
    add(0, 0);
    add(1, 1);
    expect(componentCount(model), 2);
    add(1, 0);
    expect(componentCount(model), 1);
  });

  test('only modifiers with a use for span offer its socket', () {
    final schemas = Schemas(repositoryBundle('..', 'iris/editor'));
    final doc = model();
    ObjectGraph graph() => ObjectGraph(Recipe(doc));
    graph().addWarp();
    expect(graph().inputs(schemas, 'warp0'), isNot(contains('span')));
    graph().warps.first['mask'] = {'region': 'SPHERE'};
    expect(graph().inputs(schemas, 'warp0'), contains('span'));
  });

  test('age builds the wings before it wears down the same manor and can be undone', () {
    const file = 'procedural/manor.json';
    final history = History(pack.write(file, recipeTemplate('Branching manor')));
    Recipe current() => Recipe(history.current.read(file));
    final i = current().params.indexWhere((p) => p['name'] == 'age');
    final edits = WarpSliderEdits();
    int blocksAt(double age) {
      edits.apply(history, file, i, 'value', age, param: true);
      final growth = Growth(history.current, current(), 47, 0);
      expect(growth.params['damage'], (2 * age - 1).clamp(0,1));
      return growth.model().voxels.length;
    }
    final first = blocksAt(0);
    final expanded = blocksAt(.45);
    expect(expanded, greaterThan(first));
    expect(blocksAt(.94), lessThan(expanded));
    history.undo();
    expect(current().doc,recipeTemplate('Branching manor'));
  });

  test('the roof draws and an extra value leave the ground floor and the other values intact', () {
    final doc = recipeTemplate('Crooked house');
    Growth draw() => Growth(pack, Recipe(doc), 342, 0);
    final before = draw();
    final params = doc['params'] as List;
    params.insert(0, <String, dynamic>{'name': 'extra', 'value': [1, 25]});
    final extra = draw();
    expect(extra.model().voxels, before.model().voxels);
    doc['parts'][0]['building']['roofSalt'] = 5;
    params.firstWhere((p) => p['name'] == 'roof_bend')['value'] = 0;
    final after = draw();
    for (final name in before.params.keys.where((k) => k != 'roof_bend')) {
      expect(after.params[name], before.params[name], reason: name);
    }
    expect(after.model().voxels.where((v) => v.y < 4), before.model().voxels.where((v) => v.y < 4));
  });

  test('a zero floor gap restores the original house', () {
    final doc = recipeTemplate('Disassembling house');
    final joined = recipeTemplate('Crooked house');
    Growth draw(Json d) => Growth(pack,Recipe(d),99,0);
    final whole = draw(joined).model();
    expect(draw(doc).model().size.height, greaterThan(whole.size.height));
    doc['params'].last['value']=0;
    expect(draw(doc).model().voxels,whole.voxels);
  });

  test('the last modifier can be inspected before weathering', () {
    final doc = model();
    doc['warps']=[{'mode':'BEND','amount':5}];
    final before = Growth(pack,Recipe(doc),46,0).model().voxels;
    doc['wear']={'decay':.9};
    expect(Growth(pack,Recipe(doc),46,0,through:1).model().voxels,before);
    expect(Growth(pack,Recipe(doc),46,0).model().voxels.length, lessThan(before.length));
  });

  test('a saved stroke scales to the incoming shape and can switch projection', () {
    final doc = model();
    Growth draw() => Growth(pack, Recipe(doc), 54, 0);
    final original = draw().model().voxels;
    final mask = <String, dynamic>{
      'stencil': ['0', '0'],
    };
    doc['warps'] = [
      {'mode': 'SHEAR', 'amount': 4, 'mask': mask},
    ];
    expect(draw().model().voxels, original);
    mask['stencil'] = ['1', '0'];
    final changed = draw().model().voxels;
    expect(changed, isNot(original));
    expect(changed.where((p) => p.y < 4), original.where((p) => p.y < 4));
    mask['overhead'] = true;
    expect(draw().model().voxels, isNot(changed));
    mask['stencil'] = ['1', '00'];
    expect(Recipe(doc).issues, isNotEmpty);
  });

  test('rerolling one branch does not reroll its neighbors', () {
    final doc = model();
    doc['parts'][0]['stem']['length'] = [10, 24];
    doc['parts'][1]['box']['width'] = [3, 15];
    Growth draw() => Growth(pack, Recipe(doc), 76, 0);
    final original = draw();
    final trunk = original.model('parts.0').voxels;
    final neighbor = original.model('parts.1').voxels;
    bool changed = false;
    for (int salt = 1; salt <= 6; salt++) {
      doc['parts'][0]['salt'] = salt;
      final growth = draw();
      expect(growth.model('parts.1').voxels, neighbor);
      changed = changed || growth.model('parts.0').voxels.length != trunk.length;
    }
    expect(changed, isTrue);
  });

  test('masked movements, prefix previews and independent rolls', () {
    final doc = model();
    doc['materials'].add({'role': 'cap', 'block': 'minecraft:gold_block'});
    doc['parts'][0]['children'][0]['role'] = 'cap';
    doc['warps'] = jsonDecode('[{"mode":"EXPLODE","amount":5,"span":5,"mask":{"on":["cap"]}},{"mode":"SHEAR","amount":8}]');
    Growth grow({int? through}) => Growth(pack, Recipe(doc), 37, 0, through: through);
    final trunk = grow(through: 0).model('parts.0').voxels;
    expect(grow(through: 1).model('parts.0').voxels, isNot(trunk));
    expect(grow(through: 1).model('parts.1').voxels, grow(through: 0).model('parts.1').voxels);
    expect(grow().model().voxels, isNot(grow(through: 1).model().voxels));
    doc['warps'][1]['enabled'] = false;
    expect(grow().model().voxels, grow(through: 1).model().voxels);
    doc['parts'][0]['enabled'] = false;
    expect(grow().model('parts.0').voxels, isEmpty);
    doc['params'] = jsonDecode('[{"name":"a","value":[0,1],"formula":{"salt":1}},{"name":"b","value":[0,1]}]');
    final params = grow().params;
    doc['params'][0]['formula']['salt'] = 2;
    expect(grow().params['a'], isNot(params['a']));
    expect(grow().params['b'], params['b']);
  });

  test('a wire moves a branch and round trips through the hierarchy and JSON', () {
    final doc = model();
    ObjectGraph graph() => ObjectGraph(Recipe(doc));
    final first = graph();
    expect(first.links['parts.0.children.0'], 'parts.0');
    expect(first.places.keys.toSet(), first.nodes.keys.toSet());
    expect(first.refusal('parts.0', 'parts.0.children.0'), isNotNull);
    expect(first.refusal('parts.0', 'result'), isNotNull);
    final child = first.connect('parts.0.children.0', 'parts.1');
    expect(graph().links[child], 'parts.1');
    final restored = Recipe(jsonDecode(jsonEncode(doc)));
    expect(restored.byKey(child).parent!.kind, 'box');
    expect(restored.issues, isEmpty);
    expect(graph().connect(child, ObjectGraph.assembly), 'parts.2');
    expect(graph().links['parts.2'], ObjectGraph.assembly);
    expect(graph().connect('parts.0', 'parts.1'), 'parts.0.children.0');
    expect(graph().recipe.byKey('parts.0.children.0').kind, 'stem');
  });

  test('the required copy and the last option cannot be detached', () {
    final doc = model();
    doc['parts'] = jsonDecode('''[{"cluster":{"part":{"stem":{}}}},{"choose":[{"part":{"blob":{}}}]}]''');
    final graph = ObjectGraph(Recipe(doc));
    for (final key in ['parts.0.cluster.part', 'parts.1.choose.0.part']) {
      expect(() => graph.connect(key, ObjectGraph.assembly), throwsStateError);
    }
    expect(graph.recipe.nodes, hasLength(4));
  });

  test('an option with a weight is not pulled out of its alternatives unasked', () {
    final doc = model();
    doc['parts'] = jsonDecode('[{"choose":[{"part":{"blob":{}},"weight":3},{"part":{"stem":{}}}]}]');
    final graph = ObjectGraph(Recipe(doc));
    expect(graph.refusal('parts.0.choose.0.part', ObjectGraph.assembly), isNull);
    expect(() => graph.connect('parts.0.choose.0.part', ObjectGraph.assembly), throwsStateError);
    expect(graph.recipe.doc['parts'], hasLength(1));
    expect(graph.connect('parts.0.choose.1.part', ObjectGraph.assembly), 'parts.1');
  });

  test('a noise wire cannot disappear into an unmasked bend', () {
    final doc = model();
    ObjectGraph graph() => ObjectGraph(Recipe(doc));
    graph().addWarp();
    graph().addWarp('BEND');
    graph().warps.first['noise'] = {'expression': 'gust'};
    expect(() => graph().connect('noise0', 'warp1'), throwsStateError);
    expect(graph().warps.first['noise'], {'expression': 'gust'});
    expect(graph().warps.last.containsKey('noise'), isFalse);
    graph().warps.last['mask'] = {'threshold': .3};
    expect(graph().connect('noise0', 'warp1'), 'noise1');
    expect(graph().warps.last['noise'], {'expression': 'gust'});
  });

  test('noise wires exchange sources, warp wires order operations and removal cleans the file', () {
    final doc = model();
    ObjectGraph graph() => ObjectGraph(Recipe(doc));
    expect(graph().addWarp(), 'warp0');
    expect(graph().warps.single['noise'], ProceduralWarp.noise);
    graph().warps.single['x'] = 7;
    graph().addWarp();
    graph().warps.last['noise'] = {'expression': 'bends'};
    expect(graph().connect('noise1', 'warp0'), 'noise0');
    expect(graph().warps.first['noise'], {'expression': 'bends'});
    expect(graph().warps.last['noise'], ProceduralWarp.noise);
    expect(graph().links['warp0'], 'warp1');
    graph().connect('warp0', ObjectGraph.result);
    expect(graph().warps.last['x'], 7);
    graph().connect('warp1', 'warp0');
    expect(graph().warps.first['x'], 7);
    graph().removeWarp(0);
    graph().removeWarp(0);
    expect(doc, model());
  });

  test('the stack limit and references to unknown params are checked', () {
    final doc = model();
    ObjectGraph graph() => ObjectGraph(Recipe(doc));
    for (int i = 0; i < PackLimits.MAX_PROCEDURAL_WARPS; i++) {
      graph().addWarp();
    }
    expect(graph().addWarp, throwsStateError);
    graph().warps.first['x'] = {'param': 'bend'};
    expect(Recipe(doc).issues, contains('Unknown param bend'));
    doc['warps'].add(<String, dynamic>{});
    expect(Recipe(doc).issues.any((s) => s.contains('warps')), isTrue);
  });

  test('slider motion undoes in one step without swallowing an axis change or another edit', () {
    const path = 'procedural/tree.json';
    final doc = model();
    ObjectGraph(Recipe(doc)).addWarp();
    final history = History(pack.write(path, doc));
    final edits = WarpSliderEdits();
    Json warp() => Recipe(history.current.read(path)).warps.first;
    for (final distance in [3.1, 5.0, 5.0, 8.1]) {
      edits.apply(history, path, 0, 'x', distance);
    }
    expect(history.index, 1);
    history.undo();
    expect(history.current.read(path), doc);
    history.redo();
    expect(warp()['x'], 8.1);
    edits.apply(history, path, 0, 'y', 2);
    expect(history.index, 2);
    history.edit(history.current.write('expressions/wind.json', {}));
    edits.apply(history, path, 0, 'y', 5);
    history.undo();
    expect(warp()['y'], 2);
    expect(history.current.files.containsKey('expressions/wind.json'), isTrue);
  });

  test('live fields sample the design, preserve blocks and let bypass restore the object', () {
    final doc = model();
    int calls = 0;
    WarpSample field(Json style, int seed) {
      expect(seed, 37);
      expect(style['expression'], 'bends');
      calls++;
      return (u, v) => v < 7 ? 0 : 1;
    }

    List<Object> draw() => Growth(pack, Recipe(doc), 37, 0, warpField: field).model().voxels;
    final original = draw();
    final Json warp = {
      'x': 6,
      'z': 0,
      'noise': {'expression': 'bends'},
    };
    doc['warps'] = [warp];
    final bent = draw();
    expect(bent, isNot(equals(original)));
    expect(bent.length, original.length);
    expect(draw(), bent);
    warp['enabled'] = false;
    expect(draw(), original);
    warp['enabled'] = true;
    warp['x'] = 0;
    expect(draw(), original);
    expect(calls, 2);
  });
}
