import 'dart:collection';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_gpu/gpu.dart' as gpu;
import 'package:vector_math/vector_math.dart' show Vector4;

/// The shader pairs of shaders/, in the order that a picture uses them.
enum RegionPass {
  sky('sky', 'sky'),
  cut('cut', 'cut'),
  quads('quad', 'quad'),
  holes('quad', 'quad_holes'),
  shapes('shape', 'shape'),
  wetShapes('shape', 'shape_wet');

  final String vertex, fragment;
  const RegionPass(this.vertex, this.fragment);

  /// Draws records of a mesh. The others draw one square.
  bool get mesh => index >= RegionPass.quads.index;
  bool get culled => this == quads || this == holes;
}

/// The graphics card as every view uses it: shaders, spare memory and the
/// pictures that are on their way.
class RegionGpu {
  // The default of the context is unknown on displays with a wide gamut.
  static const gpu.PixelFormat _color = gpu.PixelFormat.r8g8b8a8UNormInt;
  final gpu.GpuContext context;
  final gpu.ShaderLibrary _shaders;
  final Map<RegionPass, _Program> _programs = <RegionPass, _Program>{};
  final gpu.DeviceBuffer _corners;
  final bool _smooth;
  final Set<RegionPass> _warm = <RegionPass>{};
  int _sent = 0, _done = 0;

  RegionGpu._(this.context, this._shaders)
    : _corners = context.createDeviceBufferWithCopy(
          ByteData.sublistView(Float32List.fromList(const <double>[0, 0, 1, 0, 0, 1, 1, 1]))),
      _smooth = context.doesSupportOffscreenMSAA;

  /// Null where Flutter draws without Impeller, or has no Flutter GPU.
  static Future<RegionGpu?> open() async {
    try {
      final gpu.GpuContext context = gpu.gpuContext;
      final gpu.ShaderLibrary? shaders = await gpu.ShaderLibrary.fromAsset('build/region.shaderbundle');
      return shaders == null ? null : RegionGpu._(context, shaders);
    } on Exception {
      return null;
    }
  }

  // Flutter GPU frees memory with the garbage of Dart, which knows nothing of
  // its size. So everything large is used again.
  late final _Shelf<int, gpu.DeviceBuffer> _buffers = _Shelf<int, gpu.DeviceBuffer>(this, 64 << 20,
      (int size) => context.createDeviceBuffer(gpu.StorageMode.hostVisible, size), (int size) => size);
  late final _Shelf<RegionImage, gpu.Texture> _images = _Shelf<RegionImage, gpu.Texture>(this, 16 << 20, (RegionImage i) =>
      context.createTexture(gpu.StorageMode.hostVisible, i.width, i.height, format: i.format,
          mipLevelCount: i.levels, enableRenderTargetUsage: false), (RegionImage i) => i.bytes);
  late final _Shelf<(int, int), RegionTarget> _targets = _Shelf<(int, int), RegionTarget>(this, 128 << 20,
      ((int, int) size) => RegionTarget._(size, context.createTexture(gpu.StorageMode.devicePrivate, size.$1, size.$2,
          format: _color)), ((int, int) size) => size.$1 * size.$2 * 4);
  final LinkedHashMap<(int, int, bool), (gpu.Texture?, gpu.Texture)> _depths =
      LinkedHashMap<(int, int, bool), (gpu.Texture?, gpu.Texture)>();

  gpu.DeviceBuffer buffer(int bytes) {
    int size = 1 << 16;
    while (size < bytes) {
      size <<= 1;
    }
    return _buffers.take(size);
  }

  gpu.Texture image(RegionImage kind) => _images.take(kind);

  RegionTarget target(int width, int height) => _targets.take(RegionTarget._step(width, height));

  void freeBuffer(gpu.DeviceBuffer buffer) => _buffers.give(buffer.sizeInBytes, buffer);
  void freeImage(RegionImage kind, gpu.Texture image) => _images.give(kind, image);
  void freeTarget(RegionTarget target) => _targets.give(target._size, target);

  /// What the pictures of a size draw into. Only the last few sizes stay.
  (gpu.Texture?, gpu.Texture) _attachments((int, int) size, bool smooth) {
    final (int, int, bool) key = (size.$1, size.$2, smooth);
    final (gpu.Texture?, gpu.Texture) found = _depths.remove(key) ?? (
      smooth ? _transient(size, _color, 4) : null,
      _transient(size, context.defaultDepthStencilFormat, smooth ? 4 : 1),
    );
    _depths[key] = found;
    if (_depths.length > 4) _depths.remove(_depths.keys.first);
    return found;
  }

  gpu.Texture _transient((int, int) size, gpu.PixelFormat format, int samples) => context.createTexture(
      gpu.StorageMode.deviceTransient, size.$1, size.$2, format: format, sampleCount: samples, enableShaderReadUsage: false);

