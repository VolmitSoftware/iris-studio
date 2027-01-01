part of 'studio.dart';

/// The list of parts. The mouse drags a row between two others, or onto the part it is to grow on.
class _PartRows extends StatefulWidget {
  final _Studio app;
  final Recipe recipe;
  final RecipePart selected;

  /// The file that [recipe] was read from. A drag ends once another one is open.
  final Uint8List? source;

  /// The room for the rows, or null above the settings of a narrow window.
  final double? height;
  const _PartRows(this.app, this.recipe, this.selected, this.source, this.height, {super.key});

  @override
  State<_PartRows> createState() => _PartRowsState();
}

class _PartRowsState extends State<_PartRows> {
  List<RecipePart> _rows = <RecipePart>[];
  double _top = 0;
  String _shown = '';

  /// The part under the mouse while it is dragged, and what it brings along.
  RecipePart? _held;
  PartLoad? _load;
  PartLanding? _landing;
  double _y = 0;
  bool _over = false;
  Timer? _roll;

  _Studio get app => widget.app;
  double get _extent => app.narrow ? 40 : 28;

  /// A dragged part can go to the ground, which has a row of its own then.
  int get _count => _rows.length + (_held == null ? 0 : 1);
  double get _view => widget.height ?? _extent * math.min(10, _count);
  double get _limit => math.max(0.0, _count * _extent - _view);
  bool get _stale => !identical(widget.source, app.pack.files[app.path]);

  @override
  void didUpdateWidget(_PartRows old) {
    super.didUpdateWidget(old);
    if (_held != null && !identical(old.source, widget.source)) _forget();
  }

  @override
  void dispose() {
    _forget();
    super.dispose();
  }

  void _forget() {
    if (_held != null) app.designer.letGo = null;
    _held = null;
    _landing = null;
    _roll?.cancel();
    _roll = null;
  }

  bool _take(double y) {
    final RecipePart? part = _rows.elementAtOrNull((y + _top) ~/ _extent);
    if (part == null || _stale) return false;
    if (widget.recipe.kept(part) case final String why) {
      app._refuseMove(why);
      return false;
    }
    setState(() {
      _held = part;
      _load = partLoad(part, app.pack);
      _over = false;
    });
    app.designer.letGo = () {
      if (mounted) setState(_forget);
    };
    return true;
  }

  void _move(double y, {required bool over}) {
    if (_held == null) return;
    _y = y;
    _over = over;
    _aim();
    if (_pull == 0) {
      _roll?.cancel();
      _roll = null;
    } else {
      _roll ??= Timer.periodic(const Duration(milliseconds: 16), (_) => _scroll());
    }
  }

  bool _release({required bool dropped}) {
    final RecipePart? held = _held;
    if (held == null) return false;
    final PartPlace? place = dropped && _inside && !_stale ? widget.recipe.landingAt(_rows, (_y + _top) / _extent).place : null;
    setState(_forget);
    // Dropped on its own row, it is only put back.
    if (place == null || place.parent == held.key) return false;
    final Pack before = app.pack;
    app.placePart(held.key, place);
    return !identical(before, app.pack);
  }

  /// Whether the mouse is over the rows.
  bool get _inside => _over && _y >= 0 && _y < _view;

  void _aim() {
    final RecipePart? held = _held;
    if (held == null) return;
    final PartLanding? next = _inside ? widget.recipe.landing(_rows, held, (_y + _top) / _extent, load: _load) : null;
    if (next != _landing) setState(() => _landing = next);
  }

  /// How far the list goes in one step while the mouse is at its upper or lower edge.
  double get _pull {
    if (!_over) return 0;
    final double edge = math.min(_extent, _view / 4);
    final double past = _y < edge ? _y - edge : math.max(0.0, _y - _view + edge);
    return (past / 5).clamp(-10.0, 10.0);
  }

  void _scroll() {
    final double next = (_top + _pull).clamp(0.0, _limit);
    if (next == _top) return;
    setState(() => _top = next);
    _aim();
  }

  /// Shows the chosen part once it is another one. A row that is partly in sight moves as little as it can.
  void _reveal() {
    if (_held != null || widget.selected.key == _shown) return;
    _shown = widget.selected.key;
    final int row = _rows.indexOf(widget.selected);
    if (row < 0) return;
    final double start = row * _extent, end = start + _extent;
    _top = start < _top + _view && end > _top
        ? _top.clamp(math.min(start, math.max(0.0, end - _view)), start)
        : revealRows(_top, height: _view, extent: _extent, branch: row, from: row, to: row);
  }

  static double _indent(int depth) => 4 + math.min(96, depth * 14).toDouble();

