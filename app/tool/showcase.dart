import 'package:iris_studio/creation.dart';

/// Chunks where a template has something to show at seed 1337. The region
/// around the first one is its large picture.
const Map<Foundation, List<(int, int)>> showcases = <Foundation, List<(int, int)>>{
  Foundation.overworld: <(int, int)>[
    (-109, 12), (72, 18), (-113, 15), (28, 110), (19, 110), (10, 110), (78, 20), (67, 13), (-52, 9), //
  ],
  Foundation.desert: <(int, int)>[
    (8, -68), (23, -66), (4, -70), (-75, -79), (6, -67), (-45, 16), (5, -94), (22, -82), (-39, 98), //
  ],
  Foundation.frozen: <(int, int)>[
    (183, 17), (189, 2), (1, -70), (51, -113), (-36, 49), (16, 70), (9, -73), (-60, 38), (2, -74), //
  ],
  Foundation.volcanic: <(int, int)>[
    (-67, 16), (103, 110), (-86, 3), (-67, 13), (105, 104), (-68, 17), (105, 101), (57, 79), (100, 116), //
  ],
  Foundation.islands: <(int, int)>[
    (-109, 7), (-105, 12), (41, -53), (-108, 8), (57, 123), (61, 80), (50, -61), (-104, 16), (-106, 10), //
  ],
  Foundation.standard: <(int, int)>[
    (117, -51), (118, -56), (105, -36), (-52, -71), (20, 108), (9, 110), (120, -55), (-58, -66), (0, 111), //
  ],
  Foundation.continental: <(int, int)>[
    (-111, 15), (-110, 16), (-89, -38), (119, -50), (-112, 7), (-36, 12), (3, 85), (-114, 3), (-111, 12), //
  ],
  Foundation.skylands: <(int, int)>[
    (-36, 100), (-57, 112), (-49, 113), (11, 111), (-69, -42), (-40, 124), (4, -76), (-54, 114), (-89, -64), //
  ],
  Foundation.cavernous: <(int, int)>[
    (23, 118), (-48, -119), (-54, 117), (5, 97), (-45, 1), (-58, 27), (-55, 102), (26, 125), (-35, 26), //
  ],
  Foundation.tropical: <(int, int)>[
    (-170, 75), (-173, 78), (-99, 27), (-124, 23), (-82, -87), (-175, 77), (-168, 78), (35, 69), (-92, -40), //
  ],
  Foundation.fantasy: <(int, int)>[
    (-77, 247), (-75, 246), (345, -79), (-93, -58), (320, -65), (-65, -34), (-78, 230), (347, -91), (68, 29), //
  ],
  Foundation.underworld: <(int, int)>[
    (6, 346), (-68, 326), (88, 66), (8, 347), (84, 94), (14, 327), (-92, 349), (-205, 83), (1, 339), //
  ],
};

const List<(int, int)> _elsewhere = <(int, int)>[
  (0, 0), (-7, 12), (12, -10), (-28, 4), (29, 28), (-53, -10), (36, -64), (0, 64), (72, 9), //
];

/// The chunks of the small pictures.
List<(int, int)> places(Foundation type) => <(int, int)>{
  ...?showcases[type],
  ..._elsewhere,
}.take(type.habitats.isEmpty ? 2 : _elsewhere.length).toList();
