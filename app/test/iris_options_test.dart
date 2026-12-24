import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:image/image.dart' as im;
import 'package:iris_studio/atlas.dart';
import 'package:iris_studio/bundle_io.dart';
import 'package:iris_studio/creation.dart';
import 'package:iris_studio/expression.dart';
import 'package:iris_studio/host.dart' show MapSubject;
import 'package:iris_studio/image_map.dart';
import 'package:iris_studio/iris_data.dart';
import 'package:iris_studio/iris_options.dart';
import 'package:iris_studio/jigsaw_kits.dart';
import 'package:iris_studio/landscapes.dart';
import 'package:iris_studio/noise.dart';
import 'package:iris_studio/live_region.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/preview_map.dart';
import 'package:iris_studio/recipes.dart';
import 'package:iris_studio/sketch.dart';
import 'package:iris_studio/water.dart';
import 'package:test/test.dart';

/// Every value that Iris exports has its own behaviour where Studio draws it.
void main() {
  final Json options =
      jsonDecode(File('../build/iris/options.json').readAsStringSync()) as Json;
  List<String> values(String name) => <String>[
    for (final Json item in ((options['enums'] as Json)[name] as List<Object?>).cast<Json>())
      item['id'] as String,
  ];

  /// The first value may be the default. No two values may give one result.
  void distinct(String name, Object Function(String value) result) {
    final Map<String, String> seen = <String, String>{};
    for (final String value in values(name)) {
      final String key = jsonEncode(result(value));
      expect(seen[key], isNull, reason: '$name $value looks like ${seen[key]}');
      seen[key] = value;
    }
  }

  final Pack pack = (Creation(Foundation.overworld)
        ..key = 'sample'
        ..name = 'Sample')
      .build();
  List<List<Object>> blocks(Json doc) => <List<Object>>[
    for (final v in Growth(
      pack,
      Recipe(<String, dynamic>{
        'materials': <Json>[
          <String, dynamic>{'role': 'main', 'block': 'minecraft:stone'},
        ],
        ...doc,
      }),
      42,
      0,
    ).model().voxels)
      <Object>[v.x, v.y, v.z, v.block],
  ]..sort((List<Object> a, List<Object> b) => '$a'.compareTo('$b'));
  final Json trunk = <String, dynamic>{
    'stem': <String, dynamic>{'length': 6, 'radius': 1.6},
  };

  test('curve shapes', () {
    final Set<String> curves = <String>{};
    for (final CurveShape shape in curveShapes) {
      List<double> line(Json value) => <double>[
        for (int i = 0; i <= 8; i++) recipeValue(value, i / 8, fallback: 0),
      ];
      final Json plain = <String, dynamic>{'shape': shape.id};
      expect(
        line(plain),
        line(<String, dynamic>{...plain, ...shape.parameters}),
        reason: '${shape.id} has the defaults of Iris',
      );
      expect(curves.add('${line(plain)}'), isTrue, reason: shape.id);
      for (final String name in shape.parameters.keys) {
        expect(
          line(<String, dynamic>{...plain, name: shape.parameters[name]! * .37}),
          isNot(line(plain)),
          reason: '${shape.id} $name',
        );
      }
    }
  });

  test('bank shapes', () {
    distinct(
      'IrisBankStyle',
      (String style) => <double>[
        for (int i = 0; i <= 20; i++)
          bankClimb(style, i / 20, 9 * bankCurve(style, i / 20)),
      ],
    );
    expect(bankCurve('CONCAVE', .5), .75);
    expect(bankCurve('CLIFF', .6), closeTo(.5, 1e-9));
    expect(bankClimb('TERRACED', .5, 5.9), 3);
    expect(bankClimb('TERRACED', 1, 5.9), 5.9);
  });

  test('shapes of a procedural object', () {
    distinct(
      'PartSection',
      (String section) => blocks(<String, dynamic>{
        'parts': <Json>[
          <String, dynamic>{
            'stem': <String, dynamic>{'length': 2, 'radius': 6, 'section': section},
          },
        ],
      }),
    );
    distinct(
      'BranchAzimuth',
      (String azimuth) => blocks(<String, dynamic>{
        'parts': <Json>[
          <String, dynamic>{
            ...trunk,
            'children': <Json>[
              <String, dynamic>{
                'branches': <String, dynamic>{
                  'count': 6,
                  'azimuth': azimuth,
                  'part': <String, dynamic>{
                    'stem': <String, dynamic>{'length': 9},
                  },
                },
              },
            ],
          },
        ],
      }),
    );
    distinct(
      'ClusterLayout',
      (String layout) => blocks(<String, dynamic>{
        'parts': <Json>[
          <String, dynamic>{
            'cluster': <String, dynamic>{
              'count': 7,
              'radius': 6,
              'layout': layout,
              'part': <String, dynamic>{
                'stem': <String, dynamic>{'length': 2},
              },
            },
          },
        ],
      }),
    );
    List<List<Object>> part(Json part) => blocks(<String, dynamic>{
      'parts': <Json>[part],
    });
    distinct(
      'ColonyCrown',
      (String crown) => part(<String, dynamic>{
        'colony': <String, dynamic>{'radius': 9, 'height': 12, 'crown': crown},
      }),
    );
    distinct(
      'RoofShape',
      (String shape) => part(<String, dynamic>{
        'roof': <String, dynamic>{'width': 11, 'depth': 15, 'shape': shape},
      }),
    );
    distinct(
      'RoofRidge',
      (String ridge) => <Object>[
        for (final (int width, int depth) in <(int, int)>[(9, 15), (15, 9)])
          part(<String, dynamic>{
            'roof': <String, dynamic>{'width': width, 'depth': depth, 'ridge': ridge},
          }),
      ],
    );
    distinct(
      'StepsShape',
      (String shape) => part(<String, dynamic>{
        'steps': <String, dynamic>{'height': 6, 'width': 2, 'shape': shape},
      }),
    );
    distinct(
      'BuildingFootprint',
      (String footprint) => part(<String, dynamic>{
        'building': <String, dynamic>{
          'width': 15,
          'depth': 13,
          'footprints': <String>[footprint],
        },
      }),
    );
    distinct(
      'PartMode',
      (String mode) => blocks(<String, dynamic>{
        'materials': <Json>[
          <String, dynamic>{'role': 'main', 'block': 'minecraft:stone'},
          <String, dynamic>{'role': 'other', 'block': 'minecraft:dirt'},
        ],
        'parts': <Json>[
          trunk,
          <String, dynamic>{
            'role': 'other',
            'mode': mode,
            'stem': <String, dynamic>{'length': 6, 'radius': 2.8},
          },
        ],
      }),
    );
    distinct(
      'PartPattern',
      (String pattern) => blocks(<String, dynamic>{
        'parts': <Json>[
          <String, dynamic>{
            'density': .5,
            'pattern': pattern,
            'scale': 4,
            'blob': <String, dynamic>{'radius': 6},
          },
        ],
      }),
    );
    distinct(
      'RuleFace',
      (String face) => blocks(<String, dynamic>{
        'materials': <Json>[
          <String, dynamic>{
            'role': 'main',
            'block': 'minecraft:stone',
            'rules': <Json>[
              <String, dynamic>{'block': 'minecraft:moss_block', 'face': face},
            ],
          },
        ],
        'parts': <Json>[trunk],
      }),
    );
  });

  test('a material rule takes a stretch of the height', () {
    final List<List<Object>> all = blocks(<String, dynamic>{
      'materials': <Json>[
        <String, dynamic>{
          'role': 'main',
          'block': 'minecraft:stone',
          'rules': <Json>[
            <String, dynamic>{
              'block': 'minecraft:moss_block',
              'height': <String, dynamic>{'from': .5},
            },
          ],
        },
      ],
      'parts': <Json>[trunk],
    });
    final Iterable<int> moss = <int>[
      for (final List<Object> block in all)
        if (block.last == 'minecraft:moss_block') block[1] as int,
    ];
    final Iterable<int> stone = <int>[
      for (final List<Object> block in all)
        if (block.last == 'minecraft:stone') block[1] as int,
    ];
    expect(moss.reduce((int a, int b) => a < b ? a : b), greaterThanOrEqualTo(3));
    expect(stone.reduce((int a, int b) => a > b ? a : b), lessThan(3));
  });

  test('decoration spots', () {
    const Json square = <String, dynamic>{
      'blob': <String, dynamic>{'radius': 1, 'section': 'SQUARE', 'height': 0, 'depth': 0},
    };
    Set<(int, int, int)> vines(
      Json decoration, {
      num sink = 0,
      List<Json> more = const <Json>[],
    }) => <(int, int, int)>{
      for (final List<Object> block in blocks(<String, dynamic>{
        'sink': sink,
        'parts': <Json>[
          <String, dynamic>{
            'stem': <String, dynamic>{'length': 2},
            'children': <Json>[square],
          },
          ...more,
        ],
        'decorations': <Json>[
          <String, dynamic>{'block': 'minecraft:vine', 'chance': 1, ...decoration},
        ],
      }))
        if ('${block.last}'.startsWith('minecraft:vine'))
          (block[0] as int, block[1] as int, block[2] as int),
    };
    distinct('DecorationSpot', (String at) => <String>[
      for (final (int, int, int) spot in vines(
        <String, dynamic>{'at': at},
        more: <Json>[square],
      ))
        '$spot',
    ]);
    final Set<(int, int)> around = <(int, int)>{
      for (int x = -1; x <= 1; x++)
        for (int z = -1; z <= 1; z++)
          if (x != 0 || z != 0) (x, z),
    };
    // A post of two blocks below a square of nine.
    expect(vines(<String, dynamic>{'at': 'ABOVE'}), <(int, int, int)>{
      (0, 3, 0),
      for (final (int x, int z) in around) (x, 3, z),
    });
    expect(vines(<String, dynamic>{'at': 'BELOW'}), <(int, int, int)>{
      for (final (int x, int z) in around) (x, 1, z),
    });
    expect(vines(<String, dynamic>{}), hasLength(8 + 12));
    expect(vines(<String, dynamic>{'at': 'TIPS'}), <(int, int, int)>{(0, 3, 0)});
    final Set<(int, int, int)> ground = vines(<String, dynamic>{'at': 'GROUND', 'radius': 1});
    expect(ground, <(int, int, int)>{(1, 0, 0), (-1, 0, 0), (0, 0, 1), (0, 0, -1)});
    expect(
      vines(<String, dynamic>{'at': 'SIDE'}, sink: .5).every(((int, int, int) spot) => spot.$2 >= 2),
      isTrue,
      reason: 'nothing decorates the buried part',
    );
  });

  test('image maps', () {
    final im.Image grey = im.Image(width: 2, height: 1, numChannels: 1)
      ..setPixelRgb(0, 0, 51, 51, 51)
      ..setPixelRgb(1, 0, 204, 204, 204);
    final Pack maps = pack
        .edit(<String, Uint8List?>{'images/mask.png': im.encodePng(grey)})
        .write('image-maps/mask.json', <String, dynamic>{
          'source': 'mask',
          'type': 'GRAYSCALE_MASK',
          'sampling': 'NEAREST',
        });
    final MapBindings bindings = MapBindings(<String, dynamic>{
      'imageMaps': <Json>[
        <String, dynamic>{'key': 'mask', 'map': 'mask', 'application': 'MASK'},
      ],
    });
    distinct(
      'IrisImageMapMaskOperation',
      (String operation) => MaskLayers(maps, bindings, <String, dynamic>{
        'masks': <Json>[
          <String, dynamic>{'map': 'mask', 'operation': 'MULTIPLY', 'inverted': true},
          <String, dynamic>{'map': 'mask', 'operation': operation},
        ],
      }).weight(0, 0),
    );
    distinct(
      'IrisImageMapRotation',
      (String rotation) {
        final PlanePoint at = ImagePlacement(<String, dynamic>{'rotation': rotation}).world(3, 1);
        return <double>[at.x, at.z];
      },
    );
    final List<String> types = values('IrisImageMapType');
    expect(
      <String>{for (final String type in types) ...imageApplications(type)},
      values('IrisImageMapApplication').toSet(),
    );
    expect(
      <String>[...colorApplications, ...repeatedApplications, 'TERRAIN_HEIGHT'],
      unorderedEquals(values('IrisImageMapApplication')),
    );
  });

  test('samples of an image map', () {
    PngSource png(int channels, List<List<int>> row) {
      final im.Image image = im.Image(width: row.length, height: 1, numChannels: channels);
      for (final (int x, List<int> pixel) in row.indexed) {
        image.setPixelRgba(x, 0, pixel[0], pixel[1], pixel[2], pixel[3]);
      }
      return PngSource(im.encodePng(image));
    }

    /// What a map gives, or the problem that Studio reports for it.
    Object taken(Object Function() read) {
      try {
        return read();
      } on FormatException catch (error) {
        return error.message;
      }
    }

    final PngSource grey = png(1, const <List<int>>[
      <int>[10, 10, 10, 255],
      <int>[60, 60, 60, 255],
      <int>[240, 240, 240, 255],
    ]);
    final PngSource colour = png(4, const <List<int>>[
      <int>[250, 10, 10, 255],
      <int>[10, 250, 10, 120],
      <int>[10, 10, 250, 0],
    ]);
    final Set<String> known = <String>{
      for (final PngSource source in <PngSource>[grey, png(3, const <List<int>>[<int>[1, 2, 3, 255]]), colour])
        ...source.types,
    };
    expect(known, values('IrisImageMapType').toSet());
    distinct(
      'IrisImageMapType',
      (String type) => taken(() {
        final ImageField field = ImageField(
          <PngSource>[grey, colour].firstWhere((PngSource source) => source.types.contains(type)),
          <String, dynamic>{
            'type': type,
            'threshold': .2,
            'alpha': 'IGNORE',
            'colors': <String, String>{'#fa0a0a': 'red'},
          },
        );
        if (field.categorical) return field.target(0, 0)!;
        return <Object>[field.heights, for (int x = 0; x < 3; x++) field.sample(x + 0.0, 0)];
      }),
    );
    distinct(
      'IrisImageMapOutOfBounds',
      (String bounds) => <Object>[
        for (final double x in const <double>[-2, 3])
          taken(
            () => ImageField(grey, <String, dynamic>{
              'type': 'GRAYSCALE_MASK',
              'fallbackValue': .5,
              'outOfBounds': bounds,
            }).sample(x, 0),
          ),
      ],
    );
    distinct(
      'IrisImageMapSampling',
      (String sampling) => ImageField(grey, <String, dynamic>{
        'type': 'GRAYSCALE_MASK',
        'sampling': sampling,
        'outOfBounds': 'CLAMP',
      }).sample(1.25, 0),
    );
    distinct('IrisImageMapAlpha', (String alpha) {
      final ImageField field = ImageField(colour, <String, dynamic>{
        'type': 'RGB_HEIGHT',
        'alpha': alpha,
        'fallbackValue': .5,
      });
      return <Object>[...field.diagnostics, for (int x = 0; x < 3; x++) field.sample(x + 0.0, 0)];
    });
    distinct('IrisImageMapUnknownColor', (String unknown) {
      final ImageField field = ImageField(colour, <String, dynamic>{
        'type': 'COLOR_MAP',
        'unknownColor': unknown,
        'fallbackTarget': 'rest',
        'colors': <String, String>{'#fa0a0a': 'red'},
      });
      return <Object?>[...field.diagnostics, for (int x = 0; x < 3; x++) field.target(x + 0.0, 0)];
    });
  });

  test('placement modes', () {
    expect(placeModes.keys, unorderedEquals(values('ObjectPlaceMode')));
  });

  test('the tabs of the templates', () {
    final LandscapeCatalog catalog = LandscapeCatalog(repositoryBundle('..', 'landscapes'));
    expect(catalog.types, everyElement(isIn(resourceTypes.map((ResourceType type) => type.folder))));
    expect(catalog.types, orderedEquals(catalog.types.toList()..sort()));
    expect(catalog.types, containsAll(<String>['biomes', 'caves', 'objects', 'structures']));
  });

  test('the river sketch draws the water of Iris', () {
    expect(
      <String>[
        for (final HydrologyFeature feature in HydrologyFeatures.values)
          if (!waterFeatures.containsKey(feature.code)) feature.id,
      ],
      <String>['mouth', 'dam', 'sea_inlet', 'grotto', 'sinking_river'],
    );
    final MapSubject major = waterFeatures[HydrologyFeatures.majorRiver.code]!;
    expect((major.name, major.path), ('Major river', 'water/major_river'));
    expect(major.color, HydrologyFeatures.majorRiver.color);
  });

  test('pictures, sides and expressions', () {
    expect(NoiseColours.values.map((NoiseColours c) => c.palette), NoisePalettes.values);
    expect(
      mapLayers,
      <String, String>{for (final MapTile tile in mapTiles) tile.label: tile.id},
    );
    expect(
      directions.toSet(),
      <String>{for (final IrisDirection side in irisDirections) side.id},
    );
    for (final Json function in (options['expressionFunctions'] as List<Object?>).cast<Json>()) {
      final String arguments = List<String>.filled(function['arguments'] as int, 'x').join(', ');
      expect(
        Formula('${function['name']}($arguments)').parse()(.5, .5).isFinite,
        isTrue,
        reason: function['name'] as String,
      );
    }
    for (final Json constant in (options['expressionConstants'] as List<Object?>).cast<Json>()) {
      expect(Formula(constant['name'] as String).parse()(0, 0), constant['value']);
    }
  });
}
