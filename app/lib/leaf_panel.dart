part of 'studio.dart';

Widget drawLeaves(State<Studio> studio, List<String> files, double w, double h) => _LeafPanel(studio as _Studio, files, w, h);

/// What fixing the leaves of some objects would do. Nothing is saved before Apply.
class _LeafPanel extends StatefulWidget {
  final _Studio app;
  final List<String> files;
  final double width, height;
  const _LeafPanel(this.app, this.files, this.width, this.height);
  @override
  State<_LeafPanel> createState() => _LeafPanelState();
}

class _LeafPanelState extends State<_LeafPanel> {
  static const double _row = 44, _fact = 22, _side = 340, _foot = 45;

  _Studio get app => widget.app;
  late final LeafFixes fixes = LeafFixes(app.pack, widget.files, app.sketches, _refresh);
  bool get single => widget.files.length == 1;

  /// The object on screen. The first one that changes, unless somebody chose another.
  String shown = '';
  bool chosen = false, original = false, leaves = true;
  (Uint8List, Model)? _bare;

  @override
  void initState() {
    super.initState();
    unawaited(fixes.start());
  }

  @override
  void didUpdateWidget(_LeafPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    unawaited(fixes.follow(app.pack));
  }

  @override
  void dispose() {
    fixes.stop();
    super.dispose();
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  LeafObject? _open(List<LeafObject> listed) {
    final LeafObject? now = fixes[shown];
    if (now != null && (chosen || now.needed)) return now;
    final LeafObject? next = listed.firstOrNull ?? fixes[widget.files.first];
    shown = next?.path ?? '';
    return next;
  }

  void _apply() {
    final Map<String, Uint8List?> edit = fixes.edit;
    app.closePanel();
    app.change(() {
      app.history!.edit(app.pack.edit(edit));
      if (app.wallShown) app.wallUI.stopSelecting();
    });
  }

  /// The blocks of [file], without the leaves if those are hidden.
  Model _model(Uint8List file) {
    final Model all = app.objectUI.fixed(file).model;
    if (leaves) return all;
    if (_bare case (final Uint8List known, final Model model) when identical(known, file)) return model;
    final Set<String> hidden = all.materials.keys.where(isLeaf).toSet();
    final Model model = Model()..voxels.addAll(all.voxels.where((Voxel each) => !hidden.contains(each.block)));
    _bare = (file, model);
    return model;
  }

  Widget _scene(LeafObject? object, double height) {
    final bool both = object?.needed ?? false;
    final double body = math.max(1, height - 35);
    return stack(<Widget>[
      Row(spacing: 2, children: <Widget>[
        Expanded(child: inset(label(object == null ? '' : loadKey(object.path), size: 12, mono: true), x: 8, y: 0)),
        if (both)
          for (final bool old in const <bool>[false, true])
            tool(old ? 'Original' : 'Fixed', () => setState(() => original = old), tab: true, active: original == old, padding: 6),
        tool('Leaves', () => setState(() => leaves = !leaves), active: leaves, padding: 6),
      ]),
      app.rule(),
      Container(color: app.paint.editor, child: _blocks(object, both && !original ? object!.fix!.object : object?.before, body)),
    ], gap: 3);
  }

  Widget _blocks(LeafObject? object, Uint8List? file, double height) {
    Widget note(String text) => SizedBox(height: height, child: Center(child: hint(text)));
    if (object == null || file == null) return note('This object is no longer in the pack.');
    if (object.problem.isNotEmpty) return note(object.problem);
    final Model model;
    try {
      model = _model(file);
    } on FormatException catch (error) {
      return note(error.message);
    }
    if (model.voxels.isEmpty) return note('No visible blocks in this model.');
    return _TerrainView(
      key: ValueKey<String>(object.path),
      model: model,
      atlas: app.widget.atlas,
      height: height,
      caption: 'Leaves preview',
      example: false,
      minimal: true,
      save: app.saveAs(loadKey(object.path).split('/').last),
    );
  }

  Widget _number(String name, String value) => SizedBox(
    height: _fact,
    child: Row(spacing: 8, children: <Widget>[Expanded(child: label(name, size: 12)), label(value, size: 12, bold: true)]),
  );

  List<Widget> _numbers(LeafFix fix) => <Widget>[
    _number('Leaves', '${fix.leaves}'),
    _number('Leaves without a log', '${fix.unreached} → ${fix.left}'),
    if (fix.falling > 0) _number('Leaves that fall off', '${fix.falling} → 0'),
    _number('Branches', '${fix.branches}'),
    _number('Wood added', '${fix.added}'),
    _number('Leaves turned into wood', '${fix.turned}'),
    _number('Leaves with a new state', '${fix.marked}'),
  ];

  /// Why nothing happens to an object.
  String _reason(LeafObject object) => switch (object.fix) {
    null => object.problem,
    LeafFix(leaves: 0) => 'No leaves',
    LeafFix(unreached: 0) => 'All leaves near a log',
    LeafFix(:final int unreached) => '$unreached without a log in reach',
  };

  String _change(LeafFix fix) => <String>[
    if (fix.unreached > 0) '${fix.unreached} → ${fix.left} without a log' else '${fix.falling} → 0 that fall off',
    if (fix.wood > 0) ...<String>[counted(fix.branches, 'branch', 'branches'), '${fix.wood} wood'],
  ].join('  ·  ');

  Widget _line(LeafObject object) {
    final String name = loadKey(object.path);
    final bool problem = object.problem.isNotEmpty;
    return Row(children: <Widget>[
      if (object.needed)
        tool(
          '${object.out ? 'Include' : 'Leave out'} $name',
          () => setState(() => object.out = !object.out),
          icon: object.out ? ArcaneIcon.square : ArcaneIcon.squareCheck,
        )
      else
        const SizedBox(width: 28),
      Expanded(child: _Press(
        name,
        () => setState(() {
          shown = object.path;
          chosen = true;
        }),
        fill: true,
        active: shown == object.path,
        height: _row - 2,
        padding: 6,
        child: stack(<Widget>[
          label(name, size: 12, muted: !object.needed || object.out),
          label(
            object.needed ? _change(object.fix!) : _reason(object),
            size: 11,
            muted: !problem,
            color: problem ? app.paint.problem : null,
          ),
        ], gap: 1),
      )),
    ]);
  }

  Widget _reach() => app.inspectorField(
    'Reach',
    fixes.reach,
    (dynamic reach) => setState(() => unawaited(fixes.start(reach: reach as int))),
    min: 0,
  );

  List<Widget> _controls(List<LeafObject> listed, double height) {
    if (single) {
      final LeafObject? only = listed.firstOrNull;
      return <Widget>[
        _reach(),
        if (only != null && only.needed) stack(_numbers(only.fix!), gap: 0) else if (only != null) hint(_reason(only)),
      ];
    }
    final LeafFix sum = fixes.sum;
    final List<Widget> numbers = fixes.done && sum.leaves > 0 ? _numbers(sum) : const <Widget>[];
    return <Widget>[
      _reach(),
      if (!fixes.done)
        Row(spacing: 8, children: <Widget>[
          Expanded(child: ProgressBar(value: fixes.read / math.max(1, fixes.length))),
          label('${fixes.read} of ${fixes.length}', size: 11, muted: true),
        ])
      else if (numbers.isNotEmpty)
        stack(numbers, gap: 0),
      app.rule(),
      ListView.builder(
        height: math.max(_row * 4, height - 53 - math.max(1, numbers.length) * _fact),
        itemCount: listed.length,
        itemExtent: _row,
        itemBuilder: (_, int i) => _line(listed[i]),
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final List<LeafObject> listed = fixes.listed;
    final LeafObject? object = _open(listed);
    final int changes = fixes.edit.length;
    final double w = widget.width, body = widget.height - _foot;
    final Widget actions = Row(mainAxisAlignment: MainAxisAlignment.end, spacing: 6, children: <Widget>[
      action('Cancel', app.closePanel, quiet: true),
      action(
        single || changes == 0 ? 'Apply' : 'Apply to ${counted(changes, 'object')}',
        fixes.done && changes > 0 ? _apply : null,
        primary: true,
      ),
    ]);
    final bool wide = w >= 760 && widget.height >= 420;
    final Widget controls = inset(stack(_controls(listed, wide ? body - 12 : 0), gap: 8), x: 10, y: 6);
    return stack(<Widget>[
      if (wide)
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: <Widget>[
          Expanded(child: _scene(object, body)),
          Container(width: 1, height: body, color: app.paint.divider),
          SizedBox(width: _side, child: scroll(controls, body, id: 'leaves')),
        ])
      else
        scroll(stack(<Widget>[_scene(object, math.min(300, body * .5)), controls], gap: 4), body, id: 'leaves'),
      app.rule(),
      actions,
    ], gap: 8);
  }
}