  /// Starts a picture of [width] x [height] pixels in the corner of [target].
  /// [smooth] takes four samples along the edges of blocks.
  RegionFrame begin(RegionTarget target, int width, int height, {bool smooth = true}) {
    final (gpu.Texture? color, gpu.Texture depth) = _attachments(target._size, smooth && _smooth);
    final gpu.CommandBuffer commands = context.createCommandBuffer();
    final gpu.RenderPass pass = commands.createRenderPass(gpu.RenderTarget.singleColor(
      color == null
          ? gpu.ColorAttachment(texture: target.texture, clearValue: Vector4.zero())
          : gpu.ColorAttachment(texture: color, resolveTexture: target.texture, clearValue: Vector4.zero(),
              storeAction: gpu.StoreAction.multisampleResolve),
      depthStencilAttachment: gpu.DepthStencilAttachment(texture: depth, depthClearValue: 1),
    ));
    pass
      ..setViewport(gpu.Viewport(width: width, height: height))
      ..setScissor(gpu.Scissor(width: width, height: height))
      ..setDepthCompareOperation(gpu.CompareFunction.lessEqual)
      ..setPrimitiveType(gpu.PrimitiveType.triangleStrip)
      ..setWindingOrder(gpu.WindingOrder.counterClockwise);
    return RegionFrame._(this, commands, pass, color != null);
  }

  /// Compiles one more pair of shaders for [passes] and tells whether all are there. This thread
  /// waits for the compiler, and all of them at once would hold up the window for seconds.
  bool warm(Iterable<RegionPass> passes) {
    final RegionPass? next = passes.where((RegionPass p) => !_warm.contains(p)).firstOrNull;
    if (next == null) return true;
    final RegionTarget target = this.target(1, 1);
    final RegionImage kind = RegionImage(gpu.PixelFormat.r8g8b8a8UNormInt, 1, 1);
    final gpu.Texture blank = image(kind);
    final RegionFrame frame = begin(target, 1, 1);
    frame
      ..use(next, looks: blank, tiles: blank, planes: blank, cut: blank)
      ..block(Float32List(RegionFrame.words));
    if (next.mesh) {
      final gpu.DeviceBuffer record = buffer(8);
      frame.section(record, 0);
      frame.records(record, 0, 1);
      freeBuffer(record);
    } else {
      frame.square();
    }
    frame.submit((bool _) {});
    freeTarget(target);
    freeImage(kind, blank);
    _warm.add(next);
    return passes.every(_warm.contains);
  }
}

/// A texture that the program fills.
final class RegionImage {
  final gpu.PixelFormat format;
  final int width, height, levels;
  const RegionImage(this.format, this.width, this.height, {this.levels = 1});
  int get bytes => width * height * format.bytesPerBlock * (levels > 1 ? 4 : 3) ~/ 3;

  @override
  bool operator ==(Object other) =>
      other is RegionImage && other.format == format && other.width == width && other.height == height && other.levels == levels;
  @override
  int get hashCode => Object.hash(format, width, height, levels);
}

/// A texture that Flutter shows as [image].
class RegionTarget {
  final (int, int) _size;
  final gpu.Texture texture;
  late final ui.Image image = texture.asImage();
  RegionTarget._(this._size, this.texture);
  int get bytes => _size.$1 * _size.$2 * 4;

  /// Dragging the edge of a window must not ask for new memory at every pixel.
  static (int, int) _step(int width, int height) => ((width + 255) & ~255, (height + 255) & ~255);
  bool fits(int width, int height) => _size == _step(width, height);
}

/// Memory that nobody uses, up to [limit] bytes. Flutter may still show a
/// picture for two frames, so everything rests here for a moment.
class _Shelf<K, T extends Object> {
  static final Stopwatch _clock = Stopwatch()..start();
  static const int _rest = 250;
  final RegionGpu host;
  final int limit;
  final T Function(K) make;
  final int Function(K) bytes;
  final List<(K, T, int sent, int time)> _spare = <(K, T, int, int)>[];
  int _total = 0;
  _Shelf(this.host, this.limit, this.make, this.bytes);

  T take(K key) {
    final int at = _spare.indexWhere(((K, T, int, int) s) =>
        s.$1 == key && s.$3 <= host._done && s.$4 + _rest <= _clock.elapsedMilliseconds);
    if (at < 0) return make(key);
    _total -= bytes(key);
    return _spare.removeAt(at).$2;
  }

  void give(K key, T value) {
    _spare.add((key, value, host._sent, _clock.elapsedMilliseconds));
    _total += bytes(key);
    while (_total > limit) {
      _total -= bytes(_spare.removeAt(0).$1);
    }
  }
}

