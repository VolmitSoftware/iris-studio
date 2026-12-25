part of 'studio.dart';

Widget drawSpeed(State<Studio> studio, double w, double h) => _SpeedPanel(studio as _Studio, w, h);

/// The speed test of the open project. It goes on while its panel is closed.
class _SpeedState {
  final _Studio app;
  final String project;
  late final SpeedWorker worker = app.host.createSpeedWorker()!;
  _SpeedState(this.app) : project = app.draftId;

  /// Null until the file is read.
  SpeedLog? log;
  bool running = false, stopped = false;
  double done = 0;
  String step = '', problem = '';

  String? _dimension;
  SpeedKind kind = SpeedKind.stages;
  double top = 0;

  /// The result on screen, and the one beside it. Null for the newest and for the one before.
  SpeedRun? _shown, _other;
  bool alone = false;

  /// Draws the open panel again.
  void Function()? changed;

  String get _file => 'speed-$project';
  SpeedRun? get shown => _shown ?? log?.runs.firstOrNull;
  SpeedRun? get other => alone || shown == null ? null : _other ?? log!.before(shown!);

  List<String> get dimensions => <String>[
    for (final String path in app.pack.files.keys)
      if (path.startsWith('dimensions/') && path.endsWith('.json')) path.substring(11, path.length - 5),
  ]..sort();

  String get dimension => switch (_dimension) {
    final String chosen? when app.pack.files.containsKey('dimensions/$chosen.json') => chosen,
    _ => app.pack.key,
  };

  void choose(String next) {
    _dimension = next;
    changed?.call();
  }

  void show(SpeedRun next) {
    _shown = next;
    _other = null;
    changed?.call();
  }

  void compare(SpeedRun? next) {
    _other = next;
    alone = next == null;
    changed?.call();
  }

  void open(SpeedKind next) {
    kind = next;
    top = 0;
    changed?.call();
  }

  Future<void> read() async {
    if (log != null) return;
    String? text;
    try {
      text = await app.host.read(_file);
    } on Exception catch (error) {
      problem = problemText(error);
    }
    log ??= SpeedLog.read(text);
    changed?.call();
  }

  Future<void> start() async {
    running = true;
    stopped = false;
    done = 0;
    step = problem = '';
    _announce();
    try {
      final Json answer = await worker.speed(app.pack, dimension, (String next, [double? fraction]) {
        step = next;
        done = fraction ?? done;
        changed?.call();
      });
      log = log!.add(SpeedRun.measured(answer, at: DateTime.now(), iris: irisCommit));
      _shown = _other = null;
      await app.host.write(_file, log!.write());
    } on PreviewCancelled {
      stopped = true;
    } catch (error) {
      problem = problemText(error);
    }
    running = false;
    _announce();
  }

  void _announce() {
    changed?.call();
    if (app.mounted && identical(app.speedUI, this)) app.refresh();
  }

  void stop() {
    if (running) worker.cancel();
  }
}

class _SpeedPanel extends StatefulWidget {
  final _Studio app;
  final double width, height;
  const _SpeedPanel(this.app, this.width, this.height);
  @override
  State<_SpeedPanel> createState() => _SpeedPanelState();
}

class _SpeedPanelState extends State<_SpeedPanel> {
  static const double _fact = 24, _row = 28, _bar = 32, _number = 74, _scrollbar = 12;

  _Studio get app => widget.app;
  late _SpeedState _speed;
  _SpeedState get speed => app.speedUI ??= _SpeedState(app);
  bool get narrow => widget.width < 460;

  @override
  void initState() {
    super.initState();
    _follow();
  }

  @override
  void didUpdateWidget(_SpeedPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    _follow();
  }

  void _follow() {
    _speed = speed..changed = _refresh;
    unawaited(_speed.read());
  }

