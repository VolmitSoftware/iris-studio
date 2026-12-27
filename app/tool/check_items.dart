import 'dart:convert';
import 'dart:io';

import 'package:iris_studio/atlas.dart';
import 'package:iris_studio/bundle_io.dart';
import 'package:iris_studio/loot_chests.dart';
import 'package:iris_studio/mojang_io.dart';
import 'package:iris_studio/pixels.dart';
import 'package:iris_studio/schema.dart';
import 'package:iris_studio/setting_options.dart';

/// Lists the items without a picture among all of Minecraft and among those that the given packs use.
/// Studio draws the items of a pack onto one sheet each when the first argument is --sheets=FOLDER.
Future<void> main(List<String> args) async {
  final String? sheets = args.firstOrNull?.startsWith('--sheets=') ?? false ? args.first.substring(9) : null;
  final Atlas atlas = await repositoryAtlas('..');
  final Schemas schemas = Schemas(repositoryBundle('..', 'iris/editor'));
  void check(String name, Set<ItemFace> faces) {
    final List<ItemFace> order = faces.toList()..sort((ItemFace a, ItemFace b) => '$a'.compareTo('$b'));
    final List<String> missing = <String>[for (final ItemFace face in order) if (atlas.item(face) == null) face.name];
    stdout.writeln('$name: ${order.length} items, ${missing.length} without a picture');
    missing.forEach(stdout.writeln);
    if (sheets != null) File('$sheets/$name.png').writeAsBytesSync(_sheet(atlas, order).png());
  }

  check('minecraft', <ItemFace>{for (final dynamic item in schemas.values.registry('item').items) itemFace(item.key as String)});
  for (final String pack in args.skip(sheets == null ? 0 : 1)) {
    check(pack.split('/').last, <ItemFace>{
      for (final File file in Directory(pack).listSync(recursive: true, followLinks: false).whereType<File>())
        if (file.path.endsWith('.json') && !file.path.contains('/.')) ..._used(schemas, pack, file),
    });
  }
}

Iterable<ItemFace> _used(Schemas schemas, String pack, File file) {
  final Object? document = jsonDecode(file.readAsStringSync());
  final Set<ItemFace> found = <ItemFace>{};
  void visit(Json node, Object? value) {
    if (value is! Json && value is! List<dynamic>) return;
    final Setting form = schemas.resolve(node, value);
    if (value case final Json entry) {
      for (final MapEntry<String, dynamic>(:String key, value: Object? child) in entry.entries) {
        final Json property = schemas.property(form, key);
        if (child is String && (schemas.resolve(property, child).options?.items ?? false)) found.add(lootFace(entry));
        visit(property, child);
      }
    } else {
      for (final Object? child in value! as List<dynamic>) {
        visit(schemas.property(form, 0), child);
      }
    }
  }

  visit(schemas.root(Schemas.forPath(file.path.substring(pack.length + 1)), document), document);
  return found;
}

Pixels _sheet(Atlas atlas, List<ItemFace> items) {
  const int columns = 24, cell = 72;
  final Pixels sheet = Pixels(columns * cell, (items.length / columns).ceil() * cell);
  sheet.rgba.fillRange(0, sheet.rgba.length, 0xff8b8b8b);
  for (final (int i, ItemFace item) in items.indexed) {
    final Pixels? picture = atlas.item(item);
    if (picture == null) continue;
    sheet.draw(picture, i % columns * cell + (cell - picture.width) ~/ 2, i ~/ columns * cell + (cell - picture.height) ~/ 2);
  }
  return sheet;
}
