import 'package:iris_studio/atlas.dart' show Json;
import 'package:iris_studio/bundle_io.dart';
import 'package:iris_studio/creation.dart';
import 'package:iris_studio/navigation.dart';
import 'package:iris_studio/schema.dart';
import 'package:iris_studio/site_ground.dart';
import 'package:test/test.dart';

void main() {
  final schemas = Schemas(repositoryBundle('..', 'iris/editor'));
  test(
    'create only the missing containers down to a deeply nested setting',
    () {
      final input =
          (Creation(Foundation.blank)
                ..key = 'river'
                ..name = 'River')
              .build();
      final before = input.read(input.dimension);
      final paths = SettingPath.discover(schemas, 'dimensions', before);
      final path = paths.firstWhere(
        (e) => e.label == 'hydrology › climate › enabled',
      );
      expect(path.buildsParents, isTrue);
      final after = path.create(schemas, 'dimensions', before, (s) => null);
      expect(after['hydrology']['climate']['enabled'], isA<bool>());
      expect(before, isNot(contains('hydrology')));
      expect(after['name'], before['name']);
      expect(after['regions'], before['regions']);
      expect(
        SettingPath.search(paths, 'fluid height').first.key,
        'fluidHeight',
      );
    },
  );
  test('search existing lists, custom keys and recursive recipe parts', () {
    final recipe = Creation(Foundation.overworld).tree()
      ..['custom'] = [
        {'extra': 1},
        {'extra': 2},
      ];
    final paths = SettingPath.discover(schemas, 'procedural', recipe);
    expect(
      SettingPath.search(paths, 'extra', setOnly: true).map((e) => e.value),
      [1, 2],
    );
    expect(
      paths.any(
        (e) =>
            e.label ==
            'parts › Item 1 › children › Item 1 › branches › part › stem › length',
      ),
      isTrue,
    );
    expect(validTrail(recipe, ['parts', 9, 'stem']), ['parts']);
    expect(validTrail(recipe, ['parts', 0, 'role', 'key']), ['parts', 0]);
  });
  group('settings list', () {
    final Map<String, dynamic> structure = <String, dynamic>{
      'name': 'Castle',
      'layout': <String, dynamic>{
        'seed': 4,
        'themes': <dynamic>['stone'],
        'compound': <String, dynamic>{},
      },
    };
    const Map<String, List<String>> missing = <String, List<String>>{
      '': <String>['rarity'],
      'layout': <String>['town', 'site'],
      'layout/compound': <String>['wall'],
    };
    List<String> lines(Set<String> open, {List<dynamic> from = const <dynamic>[], bool all = true}) => <String>[
      for (final SettingRow row in settingRows(
        structure,
        from: from,
        open: (List<dynamic> trail) => open.contains(trail.join('/')),
        unset: (List<dynamic> trail) => all ? missing[trail.join('/')] ?? <String>[] : <String>[],
      ))
        <Object?>[...row.trail, row.key ?? (row.unset > 0 ? '+${row.unset}' : 'empty')].join('/'),
    ];
    test('keep what the branches around an open list could still have', () {
      expect(lines(<String>{'layout'}), <String>[
        'name', 'layout', 'layout/seed', 'layout/themes', 'layout/compound',
        'layout/+2', 'layout/town', 'layout/site', '+1', 'rarity',
      ]);
      expect(lines(<String>{'layout', 'layout/themes'}), <String>[
        'name', 'layout', 'layout/seed', 'layout/themes', 'layout/themes/0', 'layout/compound',
        'layout/+2', 'layout/town', 'layout/site', '+1', 'rarity',
      ]);
    });
    test('call a branch empty only when nothing stands under it', () {
      expect(lines(<String>{'layout', 'layout/compound'}, from: <dynamic>['layout']), <String>[
        'layout/seed', 'layout/themes', 'layout/compound', 'layout/compound/+1', 'layout/compound/wall',
        'layout/+2', 'layout/town', 'layout/site',
      ]);
      expect(lines(<String>{'layout', 'layout/compound'}, all: false), <String>[
        'name', 'layout', 'layout/seed', 'layout/themes', 'layout/compound', 'layout/compound/empty',
      ]);
    });
    test('show only the settings that match in the branch itself', () {
      expect(
        settingRows(
          structure,
          open: (List<dynamic> trail) => false,
          unset: (List<dynamic> trail) => <String>[],
          shown: (dynamic key) => key == 'layout',
        ).map((SettingRow row) => row.key),
        <String>['layout'],
      );
    });
  });
  test('rank a key before its path, value and description', () {
    final List<SettingPath> paths = SettingPath.discover(schemas, 'dimensions', <String, dynamic>{
      'name': 'Wide Fluid',
      'custom list': <dynamic>['fluid', <String, dynamic>{'fluid_height': 2}],
    });
    List<String> found(String query) => <String>[
      for (final SettingPath path in SettingPath.search(paths, query, setOnly: true)) path.label,
    ];
    expect(found('Fluid-Height'), <String>['custom list › Item 2 › fluid_height']);
    expect(found('fluid'), <String>[
      'custom list › Item 2 › fluid_height', 'name', 'custom list › Item 1', //
    ]);
    expect(found('customlist#2'), <String>['custom list › Item 2 › fluid_height']);
    expect(found('human readable'), <String>['name']);
    // A list item is found by its index, as in a pointer.
    expect(found('0'), <String>['custom list › Item 1']);
  });
  test('a finite path catalog covers every registered root and can instantiate every missing branch', () {
    for (final type in [...schemas.types, ...schemas.snippets.keys]) {
      final paths = SettingPath.discover(schemas, type, <String, dynamic>{});
      expect(
        paths.map((e) => e.key),
        containsAll(
          (schemas.resolve(schemas.root(type))['properties'] as Json).keys.where((String key) => !hasNoEffect(type, <String, dynamic>{}, <dynamic>[], key)),
        ),
        reason: type,
      );
      for (final e in paths.where((p) => p.buildsParents)) {
        final doc = e.create(schemas, type, <String, dynamic>{}, (t) => null);
        expect(
          validTrail(doc, e.steps.take(e.steps.length - 1)).length,
          e.steps.length - 1,
          reason: '$type ${e.label}',
        );
      }
    }
  });
}
