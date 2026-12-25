import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as im;

import 'atlas.dart';
import 'cave_look.dart';
import 'cave_scene.dart';
import 'caves.dart';
import 'counted.dart';
import 'geography.dart';
import 'host.dart';
import 'image_map.dart';
import 'image_preview.dart';
import 'iob.dart';
import 'iris_values.dart';
import 'jigsaw.dart';
import 'materials.dart';
import 'noise.dart';
import 'noise_grid.dart';
import 'pack.dart';
import 'population.dart';
import 'preview.dart';
import 'recipes.dart';
import 'pixels.dart';
import 'region.dart';
import 'resources.dart';
import 'schema.dart';
import 'sketch.dart';
import 'water.dart';

class ResourceImage {
  final Model? object;
  final RegionVolume? volume;
  final Raster? _image;
  final ModelScene? scene;
  final Pixels? frame;
  Raster get image => _image ?? frame!;
  final String title, caption;
  final bool rotate;
  final String? alternate;
  final ({int x,int z,double span})? field;
  final NoiseGrid? samples;

  /// The highest layer of [volume] to show.
  final int? cut;
  ResourceImage(
    this._image,
    this.title,
    this.caption, {
    this.rotate = false,
    this.object,
    this.volume,
    this.alternate,
    this.scene,
    this.frame,
    this.field,
    this.samples,
    this.cut,
  });
}

/// A resource is sampled directly from the draft. It need not be reachable
/// from a dimension or occur in a generated region.
class ResourceRenderer {
  final Pack pack;
  final Atlas atlas;
  final NoiseAtlas noise;
  final int seed, turn;
  final bool alternate, small;

  /// How wide a map or a relief is, for one that is smaller than [small] makes it.
  final int? side;
  final bool interactiveObjects;
  final ({int x,int z,double span})? area;
  final NoiseGrid? cachedNoise;
  final bool exactNoise;
  final CaveScene? cachedCave;

  /// The place a cave is shown in. The region map decides without one.
  final CaveHome? home;
  ResourceRenderer(
    this.pack,
    this.atlas,
    this.noise,
    this.seed, {
    this.turn = 0,
    this.alternate = false,
    this.interactiveObjects = false,
    this.small = false,
    this.side,
    this.area,
    this.cachedNoise,
    this.exactNoise = false,
    this.cachedCave,
    this.home,
  });

  Json? _linked(String path) =>
      pack.files.containsKey(path) ? pack.read(path) : null;
  List<Json> _rows(dynamic items) => items is List
      ? [for (final row in items) ?resolveMaterial(pack, row)]
      : [];

