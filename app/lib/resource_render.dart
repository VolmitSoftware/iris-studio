import 'dart:math' as math;
import 'dart:typed_data';

import 'atlas.dart';
import 'block_request.dart';
import 'cave_look.dart';
import 'cave_scene.dart';
import 'caves.dart';
import 'counted.dart';
import 'host.dart';
import 'image_map.dart';
import 'image_preview.dart';
import 'iob.dart';
import 'iris_values.dart';
import 'layout_objects.dart';
import 'materials.dart';
import 'noise_grid.dart';
import 'object_doors.dart';
import 'object_markers.dart';
import 'pack.dart';
import 'preview.dart';
import 'preview_inputs.dart';
import 'recipes.dart';
import 'pixels.dart';
import 'region.dart';
import 'resources.dart';
import 'rule_table.dart';
import 'schema.dart';
import 'sketches.dart';
import 'structure_replay.dart';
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

  /// The values that [image] is a picture of.
  final RuleTable? table;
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
    this.table,
  });
}

/// A resource is sampled directly from the draft. It need not be reachable
/// from a dimension or occur in a generated region.
class ResourceRenderer {
  final PackTrace pack;
  final Atlas atlas;
  final Sketches sketches;
  final int seed, turn;
  final bool alternate, small;

  /// How wide a map or a relief is, for one that is smaller than [small] makes it.
  final int? side;
  final bool interactiveObjects;
  final ({int x,int z,double span})? area;

  /// The samples of a noise that needs a world.
  final NoiseGrid? samples;

  /// The place a cave is shown in. The region map decides without one.
  final CaveHome? home;
  ResourceRenderer(
    Pack pack,
    this.atlas,
    this.sketches,
    this.seed, {
    this.turn = 0,
    this.alternate = false,
    this.interactiveObjects = false,
    this.small = false,
    this.side,
    this.area,
    this.samples,
    this.home,
  }) : pack = PackTrace(pack);

  /// The document of [path] for a job. What a job gets cannot note its reads.
  Json _whole(String path) {
    pack.use(<String>[path]);
    return pack.source.read(path);
  }

  CaveLook? _look(String path) {
    final CaveLook? look = CaveLook.of(pack.source, path, home: home);
    // A cave can have its profile in another file.
    look?.cave == null ? pack.use(<String>[path]) : CaveLook.of(pack, path);
    return look;
  }

  List<Json> _rows(dynamic items) => items is List
      ? [for (final row in items) ?resolveMaterial(pack, row)]
      : [];

  SketchJob<ResourceImage> render(String path) =>
      SketchSteps.job((SketchSteps steps) => _render(steps, path), reads: pack);

