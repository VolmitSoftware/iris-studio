import 'package:iris_studio/atlas.dart' show Json;
import 'package:iris_studio/bundle_io.dart';
import 'package:iris_studio/iris_options.dart';
import 'package:iris_studio/navigation.dart';
import 'package:iris_studio/schema.dart';
import 'package:iris_studio/site_ground.dart';
import 'package:test/test.dart';

/// What a structure lists for a site that leaves the land as it is.
void main() {
  final Schemas schemas = Schemas(repositoryBundle('..', 'iris/editor'));

  Set<String> listed(Json layout, List<dynamic> trail) {
    final Json document = <String, dynamic>{'layout': layout};
    return <String>{
      for (final SettingPath each in SettingPath.discover(schemas, 'structures', document, from: trail))
        if (each.steps.length == trail.length + 1) '${each.steps.last}',
    };
  }

  Set<String> site(Json settings) => listed(<String, dynamic>{'site': settings}, <dynamic>['layout', 'site']);

  test('Iris has the ground', () => expect(IrisEnums.SiteGround, contains(keptGround)));

  test('a site that keeps the land lists nothing that shapes it', () {
    final Set<String> all = site(const <String, dynamic>{}), kept = site(const <String, dynamic>{'ground': 'KEEP'});
    expect(all, containsAll(laidOnLand));
    expect(all.difference(kept), <String>{...laidOnLand, 'maxCut', 'shore', 'terraces', 'clearance', 'pathWidth'});
    expect(kept, containsAll(<String>['ground', 'maxSlope', 'center', 'objects', 'pattern', 'gaps', 'stray']));
  });

  test('the shore is only kept by an object that stands alone', () {
    const List<Json> around = <Json>[<String, dynamic>{'place': <String>['rock']}];
    expect(site(const <String, dynamic>{'center': around}), contains('shore'));
    expect(site(const <String, dynamic>{'objects': <Json>[]}), contains('shore'));
    expect(site(const <String, dynamic>{'objects': around}), isNot(contains('shore')));
    expect(site(const <String, dynamic>{'objects': around, 'shore': 4}), contains('shore'));
  });

  test('what is written stays in sight, and so does the avenue of an axis', () {
    final Set<String> kept = site(const <String, dynamic>{'ground': 'KEEP', 'pattern': 'AXIS', 'clearance': 4, 'fence': <String, dynamic>{}});
    expect(kept, containsAll(<String>['clearance', 'fence', 'pathWidth']));
    expect(kept, isNot(contains('path')));
  });

  test('a piece lists that it follows the ground only where it can', () {
    const List<Json> pieces = <Json>[<String, dynamic>{'place': <String>['rock']}];
    Set<String> piece(String kind, String list) =>
        listed(<String, dynamic>{kind: <String, dynamic>{list: pieces}}, <dynamic>['layout', kind, list, 0]);
    expect(piece('assembly', 'start'), contains('followGround'));
    expect(piece('town', 'buildings'), contains('followGround'));
    expect(piece('town', 'center'), isNot(contains('followGround')));
    expect(piece('site', 'objects'), isNot(contains('followGround')));
  });

  test('an object adrift beside an island lists no mode, because it always floats', () {
    Set<String> placement(String list) {
      final Json biome = <String, dynamic>{
        'floatingChildBiomes': <Json>[<String, dynamic>{list: <Json>[<String, dynamic>{'place': <String>['rock']}]}],
      };
      final List<dynamic> trail = <dynamic>['floatingChildBiomes', 0, list, 0];
      return <String>{
        for (final SettingPath each in SettingPath.discover(schemas, 'biomes', biome, from: trail))
          if (each.steps.length == trail.length + 1) '${each.steps.last}',
      };
    }

    expect(placement('extraObjects'), contains('mode'));
    expect(placement('floatingObjects'), isNot(contains('mode')));
    expect(placement('floatingObjects'), contains('translate'));
  });
}
