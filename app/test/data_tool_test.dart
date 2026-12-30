import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:iris_studio/bundle.dart';
import 'package:test/test.dart';

const String _archive = r'''
import hashlib, json, sys, zipfile
option = {"open": False, "sources": [{"kind": "resource", "type": "biomes"}]}
files = {
    "schemas.json": {
        "types": {"biomes": {
            "$id": "x", "$schema": "y", "type": "object", "description": "root", "x-doc": "Root.",
            "properties": {
                "description": {"type": "string", "x-free-text": True, "description": "a\nb", "x-doc": "Words."},
                "next": {"type": "string", "$ref": "#/definitions/erzbiomes", "enum": ["a"], "x-options": option},
                "mode": {"type": "string", "$ref": "#/definitions/oneof-enum-mode", "x-options": option},
                "size": {"$ref": "#/definitions/obj-size"},
            }}},
        "definitions": {
            "erzbiomes": {"enum": ["a"]},
            "oneof-enum-mode": {"oneOf": [{"const": "A", "description": "First."}]},
            "obj-size": {"type": "object", "properties": {"parent": {"$ref": "#/definitions/obj-size"}}},
            "obj-irissize": {"anyOf": [{"type": "string"}, {"type": "object", "properties": {
                "max": {"type": "number", "minimum": 0.5, "maximum": 96.0},
                "count": {"anyOf": [{"type": "string"}, {"type": "integer", "minimum": 1}]},
                "steps": {"type": "integer", "enum": [1, 2, 4], "minimum": 1, "maximum": 4},
                "spread": {"type": "number", "x-unset": 2},
                "facing": {"type": "number", "x-unset": "random"},
                "wide": {"type": "boolean"}}}]},
            "procedural-value": {"anyOf": [{"type": "number"}, {"type": "object", "required": ["shape"], "properties": {
                "shape": {"type": "string"}, "from": {"type": "number", "default": 0}}}]},
        }},
    "options.json": {
        "enums": {"Mode": [{"id": "A", "description": "First."}]},
        "noiseStyles": [{"id": "FLAT", "description": "None.", "family": "Static"}],
        "interpolators": [], "exportTargets": ["26.4.1"], "exportModes": ["preset"],
        "exportMode": "preset", "exportNamespace": "export", "componentFlags": ["OBJECT"],
        "curveShapes": [{"id": "power", "parameters": [{"name": "exponent", "default": 2.0}]}],
        "mapTileTypes": [{"id": "HEIGHT", "label": "Height", "description": "It's $high", "group": "World"},
                         {"id": "REGION_PREVIEW"}],
        "hydrologyFeatures": [{"id": "sea_inlet", "code": 9, "color": "#60a6d6", "mapped": True}],
        "noisePalettes": [{"id": "SIGNED", "label": "Signed", "minimum": -1.0, "maximum": 1.0,
                           "stops": ["#173b66", "#4f86c6"], "invalid": "#ff2daa"}],
        "directions": [{"id": "UP_POSITIVE_Y", "x": 0, "y": 1, "z": 0}],
        "expressionFunctions": [{"name": "abs", "arguments": 1}],
        "expressionConstants": [{"name": "pi", "value": 3.5}],
        "partShapes": [{"id": "cluster", "built": False, "copy": "required", "roles": []},
                       {"id": "roof", "built": True, "copy": None, "roles": ["trim", "roof"]}],
        "handPoses": [{"id": "OPEN", "pair": "NONE", "partner": "OPEN", "numbers": {"bend": [-2, 1.5], "cup": 0.2}}],
        "buildRoles": [{"id": "trim", "next": "wall", "block": None, "protectsAccess": True}, {"id": "light", "next": None, "block": "minecraft:lantern", "protectsAccess": False}],
        "layoutRoles": [{"setting": "town.wall.role", "roles": ["", "-trim"]}],
        "wholeBlocks": ["minecraft:stone"],
        "partlyWhole": [{"usual": {"half": "bottom", "side": "up"}, "sides": {"bottom up": ["down"], "top up": []},
                         "blocks": ["minecraft:step"]}],
        "fastenedBlocks": ["minecraft:vine", "minecraft:hook"], "clingingBlocks": ["minecraft:vine"],
        "standingBlocks": ["minecraft:hook"], "postBlocks": ["minecraft:wall"], "axisBlocks": ["minecraft:log"],
        "joinRefusingBlocks": ["minecraft:gourd"], "wallPostBlocks": ["minecraft:torch"], "wallSideBlocks": ["minecraft:honey"],
        "chorusSoilBlocks": ["minecraft:end_stone"], "woodenFences": ["minecraft:oak_fence"],
        "replacedByLand": ["landBiomes", "caves"], "refusedBesideLand": ["upperDimension"], "laidOnLand": ["path", "fence"],
        "looseBlocks": ["minecraft:vine"], "nowhereKind": "none", "renamedBlocks": {"minecraft:grass": "minecraft:short_grass"},
        "resourceTypes": [{"folder": "images", "extension": "png", "class": "IrisImage"}],
    },
    "defaults.json": {
        "IrisSize": {"max": 96.0, "count": 3, "wide": False, "mode": "A'$", "nested": {"a": 24.0, "b": [1.5]}, "list": [1, 2.5],
                 "words": ["B", "C"], "none": {}},
        "IrisHydrology": {"ponds": {"depth": [3, 8.5]}}},
    "limits.json": {
        "IrisSize": {"MAX_COUNT": 9}, "PackLimits": {"MIN": 0.5},
        "hydrologyRanges": {"ponds.depth": {"whole": True, "allowsZero": False}}},
    "registries.json": {"block": {
        "minecraft:stone": {},
        "minecraft:vine": {"up": ["true", "false"], "north": ["true", "false"]},
        "minecraft:wall": {"north": ["none", "low"]},
        "minecraft:hook": {"facing": ["north", "south"], "hanging": ["true", "false"]}},
        "default_state": {"minecraft:wall": {"north": "none"}}, "stack_size": {"minecraft:egg": 16}},
    "placed-blocks.json": {"walls": [{"manySided": False, "blocks": ["minecraft:lever"], "sides": {
        "north": {"face": "wall", "facing": "south"}, "east": {}}}], "spikes": ["minecraft:icicle"],
        "doubles": ["minecraft:tall_grass"], "stems": {"minecraft:weeping_vines": "minecraft:weeping_vines_plant"},
        "loose": ["[waterlogged=true]", "minecraft:poppy"], "flowing": ["minecraft:lava"], "seatRock": ["minecraft:tuff"],
        "seatTrunks": ["minecraft:oak_log"], "seatOthers": ["minecraft:glass"], "under": {"minecraft:podzol": "minecraft:dirt"}},
}
if sys.argv[2] == "older":
    del files["options.json"]["wallPostBlocks"]
files["tiles.json"] = {"blockEntities": {"minecraft:beehive": ["minecraft:bee_nest", "minecraft:beehive"], "minecraft:sign": ["minecraft:oak_sign"]},
                       "numbers": {"Delay": "short", "Slot": "byte"}}
files = {name: json.dumps(value).encode() for name, value in files.items()}
files["noise/FLAT"] = bytes(4)
files["golden/engine.json"] = b"[1]"
files["browser/reads.json"] = b'{"world": {"biomes": ["children", "rarity"]}, "cave": ["fluidHeight"]}'
files["engine.dart"] = b"enum Shape { ROUND }\n"
files["tints.json"] = b'{"vine":{"0":{"":7842607}}}'
files["shapes.json"] = b'{"assets/minecraft/blockstates/stone.json": {"variants": {}}}'
entries = {name: hashlib.sha256(data).hexdigest() for name, data in files.items()}
if sys.argv[2] == "damaged":
    files["golden/engine.json"] = b"[2]"
files["manifest.json"] = json.dumps({
    "irisVersion": "9.8.7", "minecraftVersion": "26.4.1", "dataVersion": 0 if sys.argv[2] == "unversioned" else 5141, "irisCommit": "abcdef0123456789", "entries": entries}).encode()
with zipfile.ZipFile(sys.argv[1], "w") as archive:
    for name, data in files.items():
        archive.writestr(name, data)
''';

