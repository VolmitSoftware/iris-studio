import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:iris_studio/bundle_io.dart';
import 'package:iris_studio/agent_port.dart';
import 'package:iris_studio/atlas.dart';
import 'package:iris_studio/creation.dart';
import 'package:iris_studio/host.dart' show Report;
import 'package:iris_studio/iob.dart';
import 'package:iris_studio/mojang_io.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/pixels.dart';
import 'package:iris_studio/resources.dart';
import 'package:iris_studio/schema.dart';
import 'package:iris_studio_desktop/engine.dart';
import 'package:iris_studio_desktop/mcp_port.dart';
import 'package:iris_studio_desktop/mcp_workspace.dart';

import '../../app/test/smooth_iris.dart';
import 'crypt.dart';

class _Atlas implements Atlas {
  @override
  List<String> get blocks => ['stone'];
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Plans every layout as one house.
class _Planner extends Engine {
  final List<(String, double?)> asked = <(String, double?)>[];
  Json? answer;
  _Planner() : super('missing');
  @override
  Future<Json> assemble(Pack pack, int seed, String path, int layoutSeed, {double? decay, Report? report}) async {
    asked.add((path, decay));
    if (answer case final Json plan) return plan;
    return <String, dynamic>{
      'replay': <String, dynamic>{
        'outcome': 'COMPLETE · 1 piece',
        'refusals': <dynamic>[],
        'steps': <Json>[
          <String, dynamic>{
            'key': 'procedural/house',
            'bounds': <String, dynamic>{'minX': 0, 'minY': 0, 'minZ': 0, 'maxX': 4, 'maxY': 3, 'maxZ': 4},
          },
        ],
      },
      'transforms': <Json>[
        <String, dynamic>{'x': 0, 'y': 0, 'z': 0, 'north': 'NORTH_NEGATIVE_Z', 'object': 'procedural/house', 'model': 0},
      ],
      'models': <Json>[
        <String, dynamic>{'palette': <String>['minecraft:stone'], 'voxels': <int>[0, 0, 0, 0]},
      ],
      'floors': <dynamic>[],
      'ground': <String, dynamic>{'palette': <dynamic>[], 'voxels': <dynamic>[]},
      'land': <String, dynamic>{'palette': <dynamic>[], 'voxels': <dynamic>[]},
    };
  }
}

void main() {
  final schemas = Schemas(
    repositoryBundle('..', 'iris/editor'),
  );
  final inspector = PackInspector(schemas);
  final initial =
      (Creation(Foundation.blank)
            ..key = 'sample'
            ..name = 'Sample')
          .build();
  final engine = Engine('missing');
  late Pack pack;
  final png = Pixels(16, 16).png();
  AgentDraft grant(bool edit, [Atlas Function() atlas = _Atlas.new]) => AgentDraft(
    atlas: atlas,
    schemas: schemas,
    sketches: smoothSketches(),
    current: () => pack,
    index: () => inspector.index(pack),
    selection: () => {'seed': 42},
    reveal: (_, _) {},
    edit: edit
        ? (before, after) async {
            expect(before, same(pack));
            pack = after;
            return null;
          }
        : null,
  );
  McpWorkspace workspace(bool edit) => McpWorkspace(
    grant(edit),
    engine,
    () => [(name: 'preview', png: () async => png)],
  );
  setUp(() {
    pack = initial;
  });

  test('agent transaction updates linked files atomically and refuses stale or read-only writes', () async {
    final m = workspace(true), read = workspace(false);
    final biome = pack.files.keys.firstWhere((p) => p.startsWith('biomes/'));
    final target = inspector.index(pack).usedBy[biome]!.first.from;
    final rev = m.revision(pack);
    final args = <String, dynamic>{
      'revision': rev,
      'changes': [
        {'op': 'rename', 'path': biome, 'to': 'biomes/renamed.json'},
        {
          'op': 'add',
          'path': 'biomes/renamed.json',
          'pointer': '/name',
          'value': 'New name',
        },
      ],
    };
    expect(
      (await m.call('iris_edit', {...args, 'dryRun': true}))['applied'],
      false,
    );
    expect(pack, same(initial));
    await expectLater(
      read.call('iris_edit', {...args, 'revision': read.revision(pack)}),
      throwsFormatException,
    );
    await expectLater(
      read.call('iris_open', {'path': biome}),
      throwsFormatException,
    );
    await expectLater(
      m.call('iris_read', {'path': 'service-account.json'}),
      throwsFormatException,
    );
    await expectLater(
      m.call('iris_edit', {
        'revision': rev,
        'changes': [
          {'op': 'delete', 'path': biome},
        ],
      }),
      throwsFormatException,
    );
    expect(pack, same(initial));
    final changed = await m.call('iris_edit', args);
    expect(changed['changed'], contains(target));
    expect(pack.read('biomes/renamed.json')['name'], 'New name');
    expect(jsonEncode(pack.read(target)), contains('renamed'));
    await expectLater(m.call('iris_edit', args), throwsFormatException);
    await m.call('iris_undo', {'revision': changed['revision']});
    expect(pack, same(initial));
    await m.call('iris_redo', {'revision': m.revision(pack)});
    expect(pack.read('biomes/renamed.json')['name'], 'New name');
  });

  test('rollback, pointers, images and visible canvas capture', () async {
    final m = workspace(true);
    final changes = [
      {'op': 'create', 'path': 'images/test.png', 'value': base64Encode(png)},
      {
        'op': 'add',
        'path': pack.dimension,
        'pointer': '/a~1b~0c',
        'value': [5],
      },
      {
        'op': 'add',
        'path': pack.dimension,
        'pointer': '/a~1b~0c/-',
        'value': 8,
      },
    ];
    await expectLater(
      m.call('iris_edit', {
        'revision': m.revision(pack),
        'changes': [
          ...changes,
          {'op': 'remove', 'path': pack.dimension, 'pointer': '/missing'},
        ],
      }),
      throwsFormatException,
    );
    expect(pack, same(initial));
    await m.call('iris_edit', {
      'revision': m.revision(pack),
      'changes': changes,
    });
    expect(
      (await m.call('iris_read', {
        'path': pack.dimension,
        'pointer': '/a~1b~0c/1',
      }))['value'],
      8,
    );
    expect(
      (await m.call('iris_read', {'path': 'images/test.png'}))['png'],
      base64Encode(png),
    );
    expect((await m.call('iris_viewport', {}))['png'], base64Encode(png));
  });

  test('a deleted file takes its parts along', () async {
    final m = workspace(true);
    pack = pack
        .edit({'objects/hall.iob': encodeFixedObject(1, 1, 1, [(x: 0, y: 0, z: 0, block: 'minecraft:stone')]), 'images/hills.png': png})
        .write('doors/hall.json', <String, dynamic>{'doors': []})
        .write('image-maps/hills.json', <String, dynamic>{'source': 'hills'});
    final changed = await m.call('iris_edit', {
      'revision': m.revision(pack),
      'changes': [
        for (final path in ['objects/hall.iob', 'doors/hall.json', 'image-maps/hills.json']) {'op': 'delete', 'path': path},
      ],
    });
    expect(changed['changed'], unorderedEquals(['objects/hall.iob', 'doors/hall.json', 'image-maps/hills.json', 'images/hills.png']));
    expect(pack.files.keys, unorderedEquals(initial.files.keys));
    await expectLater(
      m.call('iris_edit', {
        'revision': m.revision(pack),
        'changes': [
          {'op': 'delete', 'path': 'doors/hall.json'},
        ],
      }),
      throwsFormatException,
    );
  });

  test('a picture of a layout can be worn', () async {
    pack = pack.write('structures/hamlet.json', <String, dynamic>{'layout': <String, dynamic>{'decay': .1}});
    final _Planner planner = _Planner();
    final McpWorkspace workspace = McpWorkspace(grant(false), planner, () => <Never>[]);
    Future<Json> render(Object? decay) => workspace.call('iris_render', <String, dynamic>{
      'path': 'structures/hamlet.json',
      'engine': true,
      'alternate': true,
      'decay': ?decay,
    });
    expect((await render(.6))['png'], isNotEmpty);
    await render(null);
    for (final Object decay in <Object>[2, 'most']) {
      await expectLater(render(decay), throwsFormatException);
    }
    expect(planner.asked, <(String, double?)>[('structures/hamlet.json', .6), ('structures/hamlet.json', null)]);
  });

  test('a picture of a layout underground is cut open', () async {
    pack = pack.write('structures/crypt.json', <String, dynamic>{'layout': <String, dynamic>{}});
    final Atlas atlas = await repositoryAtlas('..');
    final McpWorkspace workspace = McpWorkspace(grant(false, () => atlas), _Planner()..answer = crypt(<int>[-20, -40]), () => <Never>[]);
    Future<Json> render([Json options = const <String, dynamic>{}]) =>
        workspace.call('iris_render', <String, dynamic>{'path': 'structures/crypt.json', 'engine': true, ...options});
    final Json inside = await render();
    expect(inside['floors'], <int>[-20, -40]);
    expect(inside['png'], (await render(<String, dynamic>{'cut': -17}))['png']);
    expect(inside['png'], isNot((await render(<String, dynamic>{'cut': 0}))['png']));
    expect(inside['png'], isNot((await render(<String, dynamic>{'perspective': true}))['png']));
  });

  test(
    'the desktop grants only the active draft, and revocation removes requests',
    () async {
      final temp = Directory.systemTemp.createTempSync();
      final port = DesktopAgentPort(temp, engine, () => []);
      addTearDown(() {
        port.stop();
        temp.deleteSync(recursive: true);
      });
      port.start(grant(false));
      final dir = Directory('${temp.path}/${port.marker.readAsStringSync()}');
      final id = '0' * 32;
      final request = File('${dir.path}/call-$id');
      final result = File('${dir.path}/result-$id');
      request.writeAsStringSync(
        jsonEncode({
          'tool': 'iris_project',
          'arguments': {},
          'expires': DateTime.now().millisecondsSinceEpoch + 5000,
        }),
      );
      for (int i = 0; i < 80 && !result.existsSync(); i++) {
        await Future<void>.delayed(const Duration(milliseconds: 25));
      }
      expect(jsonDecode(result.readAsStringSync())['data']['editing'], isFalse);
      port.start(grant(true));
      expect(dir.existsSync(), isFalse);
      expect(port.editing, isTrue);
      port.stop();
      expect(temp.listSync(), isEmpty);
    },
  );
}
