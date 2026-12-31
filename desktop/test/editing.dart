import 'dart:typed_data';

import 'package:flutter/semantics.dart';
import 'package:flutter/widgets.dart' hide Path;
import 'package:image/image.dart' as im;
import 'package:iris_studio/atlas.dart' show Json;
import 'package:iris_studio/host.dart' show Report;
import 'package:iris_studio/iob.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/preview.dart' show Model, Voxel;
import 'package:iris_studio/surface.dart';

import 'desk.dart';
import 'desktop_widgets.dart';

class _TestWindow extends PaneWindow {
  @override
  Future<bool> open(String title, double width, double height) async => true;
  @override
  void close() {}
}

class EditingHost extends DeskHost {
  EditingHost() {
    assembly = _boxes;
  }
  @override
  bool get canDetachRegion => true;
  @override
  PaneWindow createPaneWindow() => _TestWindow();
  @override
  Future<bool> save(String name, Uint8List data) async => true;
  @override
  Future<List<Model>> models(Pack pack, String key, {int? seed, double? decay, Report? report}) async =>
      <Model>[for (int i = 0; i < 6; i++) ...await super.models(pack, key)];
}

/// Studio with a pack that a test looks at from the outside.
class EditingDesk extends Desk {
  EditingDesk(super.tester, {super.engine, EditingHost? host}) : super(host: host ?? EditingHost());

  Future<void> openAll(Map<String, Object> files, {Size size = const Size(1700, 3200)}) {
    final MapEntry<String, Object> first = files.entries.first;
    return open(first.key, first.value, others: <String, Object>{...files}..remove(first.key), size: size);
  }

  /// The names of everything on screen that can be used, and of what is switched off.
  Set<String> get controls {
    final Set<String> found = <String>{};
    for (final Widget widget in tester.allWidgets) {
      if (widget is Semantics) {
        final SemanticsProperties it = widget.properties;
        final bool used = (it.button ?? it.textField ?? it.slider ?? it.link ?? false) ||
            it.toggled != null || it.checked != null || it.selected != null || it.onTap != null || it.onIncrease != null;
        if (used && (it.label ?? '').isNotEmpty) found.add(it.label!);
        if ((it.tooltip ?? '').isNotEmpty) found.add(it.tooltip!);
      } else if (widget is RichText) {
        found.add(widget.text.toPlainText());
      }
    }
    return found;
  }
}

typedef Editing = ({
  String name,

  /// The tab of the Design tab, where a file has several editors.
  String part,
  String file,

  /// What to press, one after the other, to see all controls.
  List<String> steps,
});

const String _dimension = 'dimensions/test.json';
const String _biome = 'biomes/meadow.json', _grotto = 'biomes/grotto.json', _region = 'regions/hills.json';
const Json _stone = <String, dynamic>{'block': 'minecraft:stone'};
const Json _layer = <String, dynamic>{
  'palette': <Json>[_stone, <String, dynamic>{'block': 'minecraft:andesite', 'weight': 2}],
  'minHeight': 2,
  'maxHeight': 4,
};

const Json _hydrology = <String, dynamic>{
  'enabled': true,
  'tiers': <Json>[
    <String, dynamic>{'name': 'brook', 'edge': 'LINE'},
    <String, dynamic>{
      'name': 'river',
      'edge': 'CONTOUR',
      'meander': <String, dynamic>{'shape': 'WINDING'},
      'materials': <String, dynamic>{
        'bed': <String, dynamic>{'palette': <Json>[_stone]},
        'rock': <String, dynamic>{'palette': <Json>[_stone]},
      },
      'riverbed': <String, dynamic>{'enabled': true},
      'valley': <String, dynamic>{'enabled': true},
      'bars': <String, dynamic>{'enabled': true},
      'rocks': <String, dynamic>{'enabled': true},
      'falls': <String, dynamic>{'enabled': true},
    },
  ],
  'fluids': <Json>[
    <String, dynamic>{'name': 'water', 'palette': <String, dynamic>{'palette': <Json>[<String, dynamic>{'block': 'minecraft:water'}]}},
    <String, dynamic>{'name': 'lava', 'seam': 'crust', 'palette': <String, dynamic>{'palette': <Json>[<String, dynamic>{'block': 'minecraft:lava'}]}},
    <String, dynamic>{'name': 'crust', 'palette': <String, dynamic>{'palette': <Json>[<String, dynamic>{'block': 'minecraft:obsidian'}]}},
  ],
  'ponds': <String, dynamic>{
    'decorators': <Json>[<String, dynamic>{'palette': <Json>[<String, dynamic>{'block': 'minecraft:lily_pad'}]}],
  },
  'underground': <String, dynamic>{
    'cavePools': <String, dynamic>{'enabled': true, 'deepFluid': 'lava', 'deepFluidMaxY': -20},
  },
};

