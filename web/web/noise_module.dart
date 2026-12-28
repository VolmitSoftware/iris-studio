import 'dart:async';
import 'dart:convert';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:typed_data';

import 'package:iris_studio/atlas.dart' show Json;
import 'package:iris_studio/iris_noise.dart';
import 'package:iris_studio/sketch_codec.dart';
import 'package:iris_studio/sketch_thread.dart';

@JS('IrisNoise.wasm')
external bool get noiseRunsWasm;
@JS('IrisNoise.load')
external JSPromise<_Module> _load([_Build? build]);

extension type _Build._(JSObject _) implements JSObject {
  external factory _Build({JSUint8Array wasm});
}

extension type _Module._(JSObject _) implements JSObject {
  external _Files pack();
}

extension type _Files._(JSObject _) implements JSObject {
  external void put(String path, String text);
  external void remove(String path);
  external _Field open(JSObject noise);
  external _World world(_Dimension dimension);
  external JSInt32Array chests(_Chests chests);
  external _Cave cave(_Design design);
  external _Ores ores(_OreList list);
}

extension type _OreList._(JSObject _) implements JSObject {
  external factory _OreList({JSAny? ores, String seed});
}

extension type _Ores._(JSObject _) implements JSObject {
  external JSInt32Array read(JSInt32Array places);
}

extension type _Chests._(JSObject _) implements JSObject {
  external factory _Chests({String table, int from, int to, JSInt32Array sizes});
}

extension type _Design._(JSObject _) implements JSObject {
  external factory _Design({JSAny? cave, String key, String dimension, String seed, String offset, int ground});
}

extension type _Dimension._(JSObject _) implements JSObject {
  external factory _Dimension({String dimension, String seed});
}

extension type _Grid._(JSObject _) implements JSObject {
  external factory _Grid({double x, double z, double step, int width, int height, int column, int row});
  external set y(double value);

  factory _Grid.of(NoiseArea area) => _Grid(
    x: area.x, z: area.z, step: area.step, width: area.width, height: area.height, column: area.column, row: area.row);
}

extension type _Field._(JSObject _) implements JSObject {
  external bool get volume;
  external void fill(JSFloat32Array target, _Grid grid, int from, int to);
  external void read(JSFloat32Array target, JSFloat64Array places);
}

extension type _World._(JSObject _) implements JSObject {
  external int get revision;
  external int get bottom;
  external int get top;
  external int get fluid;
  external int get bendStep;
  external JSArray<JSString> get regions;
  external JSArray<JSString> get biomes;
  external JSArray<JSString> get colors;
  external JSArray<JSString> get missing;
  external JSArray<JSString> ground(int x, int z);
  external void fill(JSObject targets, _Grid grid, int from, int to);
  external JSInt32Array solids(int x, int z, int width, int depth);
}

extension type _Cave._(JSObject _) implements JSObject {
  external String get seed;
  external JSArray<JSString> get biomes;
  external bool get density;
  external _CaveView view(_Box box);
}

extension type _Box._(JSObject _) implements JSObject {
  external factory _Box({int x, int y, int z, int width, int height, int depth, int step});
}

extension type _CaveView._(JSObject _) implements JSObject {
  external int get pieces;
  external void carve(int piece);
  external void cells(JSUint8Array target);
  external void density(JSFloat32Array target, int layer);
}

extension type _Problem(JSAny _) implements JSAny {
  external String? get file;
  external String? get at;
  external String get message;
  external bool get limit;
}

/// Starts the noise code of Iris from its bytes. Its loader has to be there.
/// A browser compiles the same bytes once for all workers, and those of a [fresh] start again.
Future<IrisNoise> startNoise(Uint8List bytes, {bool fresh = false}) async {
  if (noiseRunsWasm) return _ModuleNoise(await _load(_Build(wasm: (fresh ? _marked(bytes) : bytes).toJS)).toDart);
  // Runs outside of all functions, in a page and in a worker.
  globalContext.callMethod<JSAny?>('eval'.toJS, utf8.decode(bytes).toJS);
  return _ModuleNoise(await _load().toDart);
}

/// [module] with a section at its end that says nothing, so a browser takes it for another one.
Uint8List _marked(Uint8List module) {
  final ByteData time = ByteData(8)..setFloat64(0, DateTime.now().microsecondsSinceEpoch.toDouble());
  return (BytesBuilder(copy: false)
        ..add(module)
        ..add(<int>[0, 10, 1, 0x74])
        ..add(time.buffer.asUint8List()))
      .takeBytes();
}

/// The worker's end of the one copy that the page keeps.
class ModuleRequest {
  static const String op = 'module';
  final SketchPost _send;
  Completer<Parcel>? _answer;
  ModuleRequest(this._send);

  void receive(Parcel parcel) => _answer?.complete(parcel);

  Future<IrisNoise> open({bool fresh = false}) async {
    final Completer<Parcel> answer = _answer = Completer<Parcel>();
    _send(op, 0, Parcel(<String, dynamic>{'wasm': noiseRunsWasm}));
    final Parcel module = await answer.future;
    if (module.arrays.isEmpty) throw module.toFailure();
    return startNoise(module.arrays.single as Uint8List, fresh: fresh);
  }
}

