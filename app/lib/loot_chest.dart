part of 'studio.dart';

/// Builds a page around the chest of a loot table. Both are null until they are there.
typedef ChestPage = Widget Function(Widget? chest, LootShares? shares);

Widget drawChest(State<Studio> studio, Pack pack, String file, ChestPage page) => _LootChest(studio as _Studio, pack, file, page);

extension _LootLoading on _Studio {
  /// [page] with a chest that Iris fills from the loot table [file].
  Widget withChest(Pack pack, String file, ChestPage page) => loadPart(
    _LaterPart.chests,
    _LootChest.meanwhile,
    () => loot_desk.drawChest(this, pack, file, page),
    below: () => page(null, null),
    key: ValueKey<String>('chest/$file'),
  );
}

extension _LootRules on _Studio {
  /// The rows of [table] under a chest, each with how often its item is in one.
  Widget lootRules(Pack pack, String file, RuleTable table, double height, {required bool small}) => scroll(
    withChest(pack, file, (Widget? chest, LootShares? shares) => stack(<Widget>[
      if (chest != null) Padding(padding: const EdgeInsets.fromLTRB(8, 0, 8, 6), child: chest),
      // The table can be a moment older than the chests.
      for (final (int i, RuleRow row) in table.rows.indexed)
        _ruleRow(shares?.entries.length == table.rows.length
            ? (name: row.name, value: '${row.value}  ·  ${small ? shares!.percent(i) : shares!.text(i)}', share: shares.of(i))
            : row),
    ], gap: 0)),
    height,
    padding: 8,
  );
}

class _LootChest extends StatefulWidget {
  static const double meanwhile = 208, _gap = 2, _most = 56;
  final _Studio app;
  final Pack pack;
  final String file;
  final ChestPage page;
  const _LootChest(this.app, this.pack, this.file, this.page);
  @override
  State<_LootChest> createState() => _LootChestState();
}

class _LootChestState extends State<_LootChest> {
  final LatestSketch<Int32List> _filling = LatestSketch<Int32List>(), _counting = LatestSketch<Int32List>();

  /// The chests stand in a row. Iris gives each place its own content.
  int number = 0;
  ChestFilling? chest;
  LootShares? shares;
  Object? problem;
  Schemas? _schemas;

  @override
  void initState() {
    super.initState();
    _fill();
    _count();
  }

  @override
  void didUpdateWidget(_LootChest old) {
    super.didUpdateWidget(old);
    if (identical(old.pack, widget.pack) && identical(_schemas, widget.app.widget.schemas)) return;
    _fill();
    _count();
  }

  @override
  void dispose() {
    _filling.close();
    _counting.close();
    super.dispose();
  }

  void _fill() => _ask(_filling, number, number + 1, (LootEntries entries, Int32List numbers) => chest = ChestFilling(entries, numbers));
  void _count() => _ask(_counting, 0, LootShares.chests, (LootEntries entries, Int32List numbers) => shares = LootShares(entries, numbers));

  void _ask(LatestSketch<Int32List> sketch, int from, int to, void Function(LootEntries entries, Int32List numbers) take) {
    final Pack pack = widget.pack;
    final LootEntries entries = LootEntries.of(pack, widget.file);
    final List<int> sizes = entries.sizes((_schemas = widget.app.widget.schemas).stacks);
    sketch.ask(() => widget.app.sketches.chests(pack, widget.file, from, to, sizes), (Int32List numbers) => setState(() {
      problem = null;
      take(entries, numbers);
    }), (Object error) => setState(() {
      problem = error;
      chest = null;
      shares = null;
    }));
  }

  @override
  Widget build(BuildContext context) => widget.page(_view(), shares);

  Widget _view() {
    final _Studio app = widget.app;
    if (problem case final NoiseProblem problem?) {
      final String place = problem.trail.map((Object step) => step is int ? step + 1 : step).join(' ');
      return app.problemLine(<String>[if (place.isNotEmpty) place, problem.message].join('  ·  '), problem);
    }
    if (problem case final Object error?) return app.problemLine(problemText(error), null);
    final ChestFilling? filled = chest;
    if (filled == null) return const _RegionLoader('Filling chest…', _LootChest.meanwhile);
    return stack(<Widget>[
      bar(<Widget>[
        heading('Chest ${number + 1}'),
        action('Roll', () {
          setState(() => number++);
          _fill();
        }),
        if (filled.empty) label('Empty', muted: true),
      ]),
      LayoutBuilder(builder: (BuildContext _, BoxConstraints bounds) {
        const int columns = 9;
        final double side = math.min(_LootChest._most, ((bounds.maxWidth - _LootChest._gap * (columns - 1)) / columns).floorToDouble());
        return stack(<Widget>[
          for (int row = 0; row < ChestFilling.slots; row += columns)
            Row(spacing: _LootChest._gap, children: <Widget>[
              for (int slot = row; slot < row + columns; slot++) _slot(filled.itemIn(slot), filled.amountIn(slot), side),
            ]),
        ], gap: _LootChest._gap);
      }),
    ], gap: 8);
  }

  Widget _slot(String? item, int amount, double side) {
    final StudioColors paint = widget.app.paint;
    return Container(
      width: side,
      height: side,
      decoration: BoxDecoration(color: paint.panel, border: Border.all(color: paint.border), borderRadius: Radius.xs),
      child: item == null ? null : Tooltip(message: '${_name(item)}  ·  $amount', child: _held(item, amount, side - 2)),
    );
  }

  static String _name(String item) => words(item.split(':').last);

  /// [name] as large as its longest word allows, above the amount.
  Widget _written(String name, double side, double below) {
    final bool long = name.split(' ').any((String word) => word.length > 8);
    final double size = side < 44 || long ? 9 : 11;
    return Padding(
      padding: EdgeInsets.only(bottom: below),
      child: Text(
        name,
        style: TextStyle(fontSize: size, height: 1.1),
        textAlign: TextAlign.center,
        maxLines: math.min(3, (side - below) ~/ (size * 1.1)),
        overflow: TextOverflow.ellipsis,
      ),
    );
  }

  Widget _held(String item, int amount, double side) {
    final _Studio app = widget.app;
    return Stack(children: <Widget>[
      SizedBox(
        width: side,
        height: side,
        child: Center(
          child: app.widget.atlas.knows(app.normalizeBlock(item))
              ? app.blockIcon(item, side * .8)
              : _written(_name(item), side, amount > 1 ? 11 : 0),
        ),
      ),
      if (amount > 1)
        Positioned(
          right: 0,
          bottom: 0,
          child: Container(
            color: app.paint.panel,
            padding: const EdgeInsets.symmetric(horizontal: 2),
            child: label('$amount', size: 11, bold: true),
          ),
        ),
    ]);
  }
}