const Json _caveWater = <String, dynamic>{
  'rainfall': 2,
  'fluid': 'water',
  'cavePools': <String, dynamic>{
    'density': .4,
    'cut': 2,
    'bed': <String, dynamic>{'palette': <Json>[_stone]},
    'rim': <String, dynamic>{'palette': <Json>[_stone, _stone]},
    'crust': <String, dynamic>{'palette': <Json>[_stone]},
  },
  'crevasses': <String, dynamic>{
    'chance': .5,
    'lid': <String, dynamic>{'palette': <Json>[_stone]},
    'bottom': <String, dynamic>{'fluid': 'lava'},
  },
};

const Json _hall = <String, dynamic>{
  'depth': <String, dynamic>{'min': -48, 'max': 30},
  'seed': 5,
  'cavern': <String, dynamic>{
    'size': <String, dynamic>{'min': 40, 'max': 80},
    'pillars': <String, dynamic>{
      'forms': <Json>[<String, dynamic>{'shape': 'COLUMN'}, <String, dynamic>{'shape': 'HOURGLASS', 'thickness': 4}],
      'biome': 'grotto',
    },
  },
  'tunnel': <String, dynamic>{'width': 6, 'height': 5, 'coverage': <String, dynamic>{'share': .5}},
};
const Json _module = <String, dynamic>{'style': <String, dynamic>{'style': 'SIMPLEX'}, 'weight': .5};
const Json _profile = <String, dynamic>{'modules': <Json>[_module]};

/// What Iris would answer for a structure of two boxes.
const Json _boxes = <String, dynamic>{
  'replay': <String, dynamic>{
    'outcome': 'COMPLETE · 2 pieces',
    'refusals': <dynamic>[],
    'steps': <Json>[
      <String, dynamic>{'key': 'box', 'bounds': <String, dynamic>{'minX': 0, 'minY': 0, 'minZ': 0, 'maxX': 0, 'maxY': 2, 'maxZ': 0}},
      <String, dynamic>{'key': 'box', 'bounds': <String, dynamic>{'minX': 6, 'minY': 0, 'minZ': 0, 'maxX': 6, 'maxY': 2, 'maxZ': 0}},
    ],
  },
  'transforms': <Json>[
    <String, dynamic>{'x': 0, 'y': 0, 'z': 0, 'north': 'NORTH_NEGATIVE_Z', 'object': 'box', 'model': 0},
    <String, dynamic>{'x': 6, 'y': 0, 'z': 0, 'north': 'EAST_POSITIVE_X', 'object': 'box', 'model': 0},
  ],
  'models': <Json>[
    <String, dynamic>{'palette': <String>['minecraft:stone'], 'voxels': <int>[0, 0, 0, 0, 0, 1, 0, 0, 0, 2, 0, 0]},
  ],
  'floors': <int>[],
  'ground': <String, dynamic>{'palette': <String>['minecraft:dirt_path'], 'voxels': <int>[3, 0, 0, 0]},
  'land': <String, dynamic>{'palette': <String>['minecraft:grass_block'], 'voxels': <int>[3, 0, 1, 0]},
};

final Uint8List _box = encodeFixedObject(3, 3, 3, <Voxel>[
  for (int i = 0; i < 27; i++) (x: i % 3 - 1, y: i ~/ 3 % 3 - 1, z: i ~/ 9 - 1, block: i.isEven ? 'minecraft:stone' : 'minecraft:oak_planks'),
]);

Uint8List _png(int channels) {
  final im.Image image = im.Image(width: 8, height: 8, numChannels: channels);
  for (final im.Pixel pixel in image) {
    pixel.setRgb(pixel.x < 4 ? 200 : 20, 80, 40);
  }
  return im.encodePng(image);
}

