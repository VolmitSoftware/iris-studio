part of 'studio.dart';

extension _DrawingDesign on _Studio {
  /// The design of a file that holds a drawing for several parts.
  Widget drawingDesigner(double w, double h, Json doc) => splitView(
    w,
    h,
    resourcePreview(w < 622 ? math.min(h, w) : h),
    _DrawingEditor(this, doc, const <dynamic>[], key: ValueKey<String>('drawing/$path')),
    width: 396,
  );
}

/// One layer of a drawing seen from above, where a click sets the chosen character of the legend.
class _DrawingEditor extends StatefulWidget {
  final _Studio app;

  /// The open file, and where the drawing is in it.
  final Json doc;
  final List<dynamic> trail;

  /// The part in a recipe that has the drawing.
  final Json part;
  const _DrawingEditor(this.app, this.doc, this.trail, {this.part = const <String, dynamic>{}, super.key});
  @override
  State<_DrawingEditor> createState() => _DrawingEditorState();
}

class _DrawingEditorState extends State<_DrawingEditor> {
  int _layer = 0;
  String? _chosen;
  bool _picks = false;

  /// The spots of a stroke, which is one step of the history.
  final Set<(int, int)> _stroke = <(int, int)>{};
  (int, int)? _last;
  Object? _shown;
  Map<String, String> _blocks = const <String, String>{};
  Json? _paint;

  _Studio get app => widget.app;
  late Drawing _drawing;

  Drawing _of(Object? root) => Drawing(
    widget.trail.fold(root, (Object? at, dynamic step) => at is List ? at[step as int] : (at! as Json)[step])! as Json,
  );

  void _edit(void Function(Drawing drawing) apply) => app.mutate((Json root) => apply(_of(root)));

  /// The block that every character stands for with the materials of the recipe.
  Map<String, String> _palette() {
    final Object subject = (app.pack, app.path);
    if (subject == _shown) return _blocks;
    _shown = subject;
    final Json recipe = widget.trail.isEmpty ? _paint ??= snippetPaint(app.pack, app.path) : widget.doc;
    final List<String> characters = _drawing.inks.keys.toList();
    final Recipe swatches = Recipe(Schemas.copy(_drawing.swatches(recipe, widget.part)) as Json);
    return _blocks = <String, String>{
      if (swatches.issues.isEmpty)
        for (final Voxel voxel in Growth(app.pack, swatches, 0, 0).model().voxels)
          if (voxel.x % Drawing.swatch == 0 && voxel.z == 0) characters[voxel.x ~/ Drawing.swatch]: voxel.block,
    };
  }

  static String? _firstOf(Drawing drawing) =>
      drawing.inks.keys.where((String character) => !flagOr(drawing.inks[character]!.symbol['clear'], DrawingSymbol.clear)).firstOrNull ??
      drawing.inks.keys.firstOrNull;

  static String _name(Json symbol) {
    if (flagOr(symbol['clear'], DrawingSymbol.clear)) return 'Clear';
    final Object? fixture = symbol['fixture'];
    if (fixture != null) {
      final String block = '${fixture is Json ? fixture['block'] : fixture}'.split('[').first;
      return words(block.split(RegExp('[:/]')).last);
    }
    final String role = '${symbol['role'] ?? DrawingSymbol.role}', form = '${symbol['form'] ?? DrawingSymbol.form}';
    return <String>[
      role.isEmpty ? 'Material' : words(role),
      if (form != DrawingSymbol.form) words(form).toLowerCase(),
      if (flagOr(symbol['upper'], DrawingSymbol.upper)) 'on top',
    ].join(' ');
  }

  void _put(Iterable<(int, int)> spots) {
    final (int x, int z) = spots.first;
    if (_picks) {
      final String there = _drawing.takes(x, z) ? _drawing.at(_layer, x, z) : Drawing.blank;
      return setState(() {
        _chosen = there;
        _picks = false;
      });
    }
    final String? character = _chosen;
    if (character == null || spots.every(((int, int) at) => !_drawing.takes(at.$1, at.$2) || _drawing.at(_layer, at.$1, at.$2) == character)) {
      return;
    }
    _edit((Drawing drawing) => drawing.write(_layer, spots, character));
  }

  void _draw((int, int) to) {
    final (int x, int z) = _last ?? to;
    final int steps = math.max((to.$1 - x).abs(), (to.$2 - z).abs());
    setState(() {
      _last = to;
      for (int step = 0; step <= steps; step++) {
        final double t = steps == 0 ? 1 : step / steps;
        _stroke.add(((x + (to.$1 - x) * t).round(), (z + (to.$2 - z) * t).round()));
      }
    });
  }

  void _endStroke(bool cancelled) {
    final List<(int, int)> spots = _stroke.toList();
    setState(() {
      _stroke.clear();
      _last = null;
    });
    if (!cancelled && spots.isNotEmpty) _put(spots);
  }

