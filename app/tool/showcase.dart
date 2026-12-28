import 'package:iris_studio/creation.dart';

/// Chunks where a template has something to show at seed 1337. The region
/// around the first one is its large picture.
const Map<Foundation, List<(int, int)>> showcases = <Foundation, List<(int, int)>>{
  Foundation.overworld: <(int, int)>[
    (81, -144), (90, -151), (7, 125), (-106, 6), (19, 98), (105, -210), (-114, 11), (20, 113), (122, -196), //
  ],
  Foundation.desert: <(int, int)>[
    (5, -95), (23, -66), (7, -83), (193, -76), (-143, -40), (16, -141), (-139, -34), (29, -87), (138, -85), //
  ],
  Foundation.frozen: <(int, int)>[
    (85, -148), (110, -202), (89, -151), (191, 16), (117, -217), (190, 2), (59, -34), (65, -160), (177, 27), //
  ],
  Foundation.volcanic: <(int, int)>[
    (-70, 6), (-161, -119), (87, -141), (73, -134), (-74, 23), (-174, -108), (96, 163), (63, 80), (121, 184), //
  ],
  Foundation.islands: <(int, int)>[
    (-107, 8), (49, 94), (-208, 178), (-111, 8), (57, 66), (-208, 191), (62, 95), (-106, 4), (-196, 185), //
  ],
  Foundation.standard: <(int, int)>[
    (27, 119), (121, -35), (78, -145), (25, 126), (-239, 1), (84, -157), (77, -139), (109, -41), (186, -218), //
  ],
  Foundation.continental: <(int, int)>[
    (-113, 12), (118, -53), (-110, 16), (223, -95), (-155, -208), (-127, 20), (173, -204), (161, -197), (-107, 8), //
  ],
  Foundation.skylands: <(int, int)>[
    (-143, -33), (-57, 110), (105, -217), (29, -143), (-54, 114), (23, 100), (-49, 114), (29, -133), (125, -223), //
  ],
  Foundation.cavernous: <(int, int)>[
    (-244, -175), (-231, -166), (0, 109), (9, 96), (-57, 114), (119, -195), (-244, -171), (3, 108), (-56, -122), //
  ],
  Foundation.tropical: <(int, int)>[
    (72, -255), (38, 74), (-182, 74), (89, -246), (61, 84), (43, 76), (232, -255), (-164, 65), (-162, 87), //
  ],
  Foundation.fantasy: <(int, int)>[
    (-75, 248), (113, -48), (-199, 87), (-73, 241), (64, 31), (-140, -35), (69, 15), (127, -34), (105, -60), //
  ],
  Foundation.underworld: <(int, int)>[
    (-159, 18), (191, 90), (190, -199), (29, 326), (25, 350), (211, -178), (173, -215), (110, 175), (60, -187), //
  ],
  Foundation.end: <(int, int)>[
    (0, -3), (74, 26), (-69, 53), (72, -40), (10, -69), (-75, 60), (-80, -15), (-31, 55), (31, 73), //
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