  Future<ResourceImage> _render(SketchSteps steps, String path) async {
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
        final WorldMap map = await steps(sketches.map(
          regional ? pack.source : pack.source.edit(const <String, Uint8List?>{}, key: key),
          seed,
          MapRequest(
            alternate ? 'HEIGHT' : 'BIOME',
            region: regional ? key : null,
            size: size,
            x:field.x,z:field.z,scale: field.span / size,
          ),
        ));
        return ResourceImage(
          map.image,
          alternate ? 'Height map' : 'Biome map',
          '${map.source}   ·   X ${field.x}   Z ${field.z}   ·   ${field.span.round()} blocks',
          field:field,
          alternate: alternate ? 'Biomes' : 'Height',
        );
      case 'biomes':
        final BlockRequest request =
            alternate ? BlockRequest.layers(layersFor(doc, 'layers')) : BlockRequest.ground(_whole(path));
        return _model(
          (await steps(sketches.blocks(pack.source, seed, request))).model,
          alternate ? 'Layers' : 'Surface',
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
        if (!own.contains(':') && !atlas.knows(own)) {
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
      case doorType:
        final String object = partnerOf(path)!;
        final Uint8List? bytes = pack.files[object];
        if (bytes == null) throw FormatException('Missing model $object.');
        final ObjectSize size = sizeOf(pack, object)!;
        final List<ObjectDoor> doors = <ObjectDoor>[for (final ListedDoor listed in listedDoors(pack, doc[doorType])) listed.door];
        final List<BlockMarker> markers = <BlockMarker>[for (final ListedMarker listed in listedMarkers(pack, doc[markerType])) listed.marker];
        return _model(
          markedBlocks(markedDoors(FixedObject.read(bytes).model, size, doors), size, markers, bytes),
          'Doors',
          caption: <String>[
            if (doors.isNotEmpty || markers.isEmpty) counted(doors.length, 'door'),
            if (markers.isNotEmpty) counted(markers.length, 'marker'),
          ].join('  ·  '),
        );
      case 'structures':
        final Object? layout = doc['layout'];
        if (layout is! Json) throw const FormatException('No layout');
        final StructureReplay sketch = LayoutObjects(pack).sketch(layout, seed);
        final int objects = sketch.steps.length;
        if (objects == 0) throw const FormatException('Open Design to see this layout.');
        if (alternate) {
          return ResourceImage(
            sketch.draw(objects - 1),
            'Layout plan',
            sketch.outcome,
            alternate: 'Model',
          );
        }
        final int count = small ? math.min(objects, 12) : objects;
        return _model(
          sketch.model(count - 1),
          'Objects of the layout',
          mode: 'Plan',
          caption: '$count of ${counted(objects, 'object')}',
        );
      case 'generators':
      case 'expressions':
      case 'snippet/generator':
      case 'snippet/generator-layer':
      case 'snippet/style':
      case 'snippet/terrain-3d':
        final Json own = _whole(path);
        final Json? source = switch (type) {
          'snippet/style' => <String, dynamic>{
            'composite': [
              {'style': own},
            ],
          },
          'snippet/generator' || 'snippet/generator-layer' => <String, dynamic>{
            'composite': [own],
          },
          'snippet/terrain-3d' => <String, dynamic>{
            'seed': own['seed'] ?? IrisTerrain3D.seed,
            'composite': [
              {'style': own['densityStyle'] ?? IrisTerrain3D.densityStyle},
            ],
            'zoom': numberOr(own['horizontalScale'], IrisTerrain3D.horizontalScale) / 128,
            'opacity': flagOr(own['enabled'], IrisTerrain3D.enabled)
                ? numberOr(own['amplitude'], IrisTerrain3D.amplitude) / 32
                : 0,
          },
          _ => null,
        };
        final field=area??(x:0,z:0,span:512.0);
        final NoiseGrid grid = samples ?? await steps(sketches.noise(
          pack.source,
          seed,
          NoiseRequest(path, size: side ?? (small ? 224 : 512),x:field.x,z:field.z,span:field.span),
          override: source,
        ));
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
          alternate ? 'Noise map' : grid.min==grid.max ? 'Constant field' : 'Relief',
          '${grid.min==grid.max ? "Constant ${grid.min.toStringAsFixed(4)}" : range}   ·   X ${field.x}   Z ${field.z}   ·   ${field.span.round()} blocks',
          field:alternate ? field : null,
          samples:grid,
          rotate: !alternate,
          alternate: alternate ? 'Relief' : 'Map',
        );
      case 'caves':
      case 'snippet/cave-profile':
      case 'snippet/cave-field-module':
        return _cave(steps, _look(path)!, 'Cave cutaway');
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
        return _render(steps, file);
      case 'snippet/decorator':
        if (_look(path) case final CaveLook look?) return _cave(steps, look, 'Cave growth');
        final layers = pack.read(pack.dimension)['rockPalette'];
        final sample = <String, dynamic>{
          'layers': [layers ?? IrisDimension.rockPalette],
          'decorators': [_whole(path)],
        };
        return _model((await steps(sketches.blocks(pack.source, seed, BlockRequest.ground(sample)))).model, 'Ground cover');
      case 'snippet/object-block-replacer':
        return _replacement(doc);
    }
    if (doc['palette'] is List) {
      final String channel = type == 'snippet/deposit' ? 'deposits' : 'layers';
      final BlockRequest request = BlockRequest.layers(<dynamic>[_whole(path)], channel: channel);
      return _model((await steps(sketches.blocks(pack.source, seed, request))).model, 'Material sample');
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

  Future<ResourceImage> _cave(SketchSteps steps, CaveLook look, String name) async {
    final CaveScene scene = await steps(look.job(sketches, seed));
    final RegionVolume volume = scene.volume;
    final String place = look.cave == null
        ? 'Sketched room'
        : 'Iris shape, sketched blocks   ·   Y ${scene.y} to ${scene.y + CaveScene.size - 1}';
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

  ResourceImage _replacement(Json rule) {
    final Model scene = Model();
    final math.Random random = math.Random(seed);
    final List<Json> from = _rows(rule['find']);
    final List<Json> to = _rows(resolveMaterial(pack, rule['replace'])?['palette']);
    if (from.isNotEmpty && to.isNotEmpty) {
      final int total = to.fold<int>(0, (int n, Json row) => n + weightOf(row));
      for (int i = 0; i < 64; i++) {
        final Json before = from[i % from.length];
        int n = random.nextInt(total);
        final Json after = random.nextDouble() < numberOr(rule['chance'], IrisObjectReplace.chance)
            ? to.firstWhere((Json row) => (n -= weightOf(row)) < 0)
            : before;
        scene.voxels.add((
          x: i % 8,
          y: 0,
          z: i ~/ 8,
          block: resolveBlock(pack, blockWithState(alternate ? before : after)).key,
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
    const int most = 24;
    final RuleTable table = RuleTable.of(pack, type, doc);
    final int count = table.rows.length;
    return ResourceImage(table.picture(most, atlas), table.title, count > most ? 'First $most of $count' : '', table: table);
  }
}
