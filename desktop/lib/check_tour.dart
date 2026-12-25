import 'package:flutter/widgets.dart';
import 'package:iris_studio/atlas.dart' show Json;
import 'package:iris_studio/iris_data.dart' show NoiseStyle;
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/pack_kinds.dart';
import 'package:iris_studio/resources.dart';
import 'package:iris_studio/schema.dart';
import 'package:iris_studio/view_list.dart';

import 'check_walk.dart';

/// The ways that people take through Studio: from a picture to its design and back, from the
/// noise atlas to a mix of two noises, and out of Studio with a house and a piece of land.
class CheckTour {
  final CheckWalk _walk;
  final Pack _pack;
  final PackNames _names;
  final List<NoiseStyle> _styles;
  CheckTour(this._walk, Schemas schemas, this._pack)
    : _names = PackInspector(schemas).index(_pack).names,
      _styles = schemas.values.noiseStyles;

  Future<void> run(String folder) async {
    for (final PackKind kind in <PackKind>[PackKind.castles, PackKind.dungeons]) {
      await _walk.part('$folder/${kind.noun}', () => _structure('$folder/${kind.noun}', kind));
    }
    await _walk.part('$folder/noise', () => _noise('$folder/noise'));
    await _walk.part('$folder/house', () => _house('$folder/house'));
    await _walk.part('$folder/land', () => _land('$folder/land'));
  }

  Future<void> _open(String view, String thing) async {
    _walk.key(viewNamed(view)!.key);
    await _walk.wait();
    if (_walk.named('Choose from $view').isNotEmpty) await _walk.press('Choose from $view');
    await _walk.type('Search ${view.toLowerCase()}', thing);
    await _walk.press(thing);
  }

  Future<void> _structure(String picture, PackKind kind) async {
    final String file = _pack.files.keys.firstWhere((String file) => _names.kindOf(file) == kind);
    final String name = _names.of(file).full;
    await _open('Structures', name);
    await _walk.look(picture);
    await _walk.press('Edit in Pack');
    await _walk.look('$picture-pack');
    if (_walk.named('Back to Pack').isEmpty || _walk.named('Search ${kind.title.toLowerCase()}').isEmpty) {
      _walk.problem('$picture-pack: the list beside $name does not show ${kind.title}');
    }
    await _walk.press('Show in Views');
    await _walk.look('$picture-back');
  }

  Future<void> _noise(String picture) async {
    final NoiseStyle first = _styles.first, second = _styles.firstWhere((NoiseStyle style) => style.family != first.family);
    _walk.key(viewNamed(noiseView)!.key);
    await _walk.wait();
    // A narrow window shows the noise of the last visit instead of the atlas.
    if (_walk.named('Back').isNotEmpty) await _walk.press('Back');
    await _walk.type('Search noise', first.id);
    if (_walk.named('All').isNotEmpty) await _walk.press('All');
    await _walk.press(first.id);
    await _walk.look(picture);
    await _walk.press('New noise design');
    await _walk.look('$picture-new');
    await _walk.press('Create');
    await _walk.look('$picture-design');
    await _walk.press('Add noise');
    await _walk.type('Search choices', second.id);
    await _walk.look('$picture-choice');
    await _walk.press(second.id);
    await _walk.look('$picture-mix');
    await _walk.press('Show in Views');
    await _walk.look('$picture-back');
  }

  Future<void> _house(String picture) async {
    bool furnished(Object? value) => switch (value) {
      {'building': {'rooms': [_, ...]}} => true,
      final Map<dynamic, dynamic> map => map.values.any(furnished),
      final List<dynamic> list => list.any(furnished),
      _ => false,
    };
    final String? file = _pack.files.keys.where((String file) {
      if (_names.kindOf(file) != PackKind.recipes) return false;
      final Json doc = _pack.read(file);
      return furnished(doc['parts']);
    }).firstOrNull;
    if (file == null) return;
    await _open('Objects', '${_names.titleOf(file)} #0');
    await _walk.look('$picture-sketch');
    await _walk.press('Generate variants');
    await _walk.look(picture);
    await _save(picture);
  }

  Future<void> _land(String picture) async {
    _walk.key(viewNamed(regionView)!.key);
    await _walk.look(picture);
    // Each handle is at the end of its bar.
    final Rect x = _walk.at('X range'), y = _walk.at('Region slice'), z = _walk.at('Z range');
    const double handle = 12;
    await _walk.drag(Offset(x.right - 18, x.center.dy), Offset(x.left + x.width * .24, x.center.dy));
    await _walk.drag(Offset(z.center.dx, z.top + handle), Offset(z.center.dx, z.bottom - z.height * .24));
    await _walk.drag(Offset(y.center.dx, y.bottom - handle), Offset(y.center.dx, y.bottom - y.height * .3));
    await _walk.press('Frame selection');
    await _walk.look('$picture-cut');
    await _save('$picture-cut');
  }

  Future<void> _save(String picture) async {
    for (final String format in <String>['Schematic', 'Iris object']) {
      await _walk.press('Download');
      if (format == 'Schematic') await _walk.shot('$picture-menu');
      await _walk.press(format);
      await _walk.settled();
    }
  }
}
