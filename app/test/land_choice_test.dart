import 'dart:typed_data';

import 'package:iris_studio/atlas.dart' show Json;
import 'package:iris_studio/bundle_io.dart';
import 'package:iris_studio/choices.dart';
import 'package:iris_studio/creation.dart';
import 'package:iris_studio/geography.dart';
import 'package:iris_studio/iris_options.dart' show refusedBesideLand, replacedByLand;
import 'package:iris_studio/land_choice.dart';
import 'package:iris_studio/mod_captured.dart';
import 'package:iris_studio/mod_content.dart';
import 'package:iris_studio/mod_jar.dart';
import 'package:iris_studio/navigation.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/resources.dart';
import 'package:iris_studio/schema.dart';
import 'package:iris_studio/vanilla_land.dart';
import 'package:test/test.dart';

import 'ground_fixture.dart';

const String _region = 'regions/starter.json';

ModJar _jar(Map<String, Object> files, {CapturedLand? server}) => ModJar(
  id: 'mod',
  mods: const <ModContent>[],
  media: const <String, Uint8List>{},
  data: bytesOf(files),
  archive: Uint8List(0),
  server: server,
);

Json _dimension(String id, {List<Json> missing = const <Json>[]}) =>
    <String, dynamic>{'id': id, 'biomes': const <String>[], 'missing': missing};
Json _loss(String part, String mod, {bool ground = true}) =>
    <String, dynamic>{'part': part, 'class': 'mod.Code', 'mod': mod, 'reason': 'no codec', 'ground': ground};