  Widget _grid(double width) {
    final int cell = (width / (_drawing.width + 2)).floor().clamp(3, 24);
    final DrawingPicture picture = DrawingPicture(_drawing, _layer, cell);
    final Pixels image = picture.draw(
      <String, int>{for (final MapEntry<String, String> block in _blocks.entries) block.key: blockColor(app.widget.atlas, block.value)},
      dark: app.dark,
      marked: _chosen,
      over: <(int, int), String>{if (!_picks) for (final (int, int) spot in _stroke) if (_drawing.takes(spot.$1, spot.$2)) spot: ?_chosen},
    );
    final double w = picture.width.toDouble(), h = picture.height.toDouble();
    return Center(
      child: SizedBox(
        width: w,
        height: h,
        child: Surface(
          image,
          w,
          h,
          'Layer ${_layer + 1}',
          pick: (double x, double y) => _put(<(int, int)>[picture.spot(x, y)]),
          dragStart: (double x, double y) => _draw(picture.spot(x, y)),
          dragUpdate: (double x, double y) => _draw(picture.spot(x, y)),
          dragEnd: _endStroke,
        ).widget(),
      ),
    );
  }

  Widget _chip(String name, String? character, bool active, {Widget? leading}) => _Press(
    name,
    () => setState(() {
      _chosen = character;
      _picks = false;
    }),
    active: active,
    tip: name,
    padding: 5,
    child: Row(
      spacing: 4,
      children: <Widget>[
        leading ?? (_blocks[character] == null ? const SizedBox(width: 18) : app.blockIcon(_blocks[character]!, 18)),
        label(character ?? '', mono: true, size: 12),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    _drawing = _of(widget.doc);
    _blocks = _palette();
    final List<Json> legend = _drawing.legend;
    final int count = _drawing.layers.length;
    _layer = _layer.clamp(0, math.max(0, count - 1));
    if (_chosen != Drawing.blank && !_drawing.inks.containsKey(_chosen)) _chosen = _firstOf(_drawing);
    final int chosen = legend.indexWhere((Json symbol) => Drawing.characters(symbol).contains(_chosen ?? Drawing.blank));
    final Json? ink = chosen < 0 ? null : legend[chosen];
    final String title = ink == null ? '' : _name(ink);
    final _Cursor layers = _Cursor(app, widget.doc, <dynamic>[...widget.trail, 'layers']);
    final List<String> turns = ink == null ? const <String>[] : Drawing.characters(ink).split('');
    return stack(<Widget>[
      Row(
        spacing: 2,
        children: <Widget>[
          const SizedBox(width: 8),
          Expanded(child: label('Layer ${count == 0 ? 0 : _layer + 1} of $count', size: 12)),
          tool('Pick symbol', count == 0 ? null : () => setState(() => _picks = !_picks), icon: ArcaneIcon.pipette, active: _picks),
          tool('Add layer', () {
            _edit((Drawing drawing) => drawing.addLayer(count == 0 ? 0 : _layer + 1));
            if (count > 0) setState(() => _layer++);
          }, icon: ArcaneIcon.plus),
          tool('Duplicate layer', count == 0 ? null : () => layers.duplicate(_layer), icon: ArcaneIcon.copy),
          tool('Remove layer', count < 2 ? null : () => layers.remove(_layer), icon: ArcaneIcon.trash2),
        ],
      ),
      if (count > 1)
        Row(
          spacing: 6,
          children: <Widget>[
            tool('Layer below', _layer == 0 ? null : () => setState(() => _layer--), icon: ArcaneIcon.chevronDown),
            Expanded(
              child: Slider(
                label: 'Layer',
                value: _layer + 1,
                min: 1,
                max: count.toDouble(),
                onChanged: (double next) => setState(() => _layer = next.round() - 1),
              ),
            ),
            tool('Layer above', _layer + 1 >= count ? null : () => setState(() => _layer++), icon: ArcaneIcon.chevronUp),
          ],
        ),
      if (count > 0) LayoutBuilder(builder: (_, BoxConstraints bounds) => _grid(bounds.maxWidth)),
      bar(<Widget>[
        _chip('Erase', Drawing.blank, _chosen == Drawing.blank, leading: ArcaneIcon.eraser(size: IconSize.sm)),
        for (final (int i, Json symbol) in legend.indexed)
          _chip(_name(symbol), Drawing.characters(symbol).split('').firstOrNull, i == chosen),
        tool('Add symbol', () {
          final String next = _drawing.unused;
          _edit((Drawing drawing) => drawing.addSymbol(next));
          setState(() => _chosen = next);
        }, icon: ArcaneIcon.plus),
      ], gap: 2),
      if (ink != null) ...<Widget>[
        Row(
          children: <Widget>[
            Expanded(child: heading(title)),
            tool(
              'Change character',
              () => app.namePanel('Change character', 'Character', Drawing.characters(ink), const <Object?>[],
                  (String to) => _edit((Drawing drawing) => drawing.rename(chosen, to))),
              icon: ArcaneIcon.pencil,
            ),
            tool(
              'Remove symbol',
              legend.length < 2 ? null : () => _edit((Drawing drawing) => drawing.rename(chosen, null)),
              icon: ArcaneIcon.trash2,
            ),
          ],
        ),
        if (turns.length > 1)
          bar(<Widget>[
            for (final (int turn, String character) in turns.indexed) _chip('$title ${turn * 90}°', character, character == _chosen),
          ], gap: 2),
        app.settingForm(widget.doc, <dynamic>[...widget.trail, 'legend', chosen], without: const <String>{'symbol'}, owner: title),
      ],
      if (count > 0) ...<Widget>[
        app.group('Layer'),
        app.settingForm(widget.doc, <dynamic>[...widget.trail, 'layers', _layer]),
      ],
    ], gap: 5);
  }
}
