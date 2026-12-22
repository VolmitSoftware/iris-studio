import 'package:iris_studio/atlas.dart' show Json;
import 'package:iris_studio/iris_data.dart';
import 'package:test/test.dart';

const Json _registries = <String, dynamic>{
  'block': <String, dynamic>{
    'minecraft:oak_log': <String, dynamic>{
      'axis': <dynamic>['x', 'y', 'z'],
    },
    'minecraft:stone': <String, dynamic>{},
  },
  'item': <dynamic>['craft:ruby', 'minecraft:stick'],
};

void main() {
  test('Registries.ids lists both forms of a registry in its order', () {
    final Registries registries = Registries(_registries);
    expect(registries.ids('block'), <String>['minecraft:oak_log', 'minecraft:stone']);
    expect(registries.ids('item'), <String>['craft:ruby', 'minecraft:stick']);
    expect(registries.ids('enchantment'), isEmpty);
    expect(registries.keys, <String>['block', 'item']);
  });

  test('Registries.has finds an id with or without the default namespace', () {
    final Registries registries = Registries(_registries);
    expect(registries.has('block', 'minecraft:stone'), isTrue);
    expect(registries.has('block', 'stone'), isTrue);
    expect(registries.has('item', 'craft:ruby'), isTrue);
    expect(registries.has('item', 'ruby'), isFalse);
    expect(registries.has('enchantment', 'minecraft:mending'), isFalse);
  });

  test('Registries.states gives the values of each block property', () {
    final Registries registries = Registries(_registries);
    expect(registries.states('oak_log'), <String, List<String>>{
      'axis': <String>['x', 'y', 'z'],
    });
    expect(registries.states('minecraft:stone'), isEmpty);
    expect(registries.states('minecraft:unknown'), isNull);
  });

  test('LiveCatalog reads the answer of a server', () {
    final LiveCatalog catalog = LiveCatalog.read(<String, dynamic>{
      'version': '4.4.0',
      'minecraft': '26.4.1',
      'digest': 'abc',
      'registries': _registries,
      'providers': <String, dynamic>{
        'special-entity': <dynamic>['mobs:king'],
        'terrain-transform': <String, dynamic>{
          'test:ridge': <dynamic>['1', '2'],
        },
      },
      'incompleteBlocks': <dynamic>['craft'],
    });
    expect(catalog.registries.incomplete, <String>{'craft'});
    expect(catalog.version, '4.4.0');
    expect(catalog.minecraft, '26.4.1');
    expect(catalog.digest, 'abc');
    expect(catalog.registries.has('item', 'craft:ruby'), isTrue);
    expect(catalog.specialEntities, <String>['mobs:king']);
    expect(catalog.terrainTransforms, <String, List<String>>{
      'test:ridge': <String>['1', '2'],
    });
  });

  test('Registries judges the blocks of a mod that it lists whole', () {
    const Json lists = <String, dynamic>{
      'block': <String, dynamic>{'minecraft:stone': <String, dynamic>{}, 'craft:gems/ruby': <String, dynamic>{}},
    };
    final Registries whole = Registries(lists), partial = Registries(lists, incomplete: const <String>{'craft'});
    for (final (String block, bool judged, bool half) in <(String, bool, bool)>[
      ('stoen', true, true),
      ('craft:gems/opal', true, false),
      ('gems:opal', false, false),
    ]) {
      expect(whole.judges(block), judged, reason: block);
      expect(partial.judges(block), half, reason: block);
    }
  });

  test('a mod that is not listed whole keeps the blocks known without it', () {
    final Registries own = Registries(const <String, dynamic>{
      'block': <String, dynamic>{
        'craft:pillar': <String, dynamic>{
          'axis': <dynamic>['x'],
        },
        'craft:ruby': <String, dynamic>{},
        'other:gear': <String, dynamic>{},
      },
    });
    final Registries live = Registries(const <String, dynamic>{
      'block': <String, dynamic>{
        'craft:ruby': <String, dynamic>{
          'lit': <dynamic>['true'],
        },
        'minecraft:stone': <String, dynamic>{},
      },
      'item': <dynamic>['minecraft:stick'],
    }, incomplete: const <String>{'craft'});
    final Registries both = live.completed(own);
    expect(both.ids('block'), <String>['craft:pillar', 'craft:ruby', 'minecraft:stone']);
    expect(both.states('craft:ruby'), contains('lit'));
    expect(both.ids('item'), <String>['minecraft:stick']);
    expect(both.incomplete, <String>{'craft'});
  });

  test('LiveCatalog refuses an answer without its registries', () {
    expect(
      () => LiveCatalog.read(<String, dynamic>{'version': '4.4.0'}),
      throwsFormatException,
    );
  });
}
