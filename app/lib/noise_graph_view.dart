part of 'studio.dart';

/// Each row is one real composite or fracture entry. Connecting a row moves
/// its complete subtree in the same history edit as changing its parent.
extension _NoiseGraphView on _Studio {
  Widget noiseTree(NoiseGraph graph, List<List<int>> nodes) {
    final ui = noiseUI;
    final current = ui.node;
    final connecting = ui.connecting;
    final active = current.join('.');
    final output = flagOr(
          graph.doc['multiplicitive'],
          IrisGenerator.multiplicitive,
        )
        ? 'Multiply layers'
        : 'Weighted average';
    final options = <List<int>>[[], ...nodes];
    bool available(List<int> node) => graph.canConnect(current, node);

    void attach(List<int> parent) {
      mutate((doc) {
        ui.node = NoiseGraph(doc).connect(current, parent);
        ui.connecting = false;
      });
    }

    Widget branch(List<int> node, bool odd) {
      final root = node.isEmpty;
      final target = connecting && available(node);
      final item = graph.at(node);
      final id = node.join('.');
      final key = node.map((v) => v + 1).join('.');
      final selected = !root && id == active;
      final title = root ? output : NoiseGraph.label(item);
      final value = item is Json
          ? item['opacity'] ?? plain(IrisNoiseGenerator.opacity)
          : null;
      final disabled = item is Json && !flagOr(item['enabled'], IrisNoiseGenerator.enabled);
      final tip = root
          ? 'Open output settings'
          : '${node.length == 1 ? "Layer" : "Fracture"} $key · $title · ${settingPointer(NoiseGraph.trail(node))}';
      final name = target
          ? (root ? 'Connect to output' : 'Connect to noise $id')
          : root
          ? 'Noise output'
          : 'Select noise $id';
      return Container(
        color: paint.propertyBackground(node.length, odd),
        child: _Press(
          name,
          connecting
              ? (target ? () => attach(node) : null)
              : () => setState(() {
                  if (root) {
                    ui.section = 'Output';
                  } else {
                    ui.node = node;
                  }
                }),
          tip: target
              ? (root
                    ? 'Make this a top-level layer'
                    : 'Use the selected branch to distort $title')
              : tip,
          fill: true,
          active: selected,
          height: 38,
          padding: 6,
          child: Row(
            spacing: 6,
            children: [
              if (!root)
                SizedBox(
                  width: math.min(5, node.length) * 12.0,
                  height: 38,
                  child: Stack(
                    children: [
                      SizedBox(width: math.min(5, node.length) * 12.0, height: 38),
                      for (var i = 0; i < math.min(5, node.length); i++)
                        Positioned(
                          left: i * 12.0 + 2,
                          top: 0,
                          bottom: 0,
                          width: 1,
                          child: Container(color: paint.border),
                        ),
                      Positioned(
                        top: 19,
                        right: 0,
                        width: 10,
                        height: 1,
                        child: Container(color: paint.border),
                      ),
                    ],
                  ),
                ),
              _NoiseThumbnail(this, ui, graph.doc, node, root ? 'Output sketch' : 'Layer $key sketch',
                  key: ValueKey('noise-sketch-$id')),
              if (!root) label(key, size: 11, mono: true, muted: true),
              Expanded(
                child: label(
                  title,
                  size: 12,
                  bold: root || selected,
                  muted: disabled || connecting && !target,
                ),
              ),
              if (target)
                ArcaneIcon.cornerDownRight(size: IconSize.sm)
              else if (disabled || value != null)
                label(
                  disabled ? 'Off' : '×${value is num && '$value'.length > 6 ? value.toStringAsPrecision(3) : value}',
                  mono: true,
                  size: 11,
                  muted: true,
                ),
            ],
          ),
        ),
      );
    }

    return stack([
      if (connecting)
        Row(
          children: [
            Expanded(
              child: hint('Select a new parent for the highlighted branch.'),
            ),
            tool(
              'Cancel connection',
              () => setState(() => ui.connecting = false),
              icon: ArcaneIcon.x,
            ),
          ],
        ),
      for (final (i, node) in options.indexed) branch(node, i.isOdd),
      if (current.isNotEmpty && options.any(available) && !connecting)
        rowItem(
          'Connect noise',
          () => setState(() => ui.connecting = true),
          text: 'Move branch…',
          leading: ArcaneIcon.gitBranch(size: IconSize.sm),
          tip: 'Move this layer and its children to another part of the generator',
        ),
    ], gap: 0);
  }

