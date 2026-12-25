import 'package:iris_studio/bundle_io.dart';
import 'package:iris_studio/iris_data.dart';
import 'package:iris_studio/object_import.dart';
import 'package:iris_studio/schema.dart';
import 'package:test/test.dart';

void main() {
  test('builds are told by their ending', () {
    expect(<String>['a.schem', 'A.NBT', 'x.y.iob', 'pack.zip', 'schem', 'a.schematic'].where(isBuild), <String>['a.schem', 'A.NBT', 'x.y.iob']);
  });

  test('file names become keys', () {
    List<String> paths(List<String> names, {String folder = '', bool replace = false}) =>
        importPaths(<String>{'objects/trees/oak.iob'}.contains, folder, names, replace: replace);
    expect(paths(<String>['Old Oak (v2).schem', 'big_tree.nbt', '???.iob']), <String>['objects/old-oak-v2.iob', 'objects/big_tree.iob', 'objects/object.iob']);
    expect(paths(<String>['oak.schem', 'Oak.nbt', 'oak.iob'], folder: 'trees'), <String>['objects/trees/oak-2.iob', 'objects/trees/oak-3.iob', 'objects/trees/oak-4.iob']);
    expect(paths(<String>['oak.schem', 'Oak.nbt'], folder: 'trees', replace: true), <String>['objects/trees/oak.iob', 'objects/trees/oak-2.iob']);
  });

  test('a typed folder becomes one that Iris can have', () {
    expect(objectFolder(' My Trees / Oak_1/'), 'my-trees/oak_1');
    expect(objectFolder(r'a\..\b'), 'a/new/b');
    expect(objectFolder(' / '), '');
  });

  group('unknown blocks', () {
    final Registries registries = Schemas(repositoryBundle('..', 'iris/editor')).values.registries;

    test('are missing blocks and missing states', () {
      expect(
        unknownBlocks(registries, <String, int>{
          'minecraft:stone': 4,
          'oak_log[axis=y]': 2,
          'minecraft:oak_log[axis=q]': 3,
          'minecraft:granite_lamp[lit=true]': 5,
          'minecraft:granite_lamp[lit=false]': 1,
          'create:cogwheel[axis=y]': 7,
          'minecraft:chest[facing=north,type=single,waterlogged=false]': 1,
        }),
        <String, int>{'minecraft:oak_log[axis=q]': 3, 'minecraft:granite_lamp': 6, 'create:cogwheel': 7},
      );
    });

    test('leave out what Iris renames', () {
      expect(renamedIn(registries), containsPair('minecraft:grass', 'minecraft:short_grass'));
      expect(renamedIn(registries), containsPair('minecraft:chain', 'minecraft:iron_chain'));
      expect(renamedIn(registries), isNot(contains('minecraft:iron_chain')));
      expect(renamedIn(Registries.none), isEmpty);
      expect(unknownBlocks(registries, <String, int>{'minecraft:chain[axis=x]': 1, 'minecraft:grass': 2, 'minecraft:chain[axis=q]': 1}),
          <String, int>{'minecraft:iron_chain[axis=q]': 1});
    });

    test('need a list of blocks', () {
      expect(unknownBlocks(Registries.none, <String, int>{'minecraft:nothing': 1}), isEmpty);
      final Registries part = Registries(<String, dynamic>{
        'block': <String, dynamic>{'minecraft:stone': <String, dynamic>{}},
      }, incomplete: const <String>{'oraxen'});
      expect(unknownBlocks(part, <String, int>{'oraxen:ruby': 1, 'nexo:ruby': 1}), <String, int>{'nexo:ruby': 1});
    });

    test('add up over all files, the most frequent first', () {
      expect(summed(<Map<String, int>>[<String, int>{'a': 1, 'c': 1}, <String, int>{'b': 5, 'a': 2}]).entries.map((MapEntry<String, int> e) => '${e.key} ${e.value}'),
          <String>['b 5', 'a 3', 'c 1']);
    });
  });
}