  @override
  void dispose() {
    // The next panel can be there already.
    if (_speed.changed == _refresh) _speed.changed = null;
    super.dispose();
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  String _time(SpeedRun run) => run.at.toString().substring(0, 16);
  String _dimension(String key) => app.nameOf('dimensions/$key.json').full;

  void _pick(String title, SpeedRun? now, List<SpeedRun> runs, void Function(SpeedRun?) take, {bool none = false}) {
    final _Studio app = this.app;
    final Map<String, SpeedRun> all = <String, SpeedRun>{for (final SpeedRun run in runs) '${run.at.millisecondsSinceEpoch}': run};
    app.pickChoice(
      title,
      now == null ? '' : '${now.at.millisecondsSinceEpoch}',
      Choices.of(<Choice>[
        if (none) const Choice('', '', null, 'None'),
        for (final MapEntry<String, SpeedRun>(:String key, value: SpeedRun run) in all.entries)
          Choice(key, '${_dimension(run.dimension)}  ·  ${millisText(run.cost)}', null, _time(run)),
      ]),
      (String key) {
        take(all[key]);
        app.showSpeed();
      },
    );
  }

  Widget _controls() {
    final _Studio app = this.app;
    final _SpeedState speed = this.speed;
    final List<String> dimensions = speed.dimensions;
    return SizedBox(
      height: _bar,
      child: Row(spacing: 8, children: <Widget>[
        if (speed.running)
          action('Stop', speed.stop)
        else
          action('Start', speed.log == null ? null : () => unawaited(speed.start()), primary: true),
        if (speed.running) ...<Widget>[
          Expanded(child: ProgressBar(value: speed.done.clamp(0, 1), label: 'Speed test')),
          label(speed.step, size: 12, muted: true),
        ] else ...<Widget>[
          Expanded(child: label(speed.stopped ? 'Stopped' : '', size: 12, muted: true)),
          if (dimensions.length > 1)
            _picker('Choose dimension', _dimension(speed.dimension), () => app.pickChoice(
              'Dimension',
              speed.dimension,
              Choices.of(<Choice>[for (final String key in dimensions) Choice(key, '', 'dimensions/$key.json', _dimension(key))]),
              (String key) {
                speed.choose(key);
                app.showSpeed();
              },
            )),
        ],
      ]),
    );
  }

  Widget _picker(String name, String value, void Function()? open) => _Press(
    name,
    open,
    outlined: true,
    child: Row(mainAxisSize: MainAxisSize.min, spacing: 6, children: <Widget>[
      Container(constraints: BoxConstraints(maxWidth: narrow ? 108 : 200), child: label(value, size: 12)),
      ArcaneIcon.chevronDown(size: IconSize.xs),
    ]),
  );

  Widget _cell(String text, double width, {bool muted = false, bool bold = false, Color? color}) => SizedBox(
    width: width,
    child: Align(alignment: Alignment.centerRight, child: label(text, size: 12, muted: muted, bold: bold, color: color)),
  );

  double get _wide => narrow ? 88 : 128;

  List<Widget> _cells(String? before, String? after, SpeedChange? change, {bool bold = false}) => <Widget>[
    if (speed.other != null && !narrow) _cell(before ?? '', _number, muted: true),
    _cell(after ?? '', _number, bold: bold),
    if (speed.other != null)
      if (change == null)
        SizedBox(width: _wide)
      else if (change.isNone)
        _cell('No difference', _wide, muted: true)
      else
        _cell(
          <String>[
            if (!narrow) _signed(change.difference, '${speedNumber(change.difference.abs())} ms'),
            change.percent >= 900 ? '${(change.after / change.before).round()}×' : _signed(change.difference, '${change.percent.abs().round()}%'),
          ].join('   '),
          _wide,
          bold: true,
          color: change.difference > 0 ? app.paint.problem : null,
        ),
  ];

  static String _signed(double value, String size) => '${value < 0 ? '−' : '+'}$size';

  Widget _factLine(String name, String Function(SpeedRun run) value, {SpeedChange? change, bool bold = false}) => SizedBox(
    height: _fact,
    child: Row(spacing: 8, children: <Widget>[
      Expanded(child: label(name, bold: bold)),
      ..._cells(speed.other == null ? null : value(speed.other!), value(speed.shown!), change, bold: bold),
    ]),
  );

  Widget _heads(SpeedRun run) {
    final SpeedRun? other = speed.other;
    final List<SpeedRun> like = speed.log!.like(run);
    return Row(spacing: 8, children: <Widget>[
      _picker('Choose result', _time(run), () => _pick('Result', run, speed.log!.runs, (SpeedRun? next) => speed.show(next!))),
      if (like.isNotEmpty) ...<Widget>[
        label(narrow ? 'and' : 'compared with', size: 12, muted: true),
        _picker('Compare with', other == null ? 'None' : _time(other), () => _pick('Compare with', other, like, speed.compare, none: true)),
      ],
    ]);
  }

  Widget _facts(SpeedRun run) => stack(<Widget>[
    _factLine(
      'CPU time per chunk',
      (SpeedRun run) => millisText(run.cost),
      change: speed.other == null ? null : run.since(speed.other!),
      bold: true,
    ),
    _factLine('Chunks/s per core', (SpeedRun run) => run.cost == 0 ? '' : (1000 / run.cost).toStringAsFixed(1)),
    _factLine('Varies between rounds', (SpeedRun run) => '± ${millisText(run.spread)}'),
    _factLine('Chunks measured', (SpeedRun run) => '${run.chunks}'),
  ], gap: 0);

  String _detail(SpeedKind kind, SpeedLine line, SpeedRun run) => switch (kind) {
    SpeedKind.stages => run.cost == 0 ? '' : _share(line.cost / run.cost),
    SpeedKind.biomes || SpeedKind.regions => '${_share(line.count / run.chunks)} of the area',
    SpeedKind.objects || SpeedKind.structures => '${line.count.round()} placed  ·  ${millisText(line.each)} each',
  };

  static String _share(double share) => '${(share * 100).toStringAsFixed(share < .0995 ? 1 : 0)}%';

  Widget _line(SpeedKind kind, SpeedRow row, SpeedRun run) {
    final _Studio app = this.app;
    final String? file = row.file;
    final String name = file == null ? row.name : app.nameOf(file).full;
    final String detail = row.after == null ? 'Not in this result' : _detail(kind, row.after!, run);
    final Widget numbers = Row(mainAxisSize: MainAxisSize.min, spacing: 8, children: _cells(
      row.before == null ? null : millisText(row.before!.cost),
      row.after == null ? null : millisText(row.after!.cost),
      row.change,
    ));
    if (file == null) {
      return SizedBox(
        height: _row,
        child: inset(Row(spacing: 8, children: <Widget>[
          label(name),
          Expanded(child: label(detail, size: 11, muted: true)),
          numbers,
        ]), x: 8, y: 0),
      );
    }
    return _Press(
      name,
      app.pack.files.containsKey(file)
          ? () {
              app.closePanel();
              app.openResource(file);
            }
          : null,
      fill: true,
      height: _thingRow,
      padding: 8,
      child: Row(spacing: 8, children: <Widget>[
        if (!narrow) app.filePicture(file, _thingPicture),
        Expanded(child: stack(<Widget>[label(name), label(detail, size: 11, muted: true)], gap: 1)),
        numbers,
      ]),
    );
  }

  Widget _tabs() => tabLine(<Widget>[
    for (final SpeedKind kind in SpeedKind.values)
      tool(kind.title, () => speed.open(kind), active: speed.kind == kind, tab: true, height: _bar, padding: narrow ? 6 : 9),
  ]);

  Widget _columns({required bool scrolls}) => Container(
    height: _fact,
    padding: EdgeInsets.only(left: 8, right: scrolls ? 8 + _scrollbar : 8),
    child: Row(spacing: 8, children: <Widget>[
      const Spacer(),
      if (speed.other != null && !narrow) _cell('Before', _number, muted: true),
      _cell(speed.other == null ? 'Per chunk' : 'After', _number, muted: true),
      if (speed.other != null) _cell('Difference', _wide, muted: true),
    ]),
  );

  List<Widget> _list(SpeedRun run, double room) {
    final SpeedKind kind = speed.kind;
    final List<SpeedRow> rows = run.rows(kind, speed.other);
    if (rows.isEmpty) return <Widget>[inset(hint('None in this result.'))];
    final double extent = kind == SpeedKind.stages ? _row : _thingRow, height = math.max(_thingRow * 3, room);
    return <Widget>[
      _columns(scrolls: rows.length * extent > height),
      ListView.builder(
        key: ValueKey<Object>((kind, run.at, speed.other?.at)),
        height: height,
        itemCount: rows.length,
        itemExtent: extent,
        scrollTop: speed.top,
        onScroll: (double top) => speed.top = top,
        itemBuilder: (_, int i) => _line(kind, rows[i], run),
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final SpeedRun? run = speed.shown;
    final bool failed = speed.problem.isNotEmpty;
    final double above = _bar + 1 + _bar + 4 * _fact + _bar + 1 + _fact + 8 * 5;
    return inset(stack(<Widget>[
      _controls(),
      if (failed) app.problemLine(speed.problem, null, room: widget.height * .4, failed: 'Speed test failed'),
      app.rule(),
      if (run == null) ...<Widget>[
        if (speed.log != null && !speed.running && !failed) hint('No results yet.'),
      ] else ...<Widget>[
        _heads(run),
        inset(_facts(run), y: 0, x: 8),
        stack(<Widget>[_tabs(), app.rule(), ..._list(run, widget.height - above - (failed ? widget.height * .4 : 0))], gap: 0),
      ],
    ], gap: 8), x: 2, y: 2);
  }
}
