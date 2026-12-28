import 'pack.dart';
import 'site_ground.dart' show dragonWorld;

/// How the 3D views cut a world into squares of 512 blocks. They show its region files, except in the End, where the
/// main island lies around 0, 0 and four files would share it.
class RegionGrid {
  static final Expando<RegionGrid> _known = Expando<RegionGrid>();
  final bool centered;
  const RegionGrid({this.centered = false});

  /// The squares of the world that [pack] generates.
  factory RegionGrid.of(Pack pack) => _known[pack] ??= RegionGrid(
    centered: pack.files.containsKey(pack.dimension) && pack.read(pack.dimension)['environment'] == dragonWorld,
  );

  int get _shift => centered ? 16 : 0;

  /// The number of the square with [block].
  int at(num block) => ((block + _shift * 16) / 512).floor();

  /// The first chunk of square [number].
  int chunk(int number) => number * 32 - _shift;

  /// The first chunk of the square with [chunk].
  int start(int chunk) => this.chunk(at(chunk * 16));

  /// The block in the middle of square [number].
  int middle(int number) => chunk(number) * 16 + 256;

  /// Square [x], [z] as the area of a map.
  ({int x, int z, double span}) area(int x, int z) => (x: middle(x), z: middle(z), span: 512);

  /// What a person calls square [x], [z].
  String name(int x, int z) => centered ? 'Region $x, $z' : 'r.$x.$z';
}
