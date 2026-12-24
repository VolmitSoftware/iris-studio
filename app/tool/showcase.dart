import 'package:iris_studio/creation.dart';

/// Chunks where a template has something to show at seed 1337. The region
/// around the first one is its large picture.
const Map<Foundation, List<(int, int)>> showcases = <Foundation, List<(int, int)>>{
  Foundation.overworld: <(int, int)>[
    (217, 114), (209, 115), (210, 119), (181, -34), (183, -57), (169, -57), (223, 106), (214, 121), (82, -254), //
  ],
  Foundation.desert: <(int, int)>[
    (-244, 68), (-226, 78), (-246, 67), (-240, 76), (-240, 72), (-121, 88), (148, -101), (131, -124), (-112, 74), //
  ],
  Foundation.frozen: <(int, int)>[
    (-47, 12), (-63, 30), (221, 134), (214, 148), (49, -211), (202, 136), (46, -210), (-59, 26), (209, 155), //
  ],
  Foundation.volcanic: <(int, int)>[
    (152, -117), (154, -118), (129, -120), (-232, -181), (221, 126), (156, -115), (156, -101), (-245, -175), (157, -123), //
  ],
  Foundation.islands: <(int, int)>[
    (-22, -185), (97, -2), (102, -13), (24, -39), (-28, -181), (16, -39), (118, 170), (120, -17), (97, 174), //
  ],
  Foundation.standard: <(int, int)>[
    (20, 147), (30, 153), (27, 135), (175, -221), (112, -219), (108, -208), (168, -210), (68, -126), (-242, -242), //
  ],
  Foundation.continental: <(int, int)>[
    (250, 12), (251, 13), (246, 1), (87, 83), (71, -231), (85, -241), (81, 95), (79, 77), (85, -242), //
  ],
  Foundation.skylands: <(int, int)>[
    (79, 75), (67, 93), (193, -176), (212, -176), (69, 67), (81, -254), (80, -230), (82, -254), (66, 73), //
  ],
  Foundation.cavernous: <(int, int)>[
    (-40, -188), (-53, -173), (-173, 181), (-177, 188), (-60, -171), (-162, 187), (-172, 170), (-52, -188), (0, 0), //
  ],
  Foundation.tropical: <(int, int)>[
    (-49, 3), (-47, 22), (170, 208), (-45, 4), (-128, 201), (179, 200), (-102, 213), (-113, 216), (-47, 24), //
  ],
  Foundation.fantasy: <(int, int)>[
    (211, -114), (5, -235), (-194, -146), (-202, -139), (208, -119), (217, -119), (-215, -147), (20, -229), (11, -243), //
  ],
  Foundation.underworld: <(int, int)>[
    (33, 23), (190, -40), (57, 12), (46, 22), (69, -247), (177, -49), (85, -243), (56, 9), (49, 21), //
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