T _ask<T>(T Function() work) {
  try {
    return work();
  } catch (error) {
    // dart2js catches an Error of JavaScript as the object that was thrown.
    final _Problem problem = _Problem(error as JSAny);
    final String? file = problem.file;
    if (file == null) rethrow;
    throw NoiseProblem(file, problem.at!, problem.message, limit: problem.limit);
  }
}

List<String> _names(JSArray<JSString> names) => <String>[for (final JSString name in names.toDart) name.toDart];

class _ModuleNoise implements IrisNoise {
  final _Module _module;
  const _ModuleNoise(this._module);
  @override
  int get rows => 1;
  @override
  IrisPack pack() => _ModulePack(_module.pack());
}

class _ModulePack implements IrisPack {
  final _Files _files;
  const _ModulePack(this._files);

  @override
  void put(String path, Uint8List text) => _files.put(path, utf8.decode(text, allowMalformed: true));
  @override
  void remove(String path) => _files.remove(path);

  @override
  IrisField open(NoiseKind kind, Object source, int seed) {
    final JSObject noise = JSObject()
      ..[kind.name] = source.jsify()
      ..['seed'] = '$seed'.toJS;
    return _ModuleField(_ask(() => _files.open(noise)));
  }

  @override
  IrisWorld world(String dimension, int seed) =>
      _ModuleWorld(_ask(() => _files.world(_Dimension(dimension: dimension, seed: '$seed'))));

  @override
  Int32List chests(String table, int from, int to, List<int> sizes) =>
      _ask(() => _files.chests(_Chests(table: table, from: from, to: to, sizes: Int32List.fromList(sizes).toJS))).toDart;

  @override
  IrisCarving cave(Json document, {required String key, required String dimension, required int seed, int offset = 0, required int ground}) =>
      _ModuleCave(_ask(() => _files.cave(
          _Design(cave: document.jsify(), key: key, dimension: dimension, seed: '$seed', offset: '$offset', ground: ground))));

  @override
  IrisOres ores(List<dynamic> ores, int seed) => _ModuleOres(_ask(() => _files.ores(_OreList(ores: ores.jsify(), seed: '$seed'))));
}

class _ModuleOres implements IrisOres {
  final _Ores _ores;
  const _ModuleOres(this._ores);
  @override
  Int32List read(Int32List places) => _ask(() => _ores.read(places.toJS)).toDart;
}

class _ModuleField implements IrisField {
  final _Field _field;
  @override
  final bool volume;
  _ModuleField(this._field) : volume = _field.volume;

  @override
  void fill(Float32List target, NoiseArea area, int from, int to, [double? y]) {
    final _Grid grid = _Grid.of(area);
    if (y != null) grid.y = y;
    _ask(() => _field.fill(target.toJS, grid, from, to));
  }

  @override
  void read(Float32List target, Float64List places) => _ask(() => _field.read(target.toJS, places.toJS));
}

class _ModuleWorld implements IrisWorld {
  final _World _world;
  @override
  final int revision, bottom, top, fluid, bendStep;
  @override
  final List<String> regions, biomes, colors, missing;
  _ModuleWorld(this._world)
      : revision = _world.revision,
        bottom = _world.bottom,
        top = _world.top,
        fluid = _world.fluid,
        bendStep = _world.bendStep,
        regions = _names(_world.regions),
        biomes = _names(_world.biomes),
        colors = _names(_world.colors),
        missing = _names(_world.missing);

  @override
  List<String> ground(int x, int z) => _names(_ask(() => _world.ground(x, z)));

  @override
  void fill(Map<Ground, TypedData> targets, NoiseArea area, int from, int to) {
    final JSObject arrays = JSObject();
    targets.forEach((Ground ground, TypedData target) => arrays[ground.name] = target.jsify());
    _ask(() => _world.fill(arrays, _Grid.of(area), from, to));
  }

  @override
  Int32List solids(int x, int z, int width, int depth) => _ask(() => _world.solids(x, z, width, depth)).toDart;
}

class _ModuleCave implements IrisCarving {
  final _Cave _cave;
  @override
  final String seed;
  @override
  final List<String> biomes;
  @override
  final bool dense;
  _ModuleCave(this._cave)
      : seed = _cave.seed,
        biomes = _names(_cave.biomes),
        dense = _cave.density;

  @override
  Future<CaveBlocks?> blocks(BlockBox box, bool Function() active, {bool density = false}) async {
    final _CaveView view = _ask(() => _cave.view(
        _Box(x: box.x, y: box.y, z: box.z, width: box.width, height: box.height, depth: box.depth, step: box.step)));
    if (!await inPieces(0, view.pieces, 1, active, (int piece, int _) => _ask(() => view.carve(piece)))) return null;
    final Uint8List cells = Uint8List(box.blocks);
    _ask(() => view.cells(cells.toJS));
    if (!density) return (cells: cells, density: null);
    final int layer = box.width * box.depth;
    final Float32List values = Float32List(box.blocks);
    final bool done = await inPieces(0, box.height, 1, active, (int from, int to) =>
        _ask(() => view.density(Float32List.sublistView(values, from * layer, to * layer).toJS, from)));
    return done ? (cells: cells, density: values) : null;
  }
}