  Widget noiseStyleChain(NoiseGraph graph, List<dynamic> trail) {
    var current = _Fields(
      this,
      graph.doc,
      trail: [...trail, 'style'],
      prefix: 'Style',
    );
    final rows = <Widget>[];
    for (var i = 0; ; i++) {
      final parent = current;
      final warp = parent.get('fracture');
      if (warp == null) {
        rows.add(
          rowItem(
            'Add style warp',
            () => chooseNoise('', (name) {
              final bool unset = parent.object == null;
              parent.update((d) {
                if (unset) d['style'] = IrisNoiseGenerator.style['style'];
                d['fracture'] = {'style': name, 'zoom': .35, 'multiplier': 18};
              });
            }),
            leading: ArcaneIcon.gitBranchPlus(size: IconSize.sm),
            tip: 'Distort the style coordinates before computing the layer',
          ),
        );
        break;
      }
      final n = i + 1;
      final linked = parent.child('fracture', prefix: 'Warp $n');
      final title = warp is Json ? NoiseGraph.label({'style': warp}) : '$warp';
      rows.add(
        Container(
          color: paint.propertyBackground(n, i.isOdd),
          child: inset(
            stack([
              Row(
                children: [
                  label('Warp $n', size: 11, muted: true),
                  Expanded(
                    child: rowItem(
                      'Choose warp $n',
                      warp is String
                          ? () => openResource('$warp.json')
                          : () => chooseNoise(
                              title,
                              (name) => linked.update((d) {
                                d
                                  ..remove('expression')
                                  ..remove('imageMap')
                                  ..['style'] = name;
                              }),
                            ),
                      text: title,
                      trailing: ArcaneIcon.chevronDown(size: IconSize.xs),
                    ),
                  ),
                  tool(
                    'Warp $n settings',
                    () => linked.open(),
                    icon: ArcaneIcon.pencil,
                  ),
                  tool(
                    'Remove warp $n',
                    () => parent.set(
                      'fracture',
                      warp is Json ? warp['fracture'] : null,
                    ),
                    icon: ArcaneIcon.x,
                    tip: 'Remove this warp and keep its children',
                  ),
                ],
              ),
              if (warp is Json) ...[
                linked.number('zoom', IrisGeneratorStyle.zoom, title: 'Zoom', width: 92),
                linked.number(
                  'multiplier',
                  IrisGeneratorStyle.multiplier,
                  title: 'Strength',
                  width: 92,
                ),
                linked.number(
                  'exponent',
                  IrisGeneratorStyle.exponent,
                  title: 'Exponent',
                  width: 92,
                ),
              ],
            ], gap: 4),
            x: 6,
            y: 4,
          ),
        ),
      );
      if (warp is! Json) break;
      current = linked;
    }
    return stack(rows, gap: 2);
  }
}

/// One layer sampled on its own. The last picture stays while the next is due.
class _NoiseThumbnail extends StatefulWidget {
  final _Studio app;
  final _NoiseState ui;
  final Json doc;
  final List<int> node;
  final String alt;
  const _NoiseThumbnail(this.app, this.ui, this.doc, this.node, this.alt, {super.key});
  @override
  State<_NoiseThumbnail> createState() => _NoiseThumbnailState();
}

class _NoiseThumbnailState extends State<_NoiseThumbnail> {
  final LatestSketch<NoiseGrid> _latest = LatestSketch<NoiseGrid>();
  Object? _asked, _drawn;
  NoiseGrid? _grid;
  Pixels? _image;
  bool _failed = false;

  void _ask() {
    final _NoiseState ui = widget.ui;
    final Pack? source = ui.source;
    final Object key = (ui, ui.inputs, ui.file, ui.seed, ui.x, ui.z, ui.span, widget.app.noiseAtlas.revision);
    if (source == null || key == _asked) return;
    _asked = key;
    final NoiseRequest request = ui.request(36);
    final int seed = ui.seed;
    final Json doc = widget.doc;
    final List<int> node = List<int>.of(widget.node);
    _latest.ask(() => widget.app.sketches.noise(source, seed, request, solo: node, override: doc),
        (NoiseGrid grid) => setState(() {
          _grid = grid;
          _failed = false;
        }),
        (Object _) => setState(() => _failed = true));
  }

  @override
  void initState() {
    super.initState();
    _ask();
  }

  @override
  void didUpdateWidget(_NoiseThumbnail oldWidget) {
    super.didUpdateWidget(oldWidget);
    _ask();
  }

  @override
  void dispose() {
    _latest.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final NoiseGrid? grid = _grid;
    final Object look = (grid, widget.ui.palette, widget.ui.fit);
    if (grid != null && _drawn != look) {
      _drawn = look;
      _image = (widget.ui.fit ? grid.fitted() : grid).image(colours: widget.ui.palette);
    }
    final Pixels? image = _image;
    return SizedBox(
      width: 30,
      child: _failed
          ? Center(child: ArcaneIcon.triangleAlert(size: IconSize.sm))
          : image == null ? null : picture(image, width: 30, height: 30, alt: widget.alt),
    );
  }
}
