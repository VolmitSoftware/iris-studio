part of 'studio.dart';

/// The nodes on a sheet that can be moved and scaled. One [Surface] on top
/// takes the pointer, the nodes below it take the keyboard.
class _DesignCanvas extends StatefulWidget {
  final _Studio app;
  final _DesignState ui;
  final double width, height;
  const _DesignCanvas(this.app, this.ui, this.width, this.height);
  @override
  State<_DesignCanvas> createState() => _DesignCanvasState();
}

/// A wire in the hand: from a node, or backwards from a port.
typedef _Pull = ({int? from, (int node, int port)? to, bool loosened});

class _DesignCanvasState extends State<_DesignCanvas> {
  static const double _least = .2, _most = 1.6;
  _DesignState get ui => widget.ui;
  Design get design => ui.design;

  NodeHit? _hot;
  _Pull? _pull;
  Spot _tip = (x: 0, y: 0);
  int? _moving;
  Spot _grip = (x: 0, y: 0);
  (double, double)? _panned;

  /// Every wire with the ends it was laid for.
  final Map<(int, int), (Spot, Spot, List<Spot>)> _wires = <(int, int), (Spot, Spot, List<Spot>)>{};
  Object? _laid;

  @override
  void initState() {
    super.initState();
    ui.canvas = this;
  }

  @override
  void dispose() {
    if (ui.canvas == this) ui.canvas = null;
    super.dispose();
  }

  Spot _world(double x, double y) => (x: (x - ui.x) / ui.zoom, y: (y - ui.y) / ui.zoom);
  Spot _outlet(int id) => (x: ui.places[id]!.x + NodeBox.width, y: ui.places[id]!.y + NodeBox.output.y);
  Spot _inlet(int id, int port) => (x: ui.places[id]!.x, y: ui.places[id]!.y + NodeBox.input(port).y);

  void _frame() {
    if (!ui.framed) return _reveal();
    ui.sought = null;
    double right = 1, bottom = 1, left = double.infinity, top = double.infinity;
    for (final MapEntry<int, Spot>(key: int id, value: Spot place) in ui.places.entries) {
      left = math.min(left, place.x);
      top = math.min(top, place.y);
      right = math.max(right, place.x + NodeBox.width);
      bottom = math.max(bottom, place.y + NodeBox.heightOf(design, id));
    }
    const double margin = 24;
    ui
      ..zoom = math.min(1.0, math.min((widget.width - 2 * margin) / (right - left), (widget.height - 2 * margin) / (bottom - top))).clamp(_least, 1)
      ..x = (widget.width - (left + right) * ui.zoom) / 2
      ..y = (widget.height - (top + bottom) * ui.zoom) / 2;
  }

  /// Moves the canvas as little as it takes to show the node that is sought.
  void _reveal() {
    final int? id = ui.sought;
    final Spot? place = ui.places[id];
    ui.sought = null;
    if (id == null || place == null) return;
    double shift(double start, double end, double room) =>
        start < 16 || end - start > room - 32 ? 16 - start : math.min(0, room - 16 - end);
    final double left = ui.x + place.x * ui.zoom, top = ui.y + place.y * ui.zoom;
    ui
      ..x += shift(left, left + NodeBox.width * ui.zoom, widget.width)
      ..y += shift(top, top + NodeBox.heightOf(design, id) * ui.zoom, widget.height);
  }

  void _zoomAt(double x, double y, double factor) {
    final double next = (ui.zoom * factor).clamp(_least, _most);
    final Spot under = _world(x, y);
    ui
      ..framed = false
      ..zoom = next
      ..x = x - under.x * next
      ..y = y - under.y * next;
  }

  void zoomBy(double factor) => setState(() => _zoomAt(widget.width / 2, widget.height / 2, factor));

  void _pan(double dx, double dy) => setState(() {
    ui
      ..framed = false
      ..x += dx
      ..y += dy;
  });

  /// Lays the wires whose ends moved. While a node is dragged the others stay
  /// where they are, even if it covers them.
  void _lay() {
    final Object now = (design, ui.places, _moving == null);
    final bool all = _laid != now && _moving == null;
    _laid = now;
    final List<Box> boxes = <Box>[
      for (final MapEntry<int, Spot>(key: int id, value: Spot place) in ui.places.entries)
        (left: place.x, top: place.y, right: place.x + NodeBox.width, bottom: place.y + NodeBox.heightOf(design, id)),
    ];
    final Set<(int, int)> seen = <(int, int)>{};
    for (final int node in <int>[...design.nodes.keys, Design.output]) {
      for (final (int port, Feed feed) in design.feedsOf(node).indexed) {
        if (feed is! Wire) continue;
        final (int, int) key = (node, port);
        seen.add(key);
        final Spot from = _outlet(feed.from), to = _inlet(node, port);
        final (Spot, Spot, List<Spot>)? old = _wires[key];
        if (!all && old != null && old.$1 == from && old.$2 == to) continue;
        _wires[key] = (from, to, route(from, to, boxes, lane: port));
      }
    }
    _wires.removeWhere(((int, int) key, (Spot, Spot, List<Spot>) wire) => !seen.contains(key));
  }