  ResourceImage render(String path) {
    final type = Schemas.forPath(path), key = loadKey(path);
    if (path.endsWith('.iob')) return _object(path, 'Fixed object');
    if (path.endsWith('.png')) {
      final png = PngSource(pack.files[path]!);
      return ResourceImage(
        PngImage(png.bytes),
        'Source image',
        '${png.width} × ${png.height}   ·   ${png.layout}   ·   ${png.depth} bit',
      );
    }
    if (snippetSample(pack, path, seed) case final Model sample) {
      final String kind = type.split('-').last;
      return _model(sample, '${kind[0].toUpperCase()}${kind.substring(1)} sketch');
    }
    final doc = pack.read(path);
    switch (type) {
      case 'dimensions':
      case 'regions':
        final regional = type == 'regions';
        final field=area??(x:0,z:0,span:3072.0);
        final size = side ?? (small ? 160 : 512);
        final map = sketch(
          pack,
          MapRequest(
            alternate ? 'HEIGHT' : 'BIOME',
            region: regional ? key : null,
            size: size,
            x:field.x,z:field.z,scale: field.span / size,
          ),
          seed,
          styles: noise,
          overrides: {if (!regional) pack.dimension: doc},
        );
        return ResourceImage(
          map.image,
          alternate ? 'Height map' : 'Biome map',
          'Estimate   ·   X ${field.x}   Z ${field.z}   ·   ${field.span.round()} blocks',
          field:field,
          alternate: alternate ? 'Biomes' : 'Height',
        );
      case 'biomes':
        final model = alternate
            ? PaletteSample(pack, layersFor(doc, 'layers'), seed, noise: noise).model
            : biomeSketch(pack, doc, seed, noise: noise);
        return _model(
          model,
          alternate ? 'Layers' : 'Biome sketch',
          mode: alternate ? 'Surface' : 'Layers',
        );
      case 'blocks':
        if (doc['block'] is! String) {
          throw const FormatException('Choose a base block.');
        }
        final block = resolveBlock(pack, key);
        if (block.cyclic) {
          throw const FormatException('This block references itself.');
        }
        // Only Minecraft's own blocks have images. A block of a mod is drawn plain.
        final String own = block.id.replaceFirst('minecraft:', '');
        if (!own.contains(':') && !atlas.blocks.contains(own)) {
          throw FormatException('Missing block ${block.id}.');
        }
        return _model(Model()..voxels.add((x:0,y:0,z:0,block:block.key)),
            'Block state',caption:block.key);
      case 'procedural':
        final recipe = Recipe(doc);
        if (recipe.issues.isNotEmpty) {
          throw FormatException(recipe.issues.first);
        }
        return _model(Growth(pack, recipe, seed, 0).model(), 'Growth sketch');
      case 'jigsaw-pieces':
        return _object('objects/${doc["object"]}.iob', 'Jigsaw piece');
      case 'jigsaw-pools':
      case 'structures':
        final replay = JigGraph(pack).sketch(
          type == 'structures' ? doc : {'startPool': key, 'maxDepth': 1},
          seed,
        );
        if (replay.placed.isEmpty) {
          throw FormatException(
            doc['layout'] is Json
                ? 'Open Design to see this layout.'
                : replay.diagnostics.firstOrNull ?? 'No pieces placed. Check the pool or try another seed.',
          );
        }
        final last = replay.steps.length - 1;
        if (alternate) {
          return ResourceImage(
            replay.draw(last),
            'Assembly plan',
            replay.outcome,
            alternate: 'Model',
          );
        }
        final count = math.min(replay.placed.length, small ? 12 : 64);
        return _model(
          replay.model(pack, replay.placed[count - 1]),
          replay.planned ? 'Objects of the layout' : type == 'structures' ? 'Assembly sketch' : 'Pool sample',
          mode: 'Plan',
          caption: '$count of ${counted(replay.placed.length, 'piece')}',
        );
      case 'generators':
      case 'expressions':
      case 'snippet/generator':
      case 'snippet/generator-layer':
      case 'snippet/style':
      case 'snippet/terrain-3d':
        final source = switch (type) {
          'snippet/style' => <String, dynamic>{
            'composite': [
              {'style': doc},
            ],
          },
          'snippet/generator' || 'snippet/generator-layer' => <String, dynamic>{
            'composite': [doc],
          },
          'snippet/terrain-3d' => <String, dynamic>{
            'seed': doc['seed'] ?? IrisTerrain3D.seed,
            'composite': [
              {'style': doc['densityStyle'] ?? IrisTerrain3D.densityStyle},
            ],
            'zoom': numberOr(doc['horizontalScale'], IrisTerrain3D.horizontalScale) / 128,
            'opacity': flagOr(doc['enabled'], IrisTerrain3D.enabled)
                ? numberOr(doc['amplitude'], IrisTerrain3D.amplitude) / 32
                : 0,
          },
          _ => doc,
        };
        final field=area??(x:0,z:0,span:512.0);
        final grid = cachedNoise ?? NoiseSketch(pack, noise, seed).sample(
          NoiseRequest(path, size: side ?? (small ? 224 : 512),x:field.x,z:field.z,span:field.span),
          override: source,
        );
        if (grid.invalid == grid.data.length) {
          throw const FormatException('No finite samples.');
        }
        final range =
            '${grid.min.toStringAsFixed(3)} to ${grid.max.toStringAsFixed(3)}';
        return ResourceImage(
          grid.image(
            relief: !alternate,
            turn: turn,
            colours: grid.min < 0 ? NoiseColours.signed : NoiseColours.terrain,
          ),
          alternate ? 'Noise map' : grid.min==grid.max ? 'Constant field' : exactNoise ? 'Relief' : 'Relief sketch',
          '${grid.min==grid.max ? "Constant ${grid.min.toStringAsFixed(4)}" : range}   ·   X ${field.x}   Z ${field.z}   ·   ${field.span.round()} blocks',
          field:alternate ? field : null,
          samples:grid,
          rotate: !alternate,
          alternate: alternate ? 'Relief' : 'Map',
        );
      case 'caves':
      case 'snippet/cave-profile':
      case 'snippet/cave-field-module':
        return _cave(CaveLook.of(pack, path, home: home)!, 'Cave cutaway');
      case 'image-maps':
        return _imageMap(key);
      case 'snippet/object-placer':
      case 'snippet/procedural-objects':
        final rows = type.endsWith('/object-placer')
            ? [doc]
            : _rows(doc['recipes']);
        final ids = [
          for (final r in rows)
            if (r['place'] is List) ...(r['place'] as List).whereType<String>(),
        ];
        if (ids.isEmpty) throw const FormatException('Add an object to place.');
        final file = targetPath(
          'objects',
          ids[math.Random(seed).nextInt(ids.length)],
        );
        if (file == null || !pack.files.containsKey(file)) {
          throw FormatException('Missing placement model $file.');
        }
        return render(file);
      case 'snippet/decorator':
        if (CaveLook.of(pack, path) case final CaveLook look?) return _cave(look, 'Cave growth');
        final layers = pack.read(pack.dimension)['rockPalette'];
        final sample = <String, dynamic>{
          'layers': [layers ?? IrisDimension.rockPalette],
          'decorators': [doc],
        };
        return _model(biomeSketch(pack, sample, seed, noise: noise), 'Ground cover');
      case 'mods':
      case 'snippet/object-block-replacer':
        final rules = type == 'mods' ? _rows(doc['blockReplacers']) : [doc];
        if (rules.isNotEmpty) return _replacement(rules);
    }
    if (doc['palette'] is List) {
      final String channel = type == 'snippet/deposit' ? 'deposits' : 'layers';
      return _model(PaletteSample(pack, [doc], seed, noise: noise, channel: channel).model, 'Material sample');
    }
    return _rules(type, doc);
  }

