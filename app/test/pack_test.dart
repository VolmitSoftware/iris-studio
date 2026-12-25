import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:iris_studio/bundle_io.dart';
import 'package:iris_studio/creation.dart';
import 'package:iris_studio/iob.dart';
import 'package:iris_studio/iris_data.dart';
import 'package:iris_studio/iris_options.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/preview.dart';
import 'package:iris_studio/resources.dart';
import 'package:iris_studio/schema.dart';
import 'package:test/test.dart';

Creation starter() => Creation(Foundation.blank)
  ..name = 'Example'
  ..key = 'example';

void main() {
  final PackInspector inspector = PackInspector(
    Schemas(repositoryBundle('..', 'iris/editor')),
  );
  test('matches the four Iris starter files and elevations', () {
    final pack = starter().build();
    expect(
      pack.files.keys,
      unorderedEquals([
        'dimensions/example.json',
        'regions/starter.json',
        'biomes/starter.json',
        'generators/flat.json',
      ]),
    );
    expect(pack.read(pack.dimension), {
      'name': 'Example',
      'version': 1,
      'mode': {'type': 'OVERWORLD'},
      'regions': ['starter'],
      'logicalHeight': 384,
      'dimensionHeight': {'min': -64, 'max': 320},
    });
    expect(pack.read('biomes/starter.json')['generators'], [
      {'generator': 'flat', 'min': 96, 'max': 96},
    ]);
    final ResourceIndex index = inspector.index(pack);
    expect(index.exportErrors, isEmpty);
    expect(index.designNotes, hasLength(1));
  });
  test('all starters build with connected optional systems', () {
    for (final type in Foundation.values) {
      final draft = starter()
        ..preset(type)
        ..biomes['snow'] = Foundation.frozen
        ..regions.add('cold')
        ..rivers = true
        ..caves = true
        ..trees = true
        ..spawns = true
        ..model = encodeFixedObject(1, 1, 1, <Voxel>[(x: 0, y: 0, z: 0, block: 'minecraft:stone')])
        ..asStructure = true;
      final pack = Pack.unzip(draft.build().zip());
      expect(pack.read(pack.dimension)['mode'], {'type': 'OVERWORLD'});
      expect(
        inspector.index(pack).exportErrors,
        isEmpty,
        reason: type.title,
      );
      for (final path in [
        'biomes/snow.json',
        'procedural/trees/canopy.json',
        'objects/landmark.iob',
        'loot/drops.json',
        'caves/halls.json',
      ]) {
        expect(
          inspector.index(pack.remove(path)).exportErrors.join(),
          contains(path),
        );
      }
    }
  });
  test('invalid keys, heights and unsafe paths fail before export', () {
    for (final draft in [
      starter()..key = '../pack',
      starter()..floor = 7,
      starter()..sea = 322,
      starter()..ceiling = 32,
    ]) {
      expect(draft.build, throwsFormatException);
    }
    for (final name in [
      '../x',
      '/etc',
      'foo/../../p',
      'C:/bad',
      'a\\b',
      'foo/.git/config',
      'a//b',
    ]) {
      expect(() => starter().build().write(name, {}), throwsFormatException);
    }
    final archive = Archive()
      ..add(ArchiveFile.bytes('dimensions/x.json', utf8.encode('{}')))
      ..add(ArchiveFile.bytes('../outside', Uint8List(1)));
    expect(
      () => Pack.unzip(ZipEncoder().encodeBytes(archive)),
      throwsA(anything),
    );
  });
  test(
    'wrapped pack preserves nested data, binary models and unedited bytes',
    () {
      final raw = utf8.encode('{  "future":true, "name": "x" }\r\n');
      final binary = Uint8List.fromList([0, 255, 128, 13]);
      final pack = Pack.open({
        'release/example/dimensions/example.json': raw,
        'release/example/objects/a/b.iob': binary,
      });
      final original = Pack.unzip(pack.zip());
      expect(original.files[original.dimension], raw);
      final h = History(original);
      final edit = original.read(original.dimension)..['name'] = 'Edited';
      h.edit(original.write(original.dimension, edit));
      expect(h.current.read(original.dimension)['future'], isTrue);
      expect(h.current.files['objects/a/b.iob'], binary);
      h.undo();
      expect(h.current.files[original.dimension], raw);
      h.redo();
      expect(h.current.read(original.dimension)['name'], 'Edited');
      h.undo();
      h.edit(original.write('notes.txt', binary));
      expect(h.canRedo, isFalse);
    },
  );
  test('the shipped schemas resolve nested properties and ranges', () {
    final schemas = Schemas(repositoryBundle('..', 'iris/editor'));
    expect(schemas.types, <String>[
      for (final ResourceType type in resourceTypes)
        if (type.extension == 'json') type.folder,
    ]);
    for (final type in schemas.types) {
      final root = schemas.root(type);
      expect(root['properties'], isNotEmpty, reason: type);
      expect(schemas.initial(root), isA<Map>(), reason: type);
    }
    final layers = schemas.root('biomes')['properties']['layers'];
    expect(
      schemas.resolve(layers['items'])['properties'],
      contains('palette'),
    );
    expect(() => Schemas.parse('NaN', 'number', {}), throwsFormatException);
    expect(
      () => Schemas.parse('2', 'number', {'maximum': 1}),
      throwsFormatException,
    );
    expect(Schemas.parse('0.6', 'number', {'minimum': 0}), .6);
  });
  test('selects individual variants and rejects malformed engine headers', () {
    final variants = Model.parse(
      utf8.encode(
        'variant\n0 1 2 minecraft:stone\nvariant\n3 4 5 minecraft:sand\n',
      ),
    );
    expect(variants.last.voxels.single.block, 'minecraft:sand');
    expect(() => Chunk.read(Uint8List(100)), throwsFormatException);
  });
}