  NodeHit? _find(double x, double y) => nodeAt(
    design,
    ui.places,
    <(int, int), List<Spot>>{for (final MapEntry<(int, int), (Spot, Spot, List<Spot>)> wire in _wires.entries) wire.key: wire.value.$3},
    _world(x, y),
    8 / ui.zoom,
  );

  // The pointer

  void _hover(double x, double y) {
    final NodeHit? hit = _find(x, y);
    if (hit != _hot) setState(() => _hot = hit);
  }

  void _click(double x, double y) {
    final NodeHit? hit = _find(x, y);
    ui.pick(hit?.node, hit?.port);
  }

  void _start(double x, double y) {
    final NodeHit? hit = _find(x, y);
    final Spot at = _world(x, y);
    setState(() {
      _tip = at;
      switch (hit) {
        case (:final int node, port: null, socket: true):
          _pull = (from: node, to: null, loosened: false);
        case (:final int node, port: final int port?, socket: true):
          final Feed feed = design.feedsOf(node)[port];
          _pull = (from: feed is Wire ? feed.from : null, to: (node, port), loosened: feed is Wire);
        case (:final int node, port: null, socket: false):
          _moving = node;
          _grip = (x: at.x - ui.places[node]!.x, y: at.y - ui.places[node]!.y);
          ui.framed = false;
        case null || (node: _, port: _, socket: _):
          _panned = (x, y);
      }
    });
    if (_moving != null) ui.pick(_moving);
  }

  void _drag(double x, double y) {
    if (_panned case (final double px, final double py)) {
      _panned = (x, y);
      return _pan(x - px, y - py);
    }
    final Spot at = _world(x, y);
    setState(() {
      _tip = at;
      if (_pull != null) {
        final NodeHit? hit = _find(x, y);
        _hot = hit != null && (hit.socket || hit.port == null) ? hit : null;
        return;
      }
      final int? node = _moving;
      if (node == null) return;
      ui
        ..arranged = false
        ..places = <int, Spot>{...ui.places, node: _straight(node, (x: at.x - _grip.x, y: at.y - _grip.y))};
    });
  }

  /// Pulls a node onto the height where one of its wires is straight.
  Spot _straight(int node, Spot place) {
    for (final (int port, Feed feed) in design.feedsOf(node).indexed) {
      if (feed is! Wire) continue;
      final double y = _outlet(feed.from).y - NodeBox.input(port).y;
      if ((y - place.y).abs() < 5) return (x: place.x, y: y);
    }
    for (final (int user, int port) in design.usesOf(node)) {
      final double y = _inlet(user, port).y - NodeBox.output.y;
      if ((y - place.y).abs() < 5) return (x: place.x, y: y);
    }
    return place;
  }

  void _drop(bool cancelled) {
    final _Pull? pull = _pull;
    final NodeHit? hit = _hot;
    final bool moved = _moving != null;
    setState(() {
      _pull = _moving = _panned = null;
    });
    if (moved) ui.keep();
    if (pull == null || cancelled) return;
    if (pull.from case final int from?) {
      _connect(from, pull, hit);
    } else if (pull.to case (final int node, final int port)?) {
      if (hit == null || hit.node == node) {
        widget.app._feedPort(node, port, at: (x: _tip.x - NodeBox.width, y: _tip.y - NodeBox.output.y));
      } else if (hit.node != Design.output) {
        _attempt(hit.node, node, port, design);
      }
    }
  }

  void _connect(int from, _Pull pull, NodeHit? hit) {
    final (int, int)? before = pull.loosened ? pull.to : null;
    if (hit == null) {
      if (before case (final int node, final int port)?) return ui.apply(design.disconnect(node, port));
      return widget.app._useNode(from, at: (x: _tip.x, y: _tip.y - NodeBox.input(0).y));
    }
    final int? port = hit.port ?? (hit.node == from ? null : design.freePort(from, hit.node));
    if (hit.node == from || (hit.node, port) == before) return;
    if (port == null) return design.feedsOf(hit.node).isEmpty ? null : _attempt(from, hit.node, 0, design);
    _attempt(from, hit.node, port, before == null ? design : design.disconnect(before.$1, before.$2));
  }

