import 'dart:js_interop';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:iris_studio/region_session.dart' show RegionPace;
import 'package:web/web.dart' as web;

import 'region_shaders.dart';

typedef Gl = web.WebGL2RenderingContext;

/// Programs that are needed at the same time.
enum ShaderSet { overview, caves, close, walk }

class GlProgram {
  final web.WebGLProgram program;
  final Gl gl;
  final Map<String, web.WebGLUniformLocation?> _at = <String, web.WebGLUniformLocation?>{};
  bool linked = false;
  GlProgram(this.gl, this.program);
  web.WebGLUniformLocation? operator [](String name) =>
      _at.putIfAbsent(name, () => gl.getUniformLocation(program, name));
}

/// One WebGL 2 context for every visible volume. Views copy the finished frame
/// out, which keeps the page below the browser's context limit.
class RegionGl {
  final web.HTMLCanvasElement canvas;
  final Gl gl;
  final void Function() _onLost;
  final Map<String, GlProgram> _programs = <String, GlProgram>{};
  late final web.WebGLVertexArrayObject corners = gl.createVertexArray()!, empty = gl.createVertexArray()!;
  late final int layers = (gl.getParameter(Gl.MAX_ARRAY_TEXTURE_LAYERS)! as JSNumber).toDartInt;
  late final bool _background = gl.getExtension('KHR_parallel_shader_compile') != null;
  late final bool _timed = gl.getExtension('EXT_disjoint_timer_query_webgl2') != null;
  bool lost = false;

  /// Quads one 16 bit index range can address.
  static const int batch = 16384;
  static const int _completion = 0x91B1, _elapsed = 0x88BF, _disjoint = 0x8FBB;

  RegionGl._(this.canvas, this.gl, this._onLost) {
    canvas.addEventListener('webglcontextlost', ((web.Event event) {
      if (lost) return;
      lost = true;
      _onLost();
    }).toJS);
    gl.bindVertexArray(corners);
    final Uint16List order = Uint16List(batch * 6);
    for (int i = 0, v = 0; i < order.length; i += 6, v += 4) {
      order[i] = v;
      order[i + 1] = order[i + 4] = v + 1;
      order[i + 2] = order[i + 3] = v + 2;
      order[i + 5] = v + 3;
    }
    gl.bindBuffer(Gl.ELEMENT_ARRAY_BUFFER, gl.createBuffer());
    gl.bufferData(Gl.ELEMENT_ARRAY_BUFFER, order.toJS, Gl.STATIC_DRAW);
  }

  /// Null without WebGL 2 or when the browser would emulate it on the CPU.
  /// The software camera is faster there.
  static RegionGl? open(void Function() lost) {
    final web.HTMLCanvasElement canvas = web.HTMLCanvasElement()..width = 1 ..height = 1;
    final JSObject? gl = canvas.getContext('webgl2', web.WebGLContextAttributes(
      alpha: true, premultipliedAlpha: true, antialias: false, depth: true,
      stencil: false, preserveDrawingBuffer: false,
      failIfMajorPerformanceCaveat: true, powerPreference: 'default',
    ));
    if (gl == null) {
      canvas.width = canvas.height = 0;
      return null;
    }
    final RegionGl host = RegionGl._(canvas, gl as Gl, lost);
    if (!host._emulated) return host;
    host.dispose();
    return null;
  }

  /// Chromium can hand out SwiftShader despite failIfMajorPerformanceCaveat.
  bool get _emulated {
    gl.getExtension('WEBGL_debug_renderer_info');
    final JSAny? name = gl.getParameter(web.WEBGL_debug_renderer_info.UNMASKED_RENDERER_WEBGL) ?? gl.getParameter(Gl.RENDERER);
    final String text = (name as JSString?)?.toDart.toLowerCase() ?? '';
    return const <String>['swiftshader', 'llvmpipe', 'softpipe', 'basic render', 'software'].any(text.contains);
  }

  static List<(String, Set<String>)> _members(ShaderSet set) => switch (set) {
    ShaderSet.overview => const <(String, Set<String>)>[('quad', <String>{'FLAT'}), ('cut', <String>{'FLAT'})],
    ShaderSet.caves => const <(String, Set<String>)>[('quad', <String>{'CAVES'}), ('cut', <String>{'CAVES'})],
    ShaderSet.close => const <(String, Set<String>)>[
      ('quad', <String>{}), ('quad', <String>{'CUTOUT'}), ('cut', <String>{}), ('shape', <String>{}), ('shape', <String>{'WET'}),
    ],
    ShaderSet.walk => const <(String, Set<String>)>[
      ('sky', <String>{}), ('quad', <String>{'WALK'}), ('quad', <String>{'WALK', 'CUTOUT'}),
      ('shape', <String>{'WALK'}), ('shape', <String>{'WALK', 'WET'}),
    ],
  };

  static String _key(String name, Set<String> flags) => '$name ${flags.join(' ')}';