  ResourceImage _object(String path, String name) {
    final bytes = pack.files[path];
    if (bytes == null) throw FormatException('Missing model $path.');
    return _model(FixedObject.read(bytes).model, name);
  }

  ResourceImage _model(
    Model model,
    String name, {
    String? mode,
    String? caption,
  }) {
    if (model.voxels.isEmpty) {
      throw const FormatException(
        'No visible blocks. Check the materials and linked objects.',
      );
    }
    final size = model.size;
    if (interactiveObjects) {
      return ResourceImage(null, name,
          caption ?? '${size.width} × ${size.height} × ${size.depth} blocks',
          object: model, alternate: mode);
    }
    final scene = ModelScene(atlas,model,turn);
    final pixels=small ? 520 : 1440;
    final scale=scene.overviewScale(pixels);
    return ResourceImage(
      scale==0 ? model.render(atlas,angle:turn,pixels:pixels) : null,
      name,
      caption ?? '${size.width} × ${size.height} × ${size.depth} blocks',
      scene:scale==0 ? null : scene,
      frame:scale==0 ? null : scene.overview(scale),
      rotate: true,
      alternate: mode,
    );
  }

  ResourceImage _imageMap(String key) {
    final field = ImageField.load(pack, key);
    final bindings = MapBindings(pack.read(pack.dimension));
    final selection = bindings.items
        .where((row) => row['map'] == key)
        .firstOrNull;
    final preview = ImagePreview(
      pack,
      field,
      bindings,
      selection,
      size: side ?? (small ? 160 : 512),
    );
    final source = field.source;
    final caption =
        '${source.width} × ${source.height}   ·   ${field.type.toLowerCase().replaceAll("_", " ")}';
    if (field.heights && !alternate) {
      final n = side ?? (small ? 224 : 512);
      final heights = Float32List(n * n);
      for (int i = 0; i < heights.length; i++) {
        final p = preview.worldAt((i % n + .5) / n, (i ~/ n + .5) / n);
        heights[i] =
            (field.height(p.x, p.z) - field.min) /
            math.max(1, field.max - field.min);
      }
      return ResourceImage(
        NoiseGrid(heights, n).image(relief: true, turn: turn),
        'Height field',
        caption,
        rotate: true,
        alternate: 'Map',
      );
    }
    return ResourceImage(
      alternate && !field.heights ? PngImage(source.bytes) : preview.pixels,
      alternate && !field.heights ? 'Source image' : 'Mapped image',
      caption,
      alternate: field.heights
          ? 'Relief'
          : alternate
          ? 'Map'
          : 'Source image',
    );
  }