void main() {
  final VanillaLand vanilla = VanillaLand(bytesOf(<String, Object>{
    'data/minecraft/worldgen/world_preset/normal.json': <String, Object>{
      'dimensions': <String, Object>{'minecraft:overworld': <String, Object>{}, 'minecraft:the_nether': <String, Object>{}},
    },
  }));

  test('without a server the land comes from Minecraft and the datapacks of the project', () {
    final List<LandChoice> found = landsIn(vanilla, <ModJar>[
      _jar(<String, Object>{'data/sky/dimension/islands.json': <String, Object>{}}),
      _jar(const <String, Object>{}, server: CapturedLand(<String, dynamic>{
        'dimensions': <Object>[_dimension('minecraft:overworld'), _dimension('deep:halls')],
      }, const <String, Uint8List>{})),
    ]);
    expect(found.map((LandChoice each) => each.id), <String>[
      'minecraft:overworld', 'minecraft:the_nether', 'deep:halls', 'sky:islands', //
    ]);
  });

  test('a server names its dimensions and what it cannot hand over', () {
    final List<LandChoice> found = landsOn(<String, dynamic>{
      'dimensions': <Object>[
        _dimension('sky:islands', missing: <Json>[_loss('biome_source', 'skylib'), _loss('worldgen/feature/sky:tree', 'treelib', ground: false)]),
        _dimension('odd:void', missing: <Json>[_loss('archive', 'odd')]),
        _dimension('minecraft:overworld'),
      ],
    });
    expect(found.map((LandChoice each) => '${each.id} ${each.gaps}'), <String>['minecraft:overworld []', 'sky:islands [skylib]']);
  });

  test('the list starts with the land of the pack and shows names', () {
    final Choices list = landChoices(const <LandChoice>[
      LandChoice('minecraft:the_nether'),
      LandChoice('sky:islands/low', <String>['skylib', 'other']),
    ]);
    expect(list.items.map((Choice each) => (each.key, each.name, each.detail)), <Object>[
      (packLand, 'Iris', ''),
      ('minecraft:the_nether', 'The Nether', 'minecraft:the_nether'),
      ('sky:islands/low', 'Islands Low', 'sky:islands/low  ·  Incomplete: skylib, other'),
    ]);
    expect(list.find('the_nether')?.name, 'The Nether');
    expect(list.find(packLand)?.name, 'Iris');
    // The server that will have it need not be connected.
    expect(list.open, isTrue);
  });

  group('a region', () {
    final Pack before = (Creation(Foundation.blank)
          ..key = 'coast'
          ..name = 'Coast')
        .build();
    final Json region = <String, dynamic>{
      'name': 'Coast',
      'landBiomes': <String>['starter'],
      'seaBiomes': <String>[],
      'hydrologyPolicy': <String, dynamic>{'rainfall': 2},
      'objects': <Object>[<String, dynamic>{'place': <String>['rock']}],
    };

    test('takes its land from elsewhere and says which settings that ends', () {
      final Json changed = <String, dynamic>{...region};
      expect(takeLand(changed, 'minecraft:overworld'), <String>['landBiomes', 'hydrologyPolicy']);
      expect(changed.keys, <String>['name', 'objects', 'land']);
      expect(changed['land'], <String, dynamic>{'dimension': 'minecraft:overworld'});
      (changed['land'] as Json)['bend'] = .25;
      expect(takeLand(changed, 'minecraft:the_end'), isEmpty);
      expect(changed['land'], <String, dynamic>{'dimension': 'minecraft:the_end', 'bend': .25});
    });

    test('names the dimension of its land', () {
      Pack borrowing(Object? land) => before.write(_region, <String, dynamic>{...region, 'land': land});
      expect(landOf(before.write(_region, region), _region), isNull);
      expect(landOf(borrowing(<String, dynamic>{'dimension': 'minecraft:the_end'}), _region), 'minecraft:the_end');
      expect(landOf(borrowing('minecraft:the_end'), _region), isNull);
      expect(landOf(before, 'regions/gone.json'), isNull);
    });

    test('gets back what it had when it leaves that land', () {
      final Pack first = before.write(_region, region);
      final History history = History(first);
      Json now() => history.current.read(_region);
      Json change(void Function(Json region) apply) {
        final Json next = now();
        apply(next);
        history.edit(history.current.write(_region, next));
        return next;
      }

      change((Json next) => takeLand(next, 'minecraft:overworld'));
      change((Json next) => next['name'] = 'Old World');
      change((Json next) => leaveLand(next, regionBefore(history, _region)));
      expect(now(), <String, dynamic>{...region, 'name': 'Old World'}..remove('seaBiomes'));
      history.index = 0;
      expect(now(), region);
    });

    test('that always had it has nothing to get back', () {
      final Json own = <String, dynamic>{'name': 'Old World', 'land': <String, dynamic>{'dimension': 'minecraft:overworld'}};
      final History history = History(before.write(_region, own));
      expect(regionBefore(history, _region), isNull);
      leaveLand(own, null);
      expect(own, <String, dynamic>{'name': 'Old World'});
    });

    test('needs no biomes beside its land, and no other setting that Iris refuses there', () {
      final PackInspector inspector = PackInspector(Schemas(repositoryBundle('..', 'iris/editor')));
      ResourceIndex check(Json land, [Json more = const <String, dynamic>{}]) =>
          inspector.index(before.write(_region, <String, dynamic>{'name': 'Old World', 'land': land, ...more}));
      final ResourceIndex fine = check(<String, dynamic>{'dimension': 'minecraft:overworld'}, <String, dynamic>{'landBiomes': <Object>[]});
      expect(fine.layoutErrors.where((String text) => text.contains(_region)), isEmpty);
      expect(fine.errors.where((String text) => text.contains(_region)), isEmpty);
      final ResourceIndex both = check(<String, dynamic>{'dimension': 'minecraft:overworld'}, <String, dynamic>{'landBiomes': <Object>['starter']});
      const String refused = '$_region  /  landBiomes   does not go with land from minecraft:overworld';
      expect(both.errors, contains(refused));
      expect(both.locations[refused]!.trail, <Object>['landBiomes']);
      final ResourceIndex nameless = check(<String, dynamic>{'dimension': 'Over World'});
      final String wrong = nameless.errors.firstWhere((String text) => text.contains(_region));
      expect(wrong, '$_region  /  land › dimension   needs an id such as minecraft:overworld');
      expect(nameless.locations[wrong]!.trail, <Object>['land', 'dimension']);
    });

    test('refuses what changes or stacks a whole dimension with it', () {
      final PackInspector inspector = PackInspector(Schemas(repositoryBundle('..', 'iris/editor')));
      const Json land = <String, dynamic>{'dimension': 'minecraft:overworld'};
      const String own = 'dimensions/coast.json', other = 'dimensions/roof.json', text = 'does not go with the land of $_region';
      final Json roof = <String, dynamic>{...before.read(own), 'regions': <String>['plain']};
      List<String> check(Json more, {Json above = const <String, dynamic>{}, bool borrowed = true}) {
        final ResourceIndex index = inspector.index(before
            .write(_region, <String, dynamic>{'name': 'Old World', if (borrowed) 'land': land else 'landBiomes': <Object>['starter']})
            .write('regions/plain.json', <String, dynamic>{'name': 'Plain', 'landBiomes': <Object>['starter']})
            .write(own, <String, dynamic>{...before.read(own), ...more})
            .write(other, <String, dynamic>{...roof, ...above}));
        final List<String> found = index.errors.where((String each) => each.endsWith(text)).toList();
        expect(index.exportErrors, containsAll(found));
        return <String>[for (final String each in found) '${index.locations[each]!.file} ${index.locations[each]!.trail}'];
      }

      const Json stack = <String, dynamic>{
        'dimensionStack': <String, dynamic>{'dimensions': <Object>['roof', 'coast']},
      };
      expect(refusedBesideLand, <String>{'terrainTransform', 'dimensionStack', 'upperDimension'});
      expect(check(const <String, dynamic>{}), isEmpty);
      expect(check(const <String, dynamic>{'upperDimension': 'None', 'terrainTransform': null}), isEmpty);
      expect(check(const <String, dynamic>{'upperDimension': ''}), isEmpty);
      expect(check(const <String, dynamic>{'upperDimension': 'coast'}), <String>['$own [upperDimension]']);
      expect(check(const <String, dynamic>{'upperDimension': 'roof', 'terrainTransform': <String, dynamic>{}}), <String>[
        '$own [terrainTransform]', '$own [upperDimension]', //
      ]);
      expect(check(stack), <String>['$own [dimensionStack]']);
      // The land lies in a layer of another dimension.
      expect(check(const <String, dynamic>{}, above: const <String, dynamic>{'upperDimension': 'coast'}), <String>['$other [upperDimension]']);
      expect(check(const <String, dynamic>{}, above: stack), <String>['$other [dimensionStack, dimensions, 1]']);
      expect(check(<String, dynamic>{...stack, 'upperDimension': 'coast'}, above: stack, borrowed: false), isEmpty);
    });

    test('has no place in a new cavernous world', () {
      final Pack cavern = (Creation(Foundation.cavernous)
            ..key = 'deep'
            ..name = 'Deep')
          .build();
      final PackInspector inspector = PackInspector(Schemas(repositoryBundle('..', 'iris/editor')));
      expect(inspector.index(cavern).exportErrors, isEmpty);
      final Json starter = cavern.read(_region);
      takeLand(starter, 'minecraft:the_nether');
      final ResourceIndex index = inspector.index(cavern.write(_region, starter));
      const String issue = 'dimensions/deep.json  /  upperDimension   does not go with the land of $_region';
      expect(index.exportErrors, contains(issue));
      expect(index.placeOf(issue)!.trail, <Object>['upperDimension']);
      expect(index.knownAs(index.engineIssue(
        "Dimension 'deep' cannot use upperDimension, because its region 'starter' takes its land from another dimension.",
      )), isNotEmpty);
    });

    test('lists no settings that its land ends, and takes no biome', () {
      final Schemas schemas = Schemas(repositoryBundle('..', 'iris/editor'));
      Set<String> listed(Json document) => <String>{
        for (final SettingPath each in SettingPath.discover(schemas, 'regions', document)) '${each.steps.first}',
      };
      expect(listed(region), containsAll(replacedByLand));
      final Json old = <String, dynamic>{'land': <String, dynamic>{'dimension': 'minecraft:overworld'}, 'caves': <Object>[]};
      expect(listed(old).intersection(replacedByLand), <String>{'caves'});
      expect(listed(old), containsAll(<String>['land', 'objects', 'deposits']));
      final BiomePlan plan = BiomePlan(_region)
        ..id = 'meadow'
        ..name = 'Meadow';
      expect(plan.error(before), isNull);
      expect(plan.error(before.write(_region, old)), 'Choose a region with biomes.');
    });

    test('only replaces settings that Iris names', () {
      expect(replacedByLand, containsAll(<String>['landBiomes', 'hydrologyPolicy']));
    });
  });
}
