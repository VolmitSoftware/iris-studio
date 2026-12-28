part of 'creation.dart';

/// Where the middle of the island terrain lies above the floor. The terrain reaches as far up as down from
/// there, so the islands have twice this height to float in.
const int _islandMiddle = 128;

/// The ground that the flat generator leaves on the floor of the world.
const Json _clearFloor = <String, dynamic>{
  'generateSurface': true,
  'palette': <String, dynamic>{
    'palette': <Json>[
      <String, dynamic>{'block': 'minecraft:air'},
    ],
  },
  'threshold': 1,
  'range': <String, dynamic>{'min': 0, 'max': 4},
  'chanceStyle': <String, dynamic>{'style': 'FLAT'},
};

const Json _islandTerrain = <String, dynamic>{
  'amplitude': _islandMiddle,
  'horizontalScale': 64,
  'verticalScale': 64,
  'minimumSlope': 0,
  'slopeFade': 1,
  'fluidClearance': 0,
  'fluidFade': 1,
  'densityStyle': <String, dynamic>{'expression': 'islands/land'},
};

/// The End: islands over nothing, and one region for each group of them.
extension EndWorld on Creation {
  bool get end => base == Foundation.end;

  /// Blocks that lie above the floor, for everything that would otherwise stand on the floor below the islands.
  static const int clearance = 12;

  /// The lowest and the highest ground of the starter islands.
  (int, int) get islandSpan => (floor + 40, math.min(ceiling - 24, floor + 2 * _islandMiddle - 16));

  bool get _cells => end && habitats.isNotEmpty;

  /// Main islands lie in the middle. The shore rings them, and the other regions share what is left.
  (List<String>, List<String>, List<String>) get _islandRegions {
    final List<String> middle = <String>[], ring = <String>[], outer = <String>['starter', ...regions];
    for (final Habitat region in selectedHabitats) {
      final List<String> list = catalog!.places(region.id) != null
          ? middle
          : region.id == catalog!.cells['ring']
          ? ring
          : outer;
      list.add(region.key);
    }
    return (middle, ring, outer);
  }

  List<String> get _listedIslands => switch (_islandRegions) {
    (final List<String> middle, final List<String> ring, final List<String> outer) => <String>[...middle, ...ring, ...outer],
  };

  Json _pickRegions() {
    final Json cells = catalog!.cells;
    final (List<String> middle, List<String> ring, List<String> outer) = _islandRegions;
    final int first = middle.length + ring.length;
    final String central = switch (middle.length) {
      0 => '$first',
      1 => '0',
      final int count => '0+floor(${count - .0001}*${cells['seed']})',
    };
    final String others = '$first+floor(${cells['cell']}*${outer.length})';
    final String around = ring.isEmpty ? others : 'if(r<${cells['edge']},${middle.length},$others)';
    return <String, dynamic>{
      'expression': '(if(r<${cells['middle']},$central,$around)+.5)/${first + outer.length}',
      'variables': cells['variables'],
      'functions': cells['functions'],
    };
  }

  Json _dimensionOfIslands() => <String, dynamic>{
    'bedrock': false,
    if (_cells) ...<String, dynamic>{
      'regionStyle': <String, dynamic>{'expression': 'regions'},
      if (regionalStructures && selectedHabitats.any((Habitat region) => region.structures.isNotEmpty))
        'importedStructures': <String, dynamic>{
          'disabled': <String>['minecraft:end_city'],
        },
      for (final String list in const <String>['staticObjects', 'dragonCrystals', 'dragonGateways'])
        if (<dynamic>[for (final String id in habitats) ...?(catalog!.places(id)?[list] as List<dynamic>?)] case final List<dynamic> all
            when all.isNotEmpty)
          list: all,
    },
  };

  /// The shape of the starter islands, in Y and blocks so that people can change it.
  Map<String, Json> _islandExpressions() {
    Json noise(double zoom, int offset) => <String, dynamic>{'style': 'SIMPLEX', 'seed': seed + offset, 'zoom': zoom * scale};
    Json function(String name, int args, Json style) => <String, dynamic>{'name': name, 'args': args, 'styleValue': style};
    Json variable(String name) => <String, dynamic>{
      'name': name,
      'styleValue': <String, dynamic>{'expression': 'islands/$name'},
    };
    final Json? cells = _cells ? catalog!.cells : null;
    final List<dynamic> corners = cells?['corners'] as List<dynamic>? ?? const <dynamic>[];
    return <String, Json>{
      if (cells != null) ...<String, Json>{
        'regions': _pickRegions(),
        'islands/away': <String, dynamic>{'expression': 'sqrt(x*x+z*z)'},
        // The islands of a group lie around the middle of its cell.
        'islands/near': <String, dynamic>{
          'expression': 'if(away<${cells['middle']},away,min(min(${corners[0]},${corners[1]}),min(${corners[2]},${corners[3]})))',
          'variables': <Json>[variable('away')],
        },
      } else
        'islands/near': <String, dynamic>{'expression': 'sqrt(x*x+z*z)'},
      'islands/edge': <String, dynamic>{
        'expression': <String>[
          '(n(x,z)-$footprint+.4*max(0,1-near/80)',
          if (cells != null) '-max(0,(near-140)/160)-if(away<${cells['middle']},0,max(0,(1200-away)/140))',
          ')*90',
        ].join(),
        'variables': <Json>[variable('near'), if (cells != null) variable('away')],
        'functions': <Json>[function('n', 2, noise(1.65, 0))],
      },
      'islands/top': <String, dynamic>{
        'expression': '$skyBottom+${skyTop - skyBottom}*a(x,z)+8*(b(x,z)-.5)-($floor)',
        'functions': <Json>[function('a', 2, noise(5, 1)), function('b', 2, noise(.6, 2))],
      },
      'islands/land': <String, dynamic>{
        'expression':
            '.5+min(1,max(-1,(min(min(top-y,edge),y-top+4+max(0,edge)^.8*(.9+1.2*n(x,y,z)))+y-$_islandMiddle)/$_islandMiddle))/2',
        'variables': <Json>[variable('top'), variable('edge')],
        'functions': <Json>[function('n', 3, noise(.5, 3))],
      },
    };
  }
}