void main() {
  late Directory work;

  setUp(() {
    work = Directory.systemTemp.createTempSync('iris-data-');
    Directory('${work.path}/tool').createSync();
    Directory('${work.path}/app/lib').createSync(recursive: true);
    for (final String name in <String>['LICENSE', 'tool/data.py', 'tool/bundles.py', 'tool/shape-credits.txt']) {
      File('../$name').copySync('${work.path}/$name');
    }
  });
  tearDown(() => work.deleteSync(recursive: true));

  ProcessResult run(String kind) {
    final String zip = '${work.path}/iris.zip';
    final ProcessResult made = Process.runSync('python3', <String>['-B', '-c', _archive, zip, kind]);
    expect(made.exitCode, 0, reason: '${made.stderr}');
    return Process.runSync('python3', <String>['-B', '${work.path}/tool/data.py', zip]);
  }

  String text(String path) => File('${work.path}/$path').readAsStringSync();
  Map<String, Uint8List> bundle(String name) => readBundle(Uint8List.fromList(
    gzip.decode(File('${work.path}/app/lib/assets/iris/$name.gz').readAsBytesSync()),
  ));

  test('the editor bundle holds each fact once', () {
    expect(run('whole').exitCode, 0);
    final Map<String, Uint8List> files = bundle('editor');
    expect(files.keys, <String>['options.json', 'registries.json', 'schemas.json', 'stacks.json']);
    Object? read(String name) => jsonDecode(utf8.decode(files[name]!));
    const Map<String, Object> option = <String, Object>{
      'open': false,
      'sources': <Object>[
        <String, Object>{'kind': 'resource', 'type': 'biomes'},
      ],
    };
    expect(read('schemas.json'), <String, Object>{
      'types': <String, Object>{
        'biomes': <String, Object>{
          'type': 'object',
          'x-doc': 'Root.',
          'properties': <String, Object>{
            'description': <String, Object>{'type': 'string', 'x-free-text': true, 'x-doc': 'Words.'},
            'next': <String, Object>{'type': 'string', 'x-options': option},
            'mode': <String, Object>{
              'type': 'string',
              r'$ref': '#/definitions/oneof-enum-mode',
              'x-options': option,
            },
            'size': <String, Object>{r'$ref': '#/definitions/obj-size'},
          },
        },
      },
      'definitions': <String, Object>{
        'oneof-enum-mode': <String, Object>{
          'oneOf': <Object>[
            <String, Object>{'const': 'A', 'description': 'First.'},
          ],
        },
        'obj-size': <String, Object>{
          'type': 'object',
          'properties': <String, Object>{
            'parent': <String, Object>{r'$ref': '#/definitions/obj-size'},
          },
        },
      },
    });
    expect(read('options.json'), <String, Object>{
      'noiseStyles': <Object>[
        <String, Object>{'id': 'FLAT', 'description': 'None.', 'family': 'Static'},
      ],
    });
    expect(read('registries.json'), (jsonDecode(text('build/iris/registries.json')) as Map<String, dynamic>)
      ..remove('default_state')
      ..remove('stack_size'));
    expect(read('stacks.json'), <String, Object>{'minecraft:egg': 16});
  });

  test('the shapes travel with their credits and their license', () {
    expect(run('whole').exitCode, 0);
    final Map<String, String> files = bundle('shapes').map(
      (String name, Uint8List data) => MapEntry<String, String>(name, utf8.decode(data)),
    );
    expect(files.keys, <String>['CREDITS.txt', 'LICENSE.txt', 'assets/minecraft/blockstates/stone.json', 'states.json', 'tints.json']);
    expect(files['assets/minecraft/blockstates/stone.json'], '{"variants":{}}');
    expect(files['states.json'], '{"wall":{"north":"none"}}');
    expect(files['tints.json'], '{"vine":{"0":{"":7842607}}}');
    expect(files['CREDITS.txt'], contains('Volmit Software'));
    expect(files['LICENSE.txt'], contains('GNU GENERAL PUBLIC LICENSE'));
  });

  test('defaults and limits become constants of their class', () {
    expect(run('whole').exitCode, 0);
    final String values = text('app/lib/iris_values.dart');
    expect(values, contains('abstract final class IrisSize {'));
    expect(values, contains('  static const double max = 96.0;'));
    expect(values, contains('  static const int count = 3;'));
    expect(values, contains('  static const bool wide = false;'));
    expect(values, contains(r"  static const String mode = 'A\'\$';"));
    expect(values, contains('  static const int MAX_COUNT = 9;'));
    expect(
      values,
      contains("  static const Map<String, dynamic> nested = <String, dynamic>{'a': 24, 'b': <dynamic>[1.5]};"),
    );
    expect(values, contains('  static const List<num> list = <num>[1, 2.5];'));
    expect(values, contains("  static const List<String> words = <String>['B', 'C'];"));
    expect(values, isNot(contains('none')));
    expect(values, contains('  static const ({num min, num max}) maxRange = (min: 0.5, max: 96);'));
    expect(values, contains('  static const ({num min, num max}) countRange = (min: 1, max: double.infinity);'));
    expect(values, isNot(contains('wideRange')));
    expect(values, contains('  static const double spread = 2.0;'));
    expect(values, isNot(contains('facing')));
    expect(values, contains('  static const List<num> stepsValues = <num>[1, 2, 4];'));
    expect(values, isNot(contains('countValues')));
    expect(values, contains('abstract final class CurveValue {\n  static const int from = 0;\n}'));
    expect(values, contains('abstract final class CurvePower {\n  static const double exponent = 2.0;\n}'));
    expect(
      values,
      contains("  'ponds.depth': (whole: true, allowsZero: false, minimum: 3, maximum: 8.5),"),
    );
    expect(text('app/lib/iris_release.dart'), contains("const String irisVersion = '9.8.7';"));
    final String options = text('app/lib/iris_options.dart');
    expect(options, contains(r"  MapTile('HEIGHT', 'Height', 'It\'s \$high', 'World'),"));
    expect(options, isNot(contains('REGION_PREVIEW')));
    expect(options, contains("  static const List<String> Mode = <String>['A'];"));
    expect(options, contains("  PartShape('cluster', built: false, copies: true, needsCopy: true, roles: <String>[]),"));
    expect(options, contains("  PartShape('roof', built: true, copies: false, needsCopy: false, roles: <String>['trim', 'roof']),"));
    expect(options, contains("  BuildRole('trim', next: 'wall', protectsAccess: true),\n  BuildRole('light', block: 'minecraft:lantern', protectsAccess: false),"));
    expect(options, contains("const List<String> wholeBlocks = <String>[\n  'minecraft:stone',\n];"));
    expect(options, contains("const List<String> unjoinedBlocks = <String>[\n  'minecraft:vine',\n];"));
    expect(options, contains("const Map<String, String> renamedBlocks = <String, String>{\n  'minecraft:grass': 'minecraft:short_grass',\n};"));
    expect(options, contains("const Set<String> replacedByLand = <String>{'landBiomes', 'caves'};"));
    expect(options, contains("const Set<String> refusedBesideLand = <String>{'upperDimension'};"));
    expect(options, contains("const Set<String> laidOnLand = <String>{'path', 'fence'};"));
    expect(options, contains("const String nowhereKind = 'none';"));
    expect(options, contains("const List<String> postBlocks = <String>[\n  'minecraft:wall',\n];"));
    expect(options, contains("const List<String> axisBlocks = <String>[\n  'minecraft:log',\n];"));
    expect(options, contains("const List<String> joinRefusingBlocks = <String>[\n  'minecraft:gourd',\n];"));
    expect(options, contains("const List<String> wallPostBlocks = <String>[\n  'minecraft:torch',\n];"));
    expect(options, contains("const List<String> wallSideBlocks = <String>[\n  'minecraft:honey',\n];"));
    expect(options, contains("const List<String> chorusSoilBlocks = <String>[\n  'minecraft:end_stone',\n];"));
    expect(options, contains("const List<String> woodenFences = <String>[\n  'minecraft:oak_fence',\n];"));
    expect(
      options,
      contains(
        "  PartlyWhole(<String, String>{'half': 'bottom', 'side': 'up'}, <String, List<String>>{'bottom up': <String>['down'],"
        " 'top up': <String>[]}, <String>['minecraft:step']),",
      ),
    );
    expect(
      options,
      contains(
        'const List<RestingBlocks> restingBlocks = <RestingBlocks>[\n'
        "  RestingBlocks(<String>{'up', 'north'}, <String>['minecraft:vine']),\n"
        "  RestingBlocks(<String>{'hanging', 'facing=north', 'facing=south'}, <String>['minecraft:hook']),\n];",
      ),
    );
    expect(options, contains("  LayoutRoles('town.wall.role', <String>['', '-trim']),"));
    expect(options, contains("  static const HydrologyFeature seaInlet = HydrologyFeature('sea_inlet', 9, 0x60a6d6);"));
    expect(options, contains('  static const List<HydrologyFeature> values = <HydrologyFeature>[seaInlet];'));
    expect(
      options,
      contains(
        "  static const NoisePalette signed = NoisePalette('Signed', -1.0, 1.0, <int>[0x173b66, 0x4f86c6], 0xff2daa);",
      ),
    );
  });

  test('the engine code and the placed blocks become Dart', () {
    expect(run('whole').exitCode, 0);
    expect(text('app/lib/iris_engine.dart'), endsWith('\nenum Shape { ROUND }\n'));
    final String options = text('app/lib/iris_options.dart');
    expect(options, contains("  'minecraft:lever': 0,"));
    expect(
      options,
      contains(
        "  (manySided: false, sides: <String, Map<String, String>>{'north': <String, String>{'face': 'wall', 'facing': 'south'}, 'east': <String, String>{}}),",
      ),
    );
  });

  test('the properties behind the ground of a world become a constant', () {
    expect(run('whole').exitCode, 0);
    expect(text('app/lib/iris_options.dart'),
        endsWith("const Map<String, Set<String>> worldReads = <String, Set<String>>{\n  'biomes': <String>{'children', 'rarity'},\n};\n"
            "\n/// The properties of a dimension that a cave on its own comes from.\nconst Set<String> caveReads = <String>{'fluidHeight'};\n"));
  });

  test('the data version and the tile data rules become constants', () {
    expect(run('whole').exitCode, 0);
    expect(text('app/lib/iris_release.dart'), contains('const int dataVersion = 5141;'));
    final String tiles = text('app/lib/iris_tiles.dart');
    expect(tiles, contains("const Map<String, String> tileEntities = <String, String>{\n"
        "  'minecraft:bee_nest': 'minecraft:beehive',\n  'minecraft:beehive': 'minecraft:beehive',\n  'minecraft:oak_sign': 'minecraft:sign',\n};"));
    expect(tiles, contains("const Map<String, String> tileNumbers = <String, String>{\n  'Delay': 'short',\n  'Slot': 'byte',\n};"));
  });

  test('data without a data version is refused', () {
    final ProcessResult result = run('unversioned');
    expect(result.exitCode, isNot(0));
    expect(result.stderr, contains('Unusable dataVersion: 0'));
  });

  test('data from an Iris without the lists for joining blocks is refused', () {
    final ProcessResult result = run('older');
    expect(result.exitCode, isNot(0));
    expect(result.stderr, contains('The Iris data has no wallPostBlocks.'));
  });

  test('the blocks that hold, fall and seat become Dart sets', () {
    expect(run('whole').exitCode, 0);
    final String options = text('app/lib/iris_options.dart');
    for (final (String name, String block) in <(String, String)>[
      ('looseBlocks', '[waterlogged=true]'),
      ('flowingBlocks', 'minecraft:lava'),
      ('seatRock', 'minecraft:tuff'),
      ('seatTrunks', 'minecraft:oak_log'),
      ('seatOthers', 'minecraft:glass'),
    ]) {
      expect(options, contains("const Set<String> $name = <String>{\n  '$block',"));
    }
    expect(options, contains("const Map<String, String> underBlocks = <String, String>{\n  'minecraft:podzol': 'minecraft:dirt',"));
  });

  test('the raw files stay outside the app and equal files are left alone', () {
    expect(run('whole').exitCode, 0);
    expect(text('build/iris/golden/engine.json'), '[1]');
    expect(File('${work.path}/build/iris/noise/FLAT').existsSync(), isFalse);
    File('${work.path}/build/iris/old.json').writeAsStringSync('{}');
    final File kept = File('${work.path}/app/lib/iris_values.dart');
    final DateTime past = DateTime(2020);
    kept.setLastModifiedSync(past);
    expect(run('whole').exitCode, 0);
    expect(kept.lastModifiedSync(), past);
    expect(File('${work.path}/build/iris/old.json').existsSync(), isFalse);
  });

  test('the app data is there', () {
    for (final String path in <String>[
      'lib/iris_release.dart',
      'lib/iris_values.dart',
      'lib/iris_options.dart',
      'lib/iris_engine.dart',
      'lib/iris_tiles.dart',
      'lib/assets/iris/editor.gz',
      'lib/assets/iris/shapes.gz',
      '../build/iris/golden/engine.json',
      '../build/iris/browser/noise.wasm',
    ]) {
      expect(File(path).existsSync(), isTrue, reason: 'Run tool/data.sh to write app/$path.');
    }
  });

  test('a damaged archive changes nothing', () {
    final ProcessResult result = run('damaged');
    expect(result.exitCode, isNot(0));
    expect(result.stderr, contains('Damaged Iris data'));
    expect(Directory('${work.path}/app/lib').listSync(recursive: true).whereType<File>(), isEmpty);
  });
}