/// One pack with a file for every editor, filled so that each control has a reason to show.
Map<String, Object> editingPack() => <String, Object>{
  _dimension: <String, dynamic>{
    'name': 'Test',
    'regions': <String>['hills'],
    'fluidHeight': 63,
    'rockPalette': _layer,
    'fluidPalette': <String, dynamic>{'palette': <Json>[<String, dynamic>{'block': 'minecraft:water'}]},
    'hydrology': _hydrology,
    'structures': <Json>[<String, dynamic>{'structures': <String>['vault'], 'distribution': 'DENSITY'}],
    'imageMaps': <Json>[
      <String, dynamic>{'key': 'paint', 'map': 'colors', 'application': 'SURFACE_BLOCK', 'masks': <Json>[<String, dynamic>{'map': 'edge'}]},
      <String, dynamic>{'key': 'edge', 'map': 'mask', 'application': 'MASK'},
    ],
  },
  _region: <String, dynamic>{
    'name': 'Hills',
    'landBiomes': <String>['meadow'],
    'seaBiomes': <String>['meadow'],
    'shoreBiomes': <String>['meadow'],
    'caveBiomes': <String>['grotto'],
    'hydrologyPolicy': _caveWater,
  },
  _biome: <String, dynamic>{
    'name': 'Meadow',
    'derivative': 'minecraft:plains',
    'layers': <Json>[_layer, _layer, _layer],
    'seaLayers': <Json>[_layer],
    'wall': _layer,
    'generators': <Json>[<String, dynamic>{'generator': 'terrain', 'min': 2, 'max': 8}],
    'children': <String>['grotto'],
    'decorators': <Json>[<String, dynamic>{'palette': <Json>[<String, dynamic>{'block': 'minecraft:short_grass'}]}],
    'objects': <Json>[<String, dynamic>{'place': <String>['procedural/oak'], 'chance': .5, 'density': 1}],
    'hydrologyPolicy': _caveWater,
  },
  _grotto: <String, dynamic>{
    'name': 'Grotto',
    'derivative': 'minecraft:lush_caves',
    'layers': <Json>[_layer],
    'caveCeilingLayers': <Json>[_layer],
    'caves': <String>['hall'],
    'hydrologyPolicy': _caveWater,
  },
  'snippet/biome-palette/soil.json': _layer,
  'snippet/palette/mix.json': const <String, dynamic>{'palette': <Json>[_stone]},
  'caves/hall.json': _hall,
  'caves/web.json': const <String, dynamic>{'noise': _profile},
  'snippet/cave-profile/wide.json': _profile,
  'snippet/cave-field-module/worm.json': _module,
  'objects/box.iob': _box,
  'objects/mast.iob': _box,
  'procedural/oak.json': const <String, dynamic>{
    'variants': 6,
    'materials': <Json>[
      <String, dynamic>{'role': 'wood', 'block': 'minecraft:oak_log'},
      <String, dynamic>{'role': 'leaf', 'block': 'minecraft:oak_leaves'},
    ],
    'params': <Json>[<String, dynamic>{'name': 'tall', 'min': 4, 'max': 8}],
    'themes': <Json>[
      <String, dynamic>{'name': 'old', 'materials': <Json>[<String, dynamic>{'role': 'wood', 'block': 'minecraft:spruce_log'}]},
    ],
    'parts': <Json>[
      <String, dynamic>{
        'role': 'wood',
        'stem': <String, dynamic>{'length': 6},
        'children': <Json>[<String, dynamic>{'role': 'leaf', 'blob': <String, dynamic>{'radius': 2}}],
      },
    ],
  },
  'snippet/procedural-drawing/hut.json': const <String, dynamic>{
    'legend': <Json>[<String, dynamic>{'symbol': '#', 'role': 'wall', 'block': 'minecraft:stone'}],
    'layers': <Json>[<String, dynamic>{'rows': <String>['###', '# #', '###'], 'count': 2}],
  },
  'structures/vault.json': const <String, dynamic>{
    'maxSizeChunks': 4,
    'layout': <String, dynamic>{
      'site': <String, dynamic>{'center': <Json>[<String, dynamic>{'place': <String>['box'], 'sink': 1}]},
    },
  },
  'structures/village.json': const <String, dynamic>{
    'layout': <String, dynamic>{
      'town': <String, dynamic>{'buildings': <Json>[<String, dynamic>{'place': <String>['procedural/oak']}]},
    },
  },
  'images/paint.png': _png(3),
  'images/edge.png': _png(1),
  'image-maps/colors.json': const <String, dynamic>{
    'source': 'paint', 'type': 'COLOR_MAP', 'sampling': 'NEAREST', 'colors': <String, dynamic>{'#C85028': 'minecraft:stone'},
  },
  'image-maps/mask.json': const <String, dynamic>{'source': 'edge', 'type': 'BINARY_MASK', 'sampling': 'NEAREST'},
  'image-maps/hills.json': const <String, dynamic>{'source': 'edge', 'type': 'GRAYSCALE_HEIGHT', 'minimumHeight': 0, 'maximumHeight': 90},
  'generators/terrain.json': const <String, dynamic>{'zoom': 1, 'composite': <Json>[<String, dynamic>{'zoom': 20}]},
  'expressions/swell.json': const <String, dynamic>{
    'variables': <Json>[<String, dynamic>{'name': 'waves', 'styleValue': <String, dynamic>{'style': 'FRACTAL_BILLOW_SIMPLEX', 'zoom': 2.25, 'octaves': 12}}],
    'expression': 'waves * 0.5',
  },
};