  void _attempt(int from, int node, int port, Design base) {
    if (base.refusal(from, node, port) case final String reason) {
      return widget.app.setState(() => widget.app.message = reason);
    }
    ui
      .._select(node)
      ..apply(base.connect(from, node, port));
  }

  // The picture

  @override
  Widget build(BuildContext context) {
    _frame();
    _lay();
    final StudioColors colors = StudioColors(context.isDark);
    final Spot low = _world(-40, -40), high = _world(widget.width + 40, widget.height + 40);
    bool seen(double left, double top, double right, double bottom) =>
        right >= low.x && left <= high.x && bottom >= low.y && top <= high.y;
    final List<int> visible = <int>[
      for (final MapEntry<int, Spot>(key: int id, value: Spot place) in ui.places.entries)
        if (seen(place.x, place.y, place.x + NodeBox.width, place.y + NodeBox.heightOf(design, id))) id,
    ]..sort((int a, int b) {
      final Spot from = ui.places[a]!, to = ui.places[b]!;
      return from.x == to.x ? from.y.compareTo(to.y) : from.x.compareTo(to.x);
    });
    final _Pull? pull = _pull;
    final (int, int)? lifted = pull != null && pull.loosened ? pull.to : null;
    final SheetLine? wire = switch (pull) {
      null => null,
      (from: final int from?, to: _, loosened: _) => (points: route(_outlet(from), _tip, const <Box>[]), color: colors.link, width: 2),
      (from: _, to: (final int node, final int port)?, loosened: _) => (points: route(_tip, _inlet(node, port), const <Box>[]), color: colors.link, width: 2),
      _ => null,
    };
    return Stack(clipOverflow: true, children: <Widget>[
      Container(width: widget.width, height: widget.height, color: colors.inset),
      Positioned(
        left: 0,
        top: 0,
        width: widget.width,
        height: widget.height,
        child: PlatformSlot(
          noiseSheetSlot,
          NoiseSheet(ui.x, ui.y, ui.zoom, <SheetLine>[
            for (final MapEntry<(int, int), (Spot, Spot, List<Spot>)>(:(int, int) key, :(Spot, Spot, List<Spot>) value) in _wires.entries)
              if (key != lifted && _wireSeen(value.$3, seen)) _line(key, value.$3, colors),
            ?wire,
          ], Stack(clipOverflow: false, children: <Widget>[
            for (final int id in visible)
              Positioned(
                key: ValueKey<int>(id),
                left: ui.places[id]!.x,
                top: ui.places[id]!.y,
                width: NodeBox.width,
                height: NodeBox.heightOf(design, id),
                child: _node(id),
              ),
          ])),
          fallback: const SizedBox.shrink(),
        ),
      ),
      Positioned(
        left: 0,
        top: 0,
        width: widget.width,
        height: widget.height,
        child: Surface(
          null,
          widget.width,
          widget.height,
          'Noise canvas',
          arrows: false,
          cursor: _pull != null
              ? SurfaceCursor.crosshair
              : _moving != null || _panned != null
              ? SurfaceCursor.grabbing
              : switch (_hot) {
                  (node: _, port: _, socket: true) => SurfaceCursor.crosshair,
                  null => SurfaceCursor.grab,
                  _ => SurfaceCursor.pointer,
                },
          pick: _click,
          hover: _hover,
          dragStart: _start,
          dragUpdate: _drag,
          dragEnd: _drop,
          pan: _pan,
          wheelAt: (double x, double y, double delta) => setState(() => _zoomAt(x, y, math.exp(-delta / 500))),
          clearSelection: () => ui.select(null),
        ).widget(),
      ),
    ]);
  }

  static bool _wireSeen(List<Spot> points, bool Function(double, double, double, double) seen) {
    double left = points.first.x, right = left, top = points.first.y, bottom = top;
    for (final Spot point in points) {
      left = math.min(left, point.x);
      right = math.max(right, point.x);
      top = math.min(top, point.y);
      bottom = math.max(bottom, point.y);
    }
    return seen(left, top, right, bottom);
  }

  SheetLine _line((int, int) key, List<Spot> points, StudioColors colors) {
    final (int node, int port) = key;
    final Wire feed = design.feedsOf(node)[port] as Wire;
    final bool marked = ui.selected == node && (ui.port == null || ui.port == port) || ui.selected == feed.from;
    final bool hot = _hot != null && !_hot!.socket && _hot!.node == node && _hot!.port == port;
    final bool used = node == Design.output || design.used.contains(node);
    return (
      points: points,
      color: marked ? colors.link : hot ? colors.ink : used ? colors.muted : colors.border,
      width: marked && ui.port == port || hot ? 2.5 : 1.75,
    );
  }

