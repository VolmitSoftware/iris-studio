import 'package:iris_studio/bundle_io.dart';
import 'package:iris_studio/creation.dart';
import 'package:iris_studio/issue_text.dart';
import 'package:iris_studio/navigation.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/resources.dart';
import 'package:iris_studio/schema.dart';
import 'package:test/test.dart';

typedef Doc = Map<String, dynamic>;

/// The carving of a floating biome is a biome or the id of a carving entry of a dimension.
void main() {
  final Schemas schemas = Schemas(repositoryBundle('..', 'iris/editor'));
  final PackInspector inspector = PackInspector(schemas);
  final Pack start = (Creation(Foundation.overworld)
        ..name = 'Hills'
        ..key = 'hills')
      .build();
  final String biome = inspector.index(start).byType['biomes']!.first, known = loadKey(biome);

  Pack carved(String value, {String id = 'hollow'}) => start
      .write(start.dimension, <String, dynamic>{
        ...start.read(start.dimension),
        'carving': <Doc>[<String, dynamic>{'id': id, 'biome': known}],
      })
      .write(biome, <String, dynamic>{
        ...start.read(biome),
        'floatingChildBiomes': <Doc>[<String, dynamic>{'biome': known, 'carving': value}],
      });
  final Set<String> before = inspector.index(start).exportErrors;
  Set<String> errors(Pack pack) => inspector.index(pack).exportErrors.difference(before);

  test('a biome and the id of a carving entry are known', () {
    expect(errors(carved(known)), isEmpty);
    expect(errors(carved('hollow')), isEmpty);
  });

  test('anything else is a missing reference that is told by its name', () {
    final Pack pack = carved('deep_hollow');
    final ResourceIndex index = inspector.index(pack);
    final String error = errors(pack).single;
    final Link link = index.broken[error]!;
    expect(link.trail, <dynamic>['floatingChildBiomes', 0, 'carving']);
    final ({String text, List<Object> trail}) parts = issueParts(error, link.from, link.trail);
    expect(link.from, biome);
    expect(settingTitle(parts.trail), 'Floating child biomes 1 › Carving');
    expect(withNames(parts.text, index.names.of), 'needs biome Deep hollow');
  });

  test('a renamed entry breaks the reference', () {
    expect(errors(carved('hollow')), isEmpty);
    expect(errors(carved('hollow', id: 'cavern')), hasLength(1));
    expect(errors(carved('hollow')), isEmpty);
  });
}
