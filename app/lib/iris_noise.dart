import 'dart:async';
import 'dart:typed_data';

import 'atlas.dart' show Json;
import 'turn.dart';

/// Something that Iris cannot draw. [file] is its path in the pack and [at] the place in it. Both may be empty.
class NoiseProblem extends FormatException {
  final String file, at;

  /// Whether a server can use the pack and only the preview cannot draw it.
  final bool limit;
  const NoiseProblem(this.file, this.at, String message, {this.limit = false}) : super(message);

  static final RegExp _step = RegExp(r"\[(\d+)\]|\['([^']*)'\]|\.([^.\[]+)");

  /// The keys and positions that lead to [at].
  List<Object> get trail => <Object>[
    for (final RegExpMatch step in _step.allMatches(at))
      if (step[1] case final String index?) int.parse(index) else step[2] ?? step[3]!,
  ];

  @override
  String toString() => message;
}

/// The places to sample. The cell at [column] and [row] lies at [x] and [z].
class NoiseArea {
  final double x, z, step;
  final int width, height, column, row;
  const NoiseArea({this.x = 0, this.z = 0, this.step = 1, required this.width, required this.height, this.column = 0, this.row = 0});

  double eastOf(int index) => x + (index - column) * step;
  double southOf(int index) => z + (index - row) * step;
}

enum NoiseKind { generator, expression, style }

/// What a world knows of a column. All but [height] are numbers of a region or a biome.
enum Ground {
  region,

  /// The biome before the coast, with the biomes in it.
  biome,

  /// The ground in world Y, without rivers and 3D terrain.
  height,

  /// The biomes that a region lists, without those in them.
  land,
  sea,
  shore,
  cave,

  /// The biome after the coast.
  surface;

  /// For a place whose region lists no such biome.
  static const int none = 65535;

  TypedData rows(int cells) => this == height ? Float32List(cells) : Uint16List(cells);
}

/// The noise code of Iris. A browser runs it in the page or a worker, the desktop in a process.
abstract interface class IrisNoise {
  /// The folders of a pack that it reads.
  static const List<String> folders = <String>['dimensions/', 'regions/', 'biomes/', 'generators/', 'expressions/', 'snippet/'];
  static bool reads(String path) => folders.any(path.startsWith);

  /// The rows worth asking for at once.
  int get rows;
  IrisPack pack();
}

/// Files that noise and worlds are read from. What is open keeps the files as they were.
abstract interface class IrisPack {
  void put(String path, Uint8List text);
  void remove(String path);

  /// Throws a [NoiseProblem]. [source] is a key in the pack or the document itself.
  IrisField open(NoiseKind kind, Object source, int seed);

  /// Throws a [NoiseProblem]. [dimension] is a key.
  IrisWorld world(String dimension, int seed);

  static const int chestSlots = 27;

  /// Fills the chests [from] to [to] with the loot [table], a key. First come the entry and the amount in each of the
  /// [chestSlots] of chest [from], with entry -1 in an empty one, then for each entry how many of the chests hold it.
  /// A slot takes as many of an entry as [sizes] says. Throws a [NoiseProblem].
  Int32List chests(String table, int from, int to, List<int> sizes);

  /// Throws a [NoiseProblem]. A shape without a seed rolls from [key], [offset] moves it to another seed, and [ground] is
  /// the Y of the flat ground above it.
  IrisCarving cave(Json document, {required String key, required String dimension, required int seed, int offset = 0, required int ground});

  /// Throws a [NoiseProblem]. [ores] is a list as a biome, a region or a dimension has it.
  IrisOres ores(List<dynamic> ores, int seed);
}

abstract interface class IrisOres {
  /// The place in the list of the ore at each block, -1 where none lies. [places] has x, z and the height above the
  /// bottom of one block after the other.
  Int32List read(Int32List places);
}

abstract interface class IrisField {
  /// Whether it changes with the height.
  bool get volume;

  /// Writes the rows [from] to [to] of [area]. The first cell of row [from] comes first.
  void fill(Float32List target, NoiseArea area, int from, int to, [double? y]);

  /// The values of scattered places: x, z and y of one after the other. A flat field ignores y.
  void read(Float32List target, Float64List places);
}

abstract interface class IrisWorld {
  /// Stays the same as long as no change to the pack shows in this world.
  int get revision;
  int get bottom;
  int get top;
  int get fluid;
  List<String> get regions;

  /// Those of land from another dimension have a colon and no file in the pack.
  List<String> get biomes;

  /// `#rrggbb` for each of the [biomes] without a file, else empty.
  List<String> get colors;

  /// What the pack has and [fill] leaves out: rivers, terrain3D, which [solids] has, terrainTransform.
  List<String> get missing;

  /// The most blocks between two cells of a map that shows how the ground bends where land from another dimension
  /// begins, 0 where none does.
  int get bendStep;

  /// The blocks that the biome of a column usually has, where it shows land from another dimension: the fluid over the
  /// ground or an empty name, then the ground from the top down. Empty in a column of Iris.
  List<String> ground(int x, int z);

  /// Writes the rows [from] to [to] of [area].
  void fill(Map<Ground, TypedData> targets, NoiseArea area, int from, int to);

  /// The solid blocks with 3D terrain, by rows from the column [x], [z]: for each column how many runs it has, then the
  /// lowest and the highest block of each above the bottom, from the lowest run up.
  Int32List solids(int x, int z, int width, int depth);
}

extension IrisWorldGaps on IrisWorld {
  /// What a map with [step] blocks between its cells leaves out.
  List<String> missingAt(double step) => <String>[...missing, if (bendStep > 0 && step > bendStep) 'bend'];
}

/// Columns that lie [step] apart, from the lowest corner. Their blocks are listed by their height, then by z, then by x.
class BlockBox {
  final int x, y, z, width, height, depth, step;
  const BlockBox(this.x, this.y, this.z, {required this.width, this.height = 1, required this.depth, this.step = 1});
  int get blocks => width * height * depth;
}

/// A byte for each block: its CaveCell in the lower 4 bits, and above them the place of its biome, counted from 1.
typedef CaveBlocks = ({Uint8List cells, Float32List? density});

/// One cave on its own, carved as Iris carves it.
abstract interface class IrisCarving {
  /// The seed that it rolls from.
  String get seed;
  List<String> get biomes;

  /// Whether it is cut by noise, which has a density.
  bool get dense;

  /// Null once [active] is false.
  Future<CaveBlocks?> blocks(BlockBox box, bool Function() active, {bool density = false});
}

/// Calls [fill] for the rows [from] to [to], [piece] at a time, and lets other work through every few milliseconds.
/// False once [active] is.
Future<bool> inPieces(int from, int to, int piece, bool Function() active, void Function(int from, int to) fill) async {
  final Stopwatch clock = Stopwatch()..start();
  for (int row = from; row < to; row += piece) {
    if (clock.elapsedMilliseconds >= 8) {
      await nextTurn();
      clock.reset();
    }
    if (!active()) return false;
    fill(row, row + piece < to ? row + piece : to);
  }
  return active();
}
