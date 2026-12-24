import 'package:iris_studio/creation.dart';

/// Chunks where a template has something to show at seed 1337. The region
/// around the first one is its large picture.
const Map<Foundation, List<(int, int)>> showcases = <Foundation, List<(int, int)>>{
  Foundation.overworld: <(int, int)>[(56, -42), (53, -38)],
  Foundation.volcanic: <(int, int)>[(0, 64)],
  Foundation.islands: <(int, int)>[(-42, 19)],
  Foundation.continental: <(int, int)>[(20, -86), (18, -86)],
  Foundation.tropical: <(int, int)>[(-84, -84)],
  Foundation.fantasy: <(int, int)>[(72, 9)],
};

const List<(int, int)> _elsewhere = <(int, int)>[
  (0, 0), (-7, 12), (12, -10), (-28, 4), (29, 28), (-53, -10), (36, -64), (0, 64), (72, 9), //
];

/// The chunks of the small pictures.
List<(int, int)> places(Foundation type) => <(int, int)>{
  ...?showcases[type],
  ..._elsewhere,
}.take(type.habitats.isEmpty ? 2 : _elsewhere.length).toList();