  Widget _node(int id) {
    final _Studio app = widget.app;
    final DesignNode? node = design.nodes[id];
    final List<Feed> feeds = design.feedsOf(id);
    final List<String> text = node != null && feeds.isEmpty ? app._sourceText(node) : const <String>[];
    final bool selected = ui.selected == id, solo = ui.solo == id, used = node == null || design.used.contains(id);
    final NodeHit? hot = _hot;
    final int? port = hot != null && hot.node == id && hot.socket ? hot.port ?? -1 : null;
    final NoiseColours palette = ui.shown.palette;
    final String title = app._nodeTitle(id);
    return app.part((ui, node ?? design.result, title, selected, solo, used, port, palette), () {
      final StudioColors colors = app.paint;
      final double height = NodeBox.heightOf(design, id);
      return Stack(clipOverflow: false, children: <Widget>[
        Container(
          width: NodeBox.width,
          height: height,
          decoration: BoxDecoration(
            color: colors.panel,
            border: Border.all(color: selected ? colors.link : colors.border),
            borderRadius: Radius.sm,
          ),
          child: _Press(
            'Select $title',
            () => ui.select(id),
            fill: true,
            flat: true,
            height: height - 2,
            padding: 0,
            child: SizedBox(
              height: height - 2,
              child: Stack(children: <Widget>[
                SizedBox(width: NodeBox.width - 2, height: height - 2),
                Positioned(
                  left: NodeBox.pad + 1,
                  top: 0,
                  width: NodeBox.width - 2 * NodeBox.pad - 6,
                  height: NodeBox.header,
                  child: Row(children: <Widget>[
                    Expanded(child: label(title, size: 12, bold: true, muted: !used)),
                    if (solo) label('Solo', size: 11, color: colors.warning),
                  ]),
                ),
                Positioned(left: 0, top: NodeBox.header - 1, width: NodeBox.width - 2, height: 1, child: Container(color: colors.divider)),
                for (final (int i, Feed feed) in feeds.indexed)
                  Positioned(
                    left: NodeBox.pad + 2,
                    top: NodeBox.input(i).y - NodeBox.row / 2 - 1,
                    width: _text,
                    height: NodeBox.row,
                    child: Row(spacing: 4, children: <Widget>[
                      Expanded(child: label(design.portOf(id, i).label, size: 11, muted: true)),
                      if (feed is Level) label(_short(feed.value), size: 11),
                    ]),
                  ),
                if (text.isNotEmpty)
                  Positioned(
                    left: NodeBox.pad + 2,
                    top: NodeBox.header + NodeBox.pad - 1,
                    width: _text,
                    height: NodeBox.picture,
                    child: stack(<Widget>[
                      for (final (int i, String line) in text.indexed)
                        label(line.replaceAll('_', '_\u200b'), size: 11, muted: true, lines: i == 0 ? _lines + 1 - text.length : 1),
                    ], gap: 2),
                  ),
                Positioned(
                  left: NodeBox.width - NodeBox.picture - NodeBox.pad - 1,
                  top: NodeBox.header + NodeBox.pad - 1,
                  width: NodeBox.picture,
                  height: NodeBox.picture,
                  child: app._nodePicture(id, NodeBox.picture),
                ),
              ]),
            ),
          ),
        ),
        for (final (int i, Feed feed) in feeds.indexed) _socket(NodeBox.input(i), feed is Wire, port == i, colors),
        if (node != null) _socket(NodeBox.output, design.usesOf(id).isNotEmpty, port == -1, colors),
      ]);
    });
  }

  /// How many lines of text fit beside the picture.
  static const int _lines = 4;
  static const double _text = NodeBox.width - NodeBox.picture - 3 * NodeBox.pad - 6;

  static Widget _socket(Spot at, bool connected, bool hot, StudioColors colors) {
    final double size = hot ? 13 : 9;
    return Positioned(
      left: at.x - size / 2,
      top: at.y - size / 2,
      width: size,
      height: size,
      child: Container(
        decoration: BoxDecoration(
          color: hot ? colors.link : connected ? colors.muted : colors.panel,
          border: Border.all(color: hot ? colors.link : colors.muted),
          borderRadius: Radius.md,
        ),
      ),
    );
  }
}

String _short(double value) => '${plain(double.parse(value.toStringAsPrecision(4)))}';