  ResourceImage _cave(CaveLook look, String name) {
    final CaveScene scene = cachedCave ?? look.draw(noise, seed);
    final RegionVolume volume = scene.volume;
    final String place = look.at == null ? 'Sketch' : 'Sketch   ·   Y ${scene.y} to ${scene.y + CaveScene.size - 1}';
    if (alternate || !scene.open) {
      return ResourceImage(
        scene.slice(atlas, CavePlane.x, CaveScene.size ~/ 2),
        'Cross section',
        scene.open ? place : 'Solid rock in this sample',
        alternate: scene.open ? 'Cutaway' : null,
      );
    }
    final int cut = volume.floor + scene.roof;
    if (interactiveObjects) return ResourceImage(null, name, place, volume: volume, cut: cut, alternate: 'Section');
    final RegionOrbit orbit = RegionOrbit(volume.renderer(atlas))
      ..pitch = .85
      ..yaw = math.pi * (.25 + turn / 2);
    return ResourceImage(orbit.render(cut: cut), name, place, rotate: true, alternate: 'Section');
  }

  ResourceImage _replacement(List<Json> rules) {
    final scene = Model();
    final random = math.Random(seed);
    for (final (index, rule) in rules.take(6).indexed) {
      final from = _rows(rule['find']);
      final to = _rows(resolveMaterial(pack, rule['replace'])?['palette']);
      if (from.isEmpty || to.isEmpty) continue;
      final total = to.fold<int>(0, (n, row) => n + weightOf(row));
      for (int i = 0; i < 64; i++) {
        final before = from[i % from.length];
        int n = random.nextInt(total);
        final after = random.nextDouble() < numberOr(rule['chance'], IrisObjectReplace.chance)
            ? to.firstWhere((row) => (n -= weightOf(row)) < 0)
            : before;
        scene.voxels.add((
          x: i % 8,
          y: 0,
          z: i ~/ 8 + index * 10,
          block: resolveBlock(
            pack,
            blockWithState(alternate ? before : after),
          ).key,
        ));
      }
    }
    return _model(
      scene,
      alternate ? 'Before' : 'After replacement',
      mode: alternate ? 'After' : 'Before',
    );
  }