  /// The row [at] with what a part dropped there would do: a line between two rows, or a frame around the one it goes on.
  Widget _framed(int at, int depth, Color color, Widget child) {
    final StudioColors paint = app.paint;
    final PartLanding? landing = _landing?.row == at ? _landing : null;
    final Widget row = Container(
      height: _extent,
      color: color,
      padding: EdgeInsets.only(left: _indent(depth), right: 3),
      child: child,
    );
    return Stack(children: <Widget>[
      row,
      if (landing != null)
        if (landing.side == PartSide.onto)
          Positioned.fill(child: Container(decoration: BoxDecoration(border: Border.all(color: paint.link, width: 2))))
        else
          Positioned(
            left: _indent(landing.place.parent == _rows[at].key ? depth + 1 : depth),
            right: 0,
            top: landing.side == PartSide.above ? 0 : null,
            bottom: landing.side == PartSide.below ? 0 : null,
            height: 2,
            child: Container(color: paint.link),
          ),
    ]);
  }

  Widget _row(int at, {required bool holds, required bool off}) {
    final _DesignerState ui = app.designer;
    final StudioColors paint = app.paint;
    final RecipePart part = _rows[at];
    final bool chosen = part == widget.selected, folded = ui.collapsed.contains(part.key), drags = _held != null;
    final PartLanding? onto = _landing?.row == at && _landing!.side == PartSide.onto ? _landing : null;
    final double tools = app.narrow ? 10 : 3;
    final List<ArcaneMenuItem> menu = app._partMenu(widget.recipe, part);
    return _HoverRow(key: ValueKey<String>(part.key), (bool hover) => _framed(
      at,
      part.depth,
      chosen
          ? paint.selected
          : hover && !drags
          ? paint.hover
          : paint.propertyBackground(part.depth, at.isOdd),
      Row(children: <Widget>[
        Expanded(
          child: ArcaneContextMenu(
            trigger: _Press(
              'Select ${part.key}',
              () => app.choosePart(part.key),
              flat: true,
              fill: true,
              height: _extent,
              padding: 3,
              // A tap opens a tooltip too, and on a phone that covers other rows.
              tip: app.narrow ? '' : '${part.title} · ${part.key}',
              child: Row(spacing: 5, children: <Widget>[
                partIcon(part.kind)(size: IconSize.xs),
                Expanded(child: label(part.title, size: 12, bold: chosen, muted: off || (_held?.contains(part) ?? false))),
              ]),
            ),
            items: menu,
          ),
        ),
        if (onto != null)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 5),
            child: label(onto.place.slot == PartSlot.option ? 'Option' : 'Child', size: 11, bold: true),
          )
        else if (!drags && (hover || chosen))
          _MenuTool('Part ${part.key}', ArcaneIcon.ellipsis, items: menu, tip: '', height: app.narrow ? _extent : 22, padding: tools),
        if (holds)
          tool(
            'Toggle ${part.key}',
            () => app.setState(() {
              if (!ui.collapsed.remove(part.key)) ui.collapsed.add(part.key);
            }),
            icon: folded ? ArcaneIcon.chevronRight : ArcaneIcon.chevronDown,
            tip: app.narrow ? '' : null,
            height: _extent,
            padding: tools,
          ),
      ]),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final List<RecipePart> parts = widget.recipe.nodes;
    final Set<String> holding = <String>{for (final RecipePart part in parts) ?part.parent?.key};
    final List<RecipePart> bypassed = parts.where(app._bypassed).toList();
    _rows = <RecipePart>[];
    RecipePart? folded;
    for (final RecipePart part in parts) {
      if (folded?.contains(part) ?? false) continue;
      folded = app.designer.collapsed.contains(part.key) ? part : null;
      _rows.add(part);
    }
    _reveal();
    _top = _top.clamp(0.0, _limit);
    return DragRows(
      ListView.builder(
        height: _view,
        itemExtent: _extent,
        itemCount: _count,
        scrollTop: _top,
        onScroll: (double top) {
          _top = top;
          _aim();
        },
        itemBuilder: (_, int at) => at == _rows.length
            ? _framed(at, 0, app.paint.editor, Container(
                height: _extent,
                padding: const EdgeInsets.symmetric(horizontal: 3),
                alignment: Alignment.centerLeft,
                child: label('Root', size: 12, muted: true),
              ))
            : _row(
                at,
                holds: holding.contains(_rows[at].key),
                off: bypassed.any((RecipePart part) => part.contains(_rows[at])),
              ),
      ),
      chosen: 'Select ${widget.selected.key}',
      take: _take,
      move: _move,
      release: _release,
    ).widget();
  }
}
