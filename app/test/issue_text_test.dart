import 'package:iris_studio/issue_text.dart';
import 'package:iris_studio/navigation.dart';
import 'package:iris_studio/pack_kinds.dart';
import 'package:test/test.dart';

void main() {
  const String file = 'biomes/cold/beach.json';
  void expectParts(String issue, List<dynamic> trail, String place, String text) {
    final ({String text, List<Object> trail}) parts = issueParts(issue, file, trail);
    expect((settingTitle(parts.trail), parts.text), (place, text));
  }

  test('settings are named in words, with lists that start at one', () {
    expect(settingTitle(<Object>['layers', 0, 'palette', 1, 'block']), 'Layers 1 › Palette 2 › Block');
    expect(settingTitle(<Object>['worldYRange']), 'World Y range');
    expect(settingTitle(<Object>[2, 'block']), 'Item 3 › Block');
    expect(settingTitle(<Object>[]), '');
  });

  test('an issue is split into its setting and its text', () {
    expectParts('$file  /  layers › #1 › palette › #2 needs blocks/a.json', <Object>['layers', 0, 'palette', 1], 'Layers 1 › Palette 2', 'needs blocks/a.json');
    expectParts('$file  /  layers › #1   Too thin.', <Object>['layers', 0], 'Layers 1', 'Too thin.');
    // The setting is not written, so its parent opens.
    expectParts('$file  /  water › rivers › depth   Too deep.', <Object>['water'], 'Water › Rivers › Depth', 'Too deep.');
    expectParts('$file has no vegetation', <Object>[], '', 'has no vegetation');
    expectParts('$file  •  Unexpected character', <Object>[], '', 'Unexpected character');
    expectParts('Unused resources refer to $file', <Object>['children', 0], '', 'Unused resources refer to $file');
  });

  test('a message names the files that it mentions', () {
    String named(String text) => withNames(text, absentName);
    expect(named('Expected an object in biomes/beach.json'), 'Expected an object in biome Beach');
    expect(named('Missing objects/trees/tall_oak.iob, regions/north.json.'), 'Missing object Tall oak · Trees, region North.');
    expect(named('zip: CRC32 of Valley/biomes/beach.json does not match'), 'zip: CRC32 of biome Beach does not match');
    expect(named('Cannot read (biomes/cute_cliffs+.json), ' "'loot/a&b.json'."), "Cannot read (biome Cute cliffs+), 'loot table A&b'.");
    expect(named('Weight 1/2 in minecraft:oak_log'), 'Weight 1/2 in minecraft:oak_log');
  });

  test('a place that only starts like the known one is not cut', () {
    expectParts('$file  /  layers › #12 needs blocks/a.json', <Object>['layers', 11], 'Layers 12', 'needs blocks/a.json');
    expectParts('$file  /  layers › #12   Too thin.', <Object>['layers', 1], 'Layers 12', 'Too thin.');
  });
}