  /// Starts a set and tells whether it can draw. Browsers compile in the
  /// background, so asking again later does not hold up the page.
  bool ready(ShaderSet set) {
    bool all = true;
    for (final (String name, Set<String> flags) in _members(set)) {
      final GlProgram p = _programs.putIfAbsent(_key(name, flags), () => _compile(name, flags));
      if (p.linked) continue;
      if (_background && (gl.getProgramParameter(p.program, _completion) as JSBoolean?)?.toDart == false) {
        all = false;
        continue;
      }
      if (!gl.isContextLost() && (gl.getProgramParameter(p.program, Gl.LINK_STATUS) as JSBoolean?)?.toDart != true) {
        throw StateError('$name $flags: ${gl.getProgramInfoLog(p.program)}');
      }
      p.linked = true;
    }
    return all;
  }

  GlProgram _compile(String name, Set<String> flags) {
    final (String vertex, String fragment) = switch (name) {
      'quad' => (quadVertex(flags), quadFragment(flags)),
      'shape' => (shapeVertex(flags), shapeFragment(flags)),
      'cut' => (cutVertex, cutFragment(flags)),
      _ => (skyVertex, skyFragment),
    };
    final web.WebGLProgram program = gl.createProgram()!;
    for (final (int type, String source) in <(int, String)>[
      (Gl.VERTEX_SHADER, vertex), (Gl.FRAGMENT_SHADER, fragment),
    ]) {
      final web.WebGLShader shader = gl.createShader(type)!;
      gl.shaderSource(shader, source);
      gl.compileShader(shader);
      gl.attachShader(program, shader);
      gl.deleteShader(shader);
    }
    gl.linkProgram(program);
    return GlProgram(gl, program);
  }

  GlProgram use(String name, Set<String> flags) {
    final GlProgram p = _programs[_key(name, flags)]!;
    gl.useProgram(p.program);
    return p;
  }

  void resize(int width, int height) {
    if (canvas.width < width) canvas.width = width;
    if (canvas.height < height) canvas.height = height;
  }

  /// Gives the frame buffers back once no view is left.
  void rest() => canvas.width = canvas.height = 0;

  web.WebGLSync? _sent;
  web.WebGLQuery? _query;
  bool _open = false;
  double _sentAt = 0, _late = 0;

  /// Whose frames are the last one, unless it does not count, and the one in [_query].
  RegionPace? _counting, _timing;
  final Expando<double> _measured = Expando<double>();

  static double get _now => web.window.performance.now();

  /// Whether the last frame is still on the GPU. Sending no second frame
  /// before then keeps the camera at most one frame behind.
  bool get busy {
    final web.WebGLSync? sync = _sent;
    if (sync == null || lost) return false;
    final double since = _now - _sentAt;
    if (gl.clientWaitSync(sync, 0, 0) == Gl.TIMEOUT_EXPIRED) {
      _late = since;
      return true;
    }
    gl.deleteSync(sync);
    _sent = null;
    // A page that looked too late cannot tell a slow frame from a fast one.
    if (_counting case final RegionPace pace? when !_timed && (_late > RegionPace.slow || since <= RegionPace.slow)) {
      _report(pace, _late > RegionPace.slow ? _late : since);
    }
    return false;
  }

  void _report(RegionPace pace, double time) => _measured[pace] = math.max(time, _measured[pace] ?? 0);

  /// Milliseconds the GPU took for an earlier frame of [pace], once. Without
  /// timer queries it is the last moment a frame was seen unfinished, which a busy
  /// page cannot inflate: the GPU goes on without it.
  double? takeTime(RegionPace pace) {
    if (_query case final web.WebGLQuery query? when !_open) {
      if ((gl.getQueryParameter(query, Gl.QUERY_RESULT_AVAILABLE) as JSBoolean?)?.toDart == true) {
        final bool broken = (gl.getParameter(_disjoint) as JSBoolean?)?.toDart == true;
        final double time = (gl.getQueryParameter(query, Gl.QUERY_RESULT)! as JSNumber).toDartDouble / 1e6;
        gl.deleteQuery(query);
        _query = null;
        if (!broken) _report(_timing!, time);
      }
    }
    final double? out = _measured[pace];
    _measured[pace] = null;
    return out;
  }

  /// Starts a frame, whose time counts for [measured].
  void begin(RegionPace? measured) {
    _counting = measured;
    if (measured == null || !_timed || _query != null) return;
    _timing = measured;
    gl.beginQuery(_elapsed, _query = gl.createQuery()!);
    _open = true;
  }

  /// Hands the frame to [target]. Some browsers wait for the GPU in the copy,
  /// so a long one counts as well. Preparing a frame does not.
  void end(web.CanvasRenderingContext2D target, int width, int height) {
    final double copied = _now;
    target
      ..globalCompositeOperation = 'copy'
      ..drawImage(canvas, 0, 0, width, height, 0, 0, width, height);
    if (_open) gl.endQuery(_elapsed);
    _open = false;
    _late = 0;
    _sentAt = _now;
    if (_counting case final RegionPace pace? when _sentAt - copied > RegionPace.slow) _report(pace, _sentAt - copied);
    _sent = gl.fenceSync(Gl.SYNC_GPU_COMMANDS_COMPLETE, 0);
    gl.flush();
  }

  void dispose() {
    lost = true;
    rest();
    (gl.getExtension('WEBGL_lose_context') as web.WEBGL_lose_context?)?.loseContext();
  }
}