/// The places where a pair of shaders takes its data.
class _Program {
  final gpu.RenderPipeline pipeline;
  final gpu.UniformSlot? vertexFrame, fragmentFrame, section, vertexLooks, looks, tiles, planes, cut;
  _Program._(this.pipeline, this.vertexFrame, this.fragmentFrame, this.section, this.vertexLooks, this.looks, this.tiles,
      this.planes, this.cut);

  factory _Program(gpu.GpuContext context, gpu.ShaderLibrary shaders, RegionPass pass) {
    final gpu.Shader vertex = shaders['${pass.vertex}.vert']!, fragment = shaders['${pass.fragment}.frag']!;
    gpu.UniformSlot? slot(gpu.Shader shader, String name, bool used) => used ? shader.getUniformSlot(name) : null;
    final bool quads = pass.culled, shapes = pass.mesh && !quads, cut = pass == RegionPass.cut, sky = pass == RegionPass.sky;
    return _Program._(
      context.createRenderPipeline(vertex, fragment, vertexLayout: gpu.VertexLayout(buffers: <gpu.VertexBuffer>[
        pass.mesh
            ? const gpu.VertexBuffer(strideInBytes: 8, stepMode: gpu.VertexStepMode.instance,
                attributes: <gpu.VertexAttribute>[gpu.VertexAttribute(name: 'record', format: gpu.VertexFormat.uint32x2)])
            : const gpu.VertexBuffer(strideInBytes: 8,
                attributes: <gpu.VertexAttribute>[gpu.VertexAttribute(name: 'corner', format: gpu.VertexFormat.float32x2)]),
      ])),
      slot(vertex, 'Frame', !sky), slot(fragment, 'Frame', true), slot(vertex, 'Section', pass.mesh),
      slot(vertex, 'looks', quads), slot(fragment, 'looks', cut), slot(fragment, 'tiles', !sky),
      slot(vertex, 'planes', shapes), slot(fragment, 'cut', cut),
    );
  }
}

/// One picture while it is put together.
class RegionFrame {
  /// The size of the uniform block Frame in shaders/frame.glsl.
  static const int words = 64;
  static const int _step = 256;
  final RegionGpu _host;
  final gpu.CommandBuffer _commands;
  final gpu.RenderPass _pass;
  final gpu.DeviceBuffer _blocks;
  late _Program _program;
  int _next = 0;

  /// Whether a pixel has four samples.
  final bool smooth;
  RegionFrame._(this._host, this._commands, this._pass, this.smooth) : _blocks = _host.buffer(1 << 16);

  void use(RegionPass pass, {gpu.Texture? looks, gpu.Texture? tiles, gpu.Texture? planes, gpu.Texture? cut}) {
    _program = _host._programs[pass] ??= _Program(_host.context, _host._shaders, pass);
    _pass
      ..clearBindings()
      ..bindPipeline(_program.pipeline)
      ..setDepthWriteEnable(pass != RegionPass.sky)
      ..setCullMode(pass.culled ? gpu.CullMode.backFace : gpu.CullMode.none);
    for (final (gpu.UniformSlot? slot, gpu.Texture? texture) in <(gpu.UniformSlot?, gpu.Texture?)>[
      (_program.vertexLooks, looks), (_program.looks, looks), (_program.tiles, tiles), (_program.planes, planes), (_program.cut, cut),
    ]) {
      if (slot != null && texture != null) _pass.bindTexture(slot, texture);
    }
  }

  void block(Float32List values) {
    final int at = _next;
    _next += _step;
    _blocks.overwrite(ByteData.sublistView(values), destinationOffsetInBytes: at);
    final gpu.BufferView view = gpu.BufferView(_blocks, offsetInBytes: at, lengthInBytes: words * 4);
    if (_program.vertexFrame case final gpu.UniformSlot slot?) _pass.bindUniform(slot, view);
    if (_program.fragmentFrame case final gpu.UniformSlot slot?) _pass.bindUniform(slot, view);
  }

  void section(gpu.DeviceBuffer places, int index) => _pass.bindUniform(
      _program.section!, gpu.BufferView(places, offsetInBytes: index * _step, lengthInBytes: 16));

  void records(gpu.DeviceBuffer quads, int first, int count) {
    _pass
      ..bindVertexBuffer(gpu.BufferView(quads, offsetInBytes: first * 8, lengthInBytes: count * 8))
      ..draw(4, instanceCount: count);
  }

  void square() {
    _pass
      ..bindVertexBuffer(gpu.BufferView(_host._corners, offsetInBytes: 0, lengthInBytes: 32))
      ..draw(4);
  }

  /// Sends the picture off. [finished] hears whether the card has drawn it.
  void submit(void Function(bool drawn) finished) {
    final int number = ++_host._sent;
    _host.freeBuffer(_blocks);
    _commands.submit(completionCallback: (bool drawn) {
      _host._done = math.max(_host._done, number);
      finished(drawn);
    });
  }
}