/// Every editor, with the presses that lead through all of it.
const List<Editing> editings = <Editing>[
  (name: 'Water of a dimension', part: 'Water', file: _dimension, steps: <String>[
    'Climate', 'Channels', 'river', 'Ponds', 'Coasts', 'Caves', 'Cave pools', 'Crevasses', 'Fluids', 'Policy',
    'Map', 'Region caves', '3D', 'Pond', 'Channel', 'Cave room',
  ]),
  (name: 'Water of a region', part: 'Water', file: _region, steps: <String>['Policy', 'Cave pools', 'Crevasses', 'Map']),
  (name: 'Water of a biome', part: 'Water', file: _biome, steps: <String>['Cave pools', 'Crevasses', 'Policy']),
  (name: 'Water of a cave biome', part: 'Water', file: _grotto, steps: <String>['Crevasses', 'Policy', 'Cave pools']),
  (name: 'Palettes of a dimension', part: 'Materials', file: _dimension, steps: <String>['Fluid', 'Base rock']),
  (name: 'Palettes of a biome', part: 'Materials', file: _biome, steps: <String>[
    'Layer 2', 'Sea water', 'Cave ceiling', 'Walls', 'Slabs', 'Surface',
  ]),
  (name: 'Palettes of a cave biome', part: 'Materials', file: _grotto, steps: <String>['Cave ceiling']),
  (name: 'Biome palette', part: '', file: 'snippet/biome-palette/soil.json', steps: <String>[]),
  (name: 'Palette', part: '', file: 'snippet/palette/mix.json', steps: <String>[]),
  (name: 'Cave', part: '', file: 'caves/hall.json', steps: <String>[
    'Settings of form 1', 'Settings of form 2', 'Limits', 'Fluids', 'Position', 'Geometry', 'Biome', 'Across Z', 'From above', '3D cutaway', 'Shape',
  ]),
  (name: 'Noise cave', part: '', file: 'caves/web.json', steps: <String>['Modules', 'Position', 'Profile']),
  (name: 'Cave profile', part: '', file: 'snippet/cave-profile/wide.json', steps: <String>['Modules', 'Position', 'Profile']),
  (name: 'Cave module', part: '', file: 'snippet/cave-field-module/worm.json', steps: <String>['Position', 'Next sample', 'Module']),
  (name: 'Object', part: '', file: 'objects/box.iob', steps: <String>['Highlight minecraft:stone']),
  (name: 'Procedural object', part: '', file: 'procedural/oak.json', steps: <String>[
    'Materials', 'Params', 'Themes', 'Variants', 'Place', 'Part', 'Graph', 'Subtree', 'Parts', 'Whole model', 'Variant 2', 'Next variants', 'Generate variants',
  ]),
  (name: 'Drawing', part: '', file: 'snippet/procedural-drawing/hut.json', steps: <String>[
    'Add layer', 'Layer below', 'Layer above', 'Duplicate layer', 'Remove layer', 'Add symbol', 'Change character', 'Pick symbol', 'Erase',
  ]),
  (name: 'Site', part: '', file: 'structures/vault.json', steps: <String>[
    'Textured model', 'Cutaway', 'Previous', 'Footprint', 'Placement', 'Structure',
  ]),
  (name: 'Town', part: '', file: 'structures/village.json', steps: <String>['Placement', 'Structure']),
  (name: 'Color map', part: '', file: 'image-maps/colors.json', steps: <String>['Position', 'Legend', 'Bindings', 'Map']),
  (name: 'Mask', part: '', file: 'image-maps/mask.json', steps: <String>['Bindings']),
  (name: 'Height map', part: '', file: 'image-maps/hills.json', steps: <String>['3D', '2D']),
  (name: 'Image', part: '', file: 'images/paint.png', steps: <String>[]),
  (name: 'Geography of a dimension', part: 'Geography', file: _dimension, steps: <String>['Preview Biome map', 'Preview Region map']),
  (name: 'Geography of a region', part: 'Geography', file: _region, steps: <String>[
    'Preview Sea biome map', 'Preview Cave biome map', 'Preview Land biome map', 'Preview Biome map',
  ]),
  (name: 'Geography of a biome', part: 'Geography', file: _biome, steps: <String>[]),
  (name: 'Geography of a cave biome', part: 'Geography', file: _grotto, steps: <String>[]),
];