  ResourceImage _rules(String type, Json doc) {
    final rows = <(String, String, double?)>[];
    Json? clock;
    var title = 'Settings', caption = 'Configured values';
    String clean(dynamic v) =>
        '$v'.replaceAll('minecraft:', '').replaceAll('_', ' ');
    void add(String label, dynamic value, [double? fraction]) =>
        rows.add((clean(label), clean(value), fraction));
    void drops(Json table) {
      for (final item in _rows(table['loot'])) {
        final rarity = math.max(1, numberOr(item['rarity'], IrisLoot.rarity));
        add(
          '${item['type']}',
          '${item["minAmount"] ?? IrisLoot.minAmount}-${item["maxAmount"] ?? IrisLoot.maxAmount}   1/$rarity',
          1 / rarity,
        );
      }
    }

    void spawns(Json source) {
      clock ??= resolveMaterial(pack, source['timeBlock']);
      for (final group in ['initialSpawns', 'spawns']) {
        for (final item in _rows(source[group])) {
          final entity = _linked('entities/${item['entity']}.json');
          final rarity = math.max(
            1,
            numberOr(item['rarity'], IrisEntitySpawn.rarity),
          );
          add(
            '${entity?['type'] ?? item['entity']}',
            '${item["minSpawns"] ?? IrisEntitySpawn.minSpawns}-${item["maxSpawns"] ?? IrisEntitySpawn.maxSpawns}   ${group == 'spawns' ? '1/$rarity' : 'initial'}',
            1 / rarity,
          );
        }
      }
    }

    switch (type) {
      case 'markers':
        title = 'Marker spawns';
        final keys = doc['spawners'];
        if (keys is List) {
          for (final id in keys) {
            final source = _linked('spawners/$id.json');
            add('Spawner', id);
            if (source != null) spawns(source);
          }
        }
        clock = null;
        caption = 'Group sizes and rarity';
      case 'spawners':
        title = 'Spawn schedule';
        spawns(doc);
        if (doc['spawns'] is List) clock ??= {};
        caption = 'Group sizes and rarity';
      case 'snippet/time-block':
        title = 'Active hours';
        clock = doc;
        caption = 'Highlighted hours are active';
      case 'entities':
        title = 'Entity loadout';
        add('Entity', doc['type'] ?? 'Unset');
        add('Surface', doc['surface'] ?? IrisEntity.surface);
        for (final key in [
          'helmet',
          'chestplate',
          'leggings',
          'boots',
          'mainHand',
          'offHand',
        ]) {
          final item = resolveMaterial(pack, doc[key]);
          if (item != null) {
            add(
              key,
              item['type'],
              1 / math.max(1, numberOr(item['rarity'], IrisLoot.rarity)),
            );
          }
        }
        final tables = resolveMaterial(pack, doc['loot'])?['tables'];
        if (tables is List) {
          for (final id in tables) {
            add('Drop table', id);
            drops(_linked('loot/$id.json') ?? {});
          }
        }
        caption = 'Equipment and linked drops';
      case 'loot':
      case 'snippet/loot':
        title = 'Drop rolls';
        drops(
          type == 'loot'
              ? doc
              : {
                  'loot': [doc],
                },
        );
        caption = 'Amount and rarity per attempt';
    }
    if (rows.isEmpty && clock == null) {
      void visit(dynamic value, String label) {
        if (rows.length >= 24) return;
        if (value is Map) {
          for (final e in value.entries) {
            if (e.key != r'$schema') visit(e.value, '${e.key}');
          }
        } else if (value is List) {
          for (final child in value.take(24)) {
            visit(child, label);
          }
        } else {
          add(
            label,
            value,
            value is bool
                ? (value ? 1 : 0)
                : value is num && value >= 0 && value <= 1
                ? value.toDouble()
                : null,
          );
        }
      }

      visit(doc, '');
      if (rows.isEmpty) {
        throw const FormatException('Add a setting to preview this resource.');
      }
    }
    final visible = rows.take(small ? 5 : 24).toList();
    final header = clock == null ? 0 : 88;
    final canvas = im.Image(
      width: 600,
      height: header + visible.length * 54 + 16,
      numChannels: 4,
    );
    im.ColorRgb8 color(int rgb) =>
        im.ColorRgb8(rgb >> 16, (rgb >> 8) & 255, rgb & 255);
    void rect(int x, int y, int w, int h, int rgb) =>
        fillOpaque(canvas, x, y, x + w - 1, y + h - 1, rgb);
    void text(String s, int x, int y, int rgb) => im.drawString(
      canvas,
      s.length > 18 ? '${s.substring(0, 16)}..' : s,
      x: x,
      y: y,
      font: im.arial24,
      color: color(rgb),
    );
    if (clock case final time?) {
      final start = numberOr(time['startHour'], IrisTimeBlock.startHour),
          end = numberOr(time['endHour'], IrisTimeBlock.endHour);
      for (int h = 0; h < 24; h++) {
        final x = 12 + h * 24;
        if (h % 6 == 0) text('$h:00', x, 8, 0xc7d4e0);
        rect(x, 45, 21, 29, activeHour(start, end, h) ? 0x64b8ab : 0x404754);
      }
    }
    for (final (i, row) in visible.indexed) {
      final y = header + 8 + i * 54;
      rect(0, y, 600, 52, i.isEven ? 0x292d33 : 0x22262c);
      text(row.$1, 14, y + 7, 0xdde3ed);
      text(row.$2, 320, y + 7, 0x9cc2ff);
      if (row.$3 case final fraction? when fraction > 0) {
        rect(
          14,
          y + 43,
          math.max(1, (572 * fraction.clamp(0, 1)).round()),
          5,
          0x62afa8,
        );
      }
    }
    return ResourceImage(
      Pixels.of(canvas),
      title,
      rows.length > visible.length
          ? 'First ${visible.length} of ${rows.length}'
          : caption,
    );
  }
}
