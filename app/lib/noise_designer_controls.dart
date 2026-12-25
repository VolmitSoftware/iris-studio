part of 'studio.dart';

extension _NoiseDesignControls on _Studio {
  // How nodes are named and shown

  /// The name of a noise, or the operation with a number from the second one on.
  String _nodeTitle(int id) {
    if (id == Design.output) return 'Result';
    final Design design = designUI.design;
    final DesignNode node = design[id];
    if (node.name.isNotEmpty) return node.name;
    final int before = design.nodes.values.where((DesignNode other) => other.kind == node.kind && other.id < id).length;
    return before == 0 ? node.kind.title : '${node.kind.title} ${before + 1}';
  }

  /// What a node without ports stands for.
  List<String> _sourceText(DesignNode node) => switch (node.kind) {
    Sources.noise => <String>[
      noiseName(node.style),
      if (node.style case {'zoom': final num zoom}) 'Zoom ${_short(zoom.toDouble())}',
      if (node.style case {'octaves': final int octaves} when octaves > 1) '$octaves octaves',
    ],
    Sources.number => <String>[_short(node.number)],
    Sources.engine => <String>['${node.data['engineValue']}'],
    Sources.stream => <String>['${node.data['engineStreamValue']}'],
    _ => <String>[node.kind.title],
  };

  Widget _nodePicture(int id, double size) {
    final _DesignState ui = designUI;
    if (id == Design.output) {
      return switch (ui.design.result) {
        Wire(:final int from) => _nodePicture(from, size),
        Level() => SizedBox(width: size, height: size),
      };
    }
    return _NodeWatch(ui, id, ui.shown.palette, (NodeField? field) => switch (field) {
      NodeField(:final NoiseGrid grid?) => picture(ui.image(grid), alt: '', live: true, width: size, height: size),
      NodeField(:final String problem) => Container(
        width: size,
        height: size,
        color: paint.inset,
        alignment: Alignment.center,
        child: size < 50 ? null : label(problem, size: 11, muted: true, wrap: true),
      ),
      null => SizedBox(width: size, height: size),
    });
  }

  Widget _nodeRow(String verb, int id, void Function() open, {bool active = false}) {
    final DesignNode node = designUI.design[id];
    final String title = _nodeTitle(id);
    final String detail = node.name.isEmpty
        ? <String>[
            for (final (int i, Feed feed) in node.feeds.indexed)
              '${node.kind.ports[i].label} ${feed is Wire ? _nodeTitle(feed.from) : _short((feed as Level).value)}',
          ].join(' · ')
        : _sourceText(node).join(' · ');
    return part((designUI, verb, id, title, detail, active, designUI.shown.palette), () => _Press(
      '$verb $title',
      open,
      fill: true,
      height: 46,
      padding: 4,
      active: active,
      child: Row(spacing: 8, children: <Widget>[
        _nodePicture(id, 38),
        Expanded(
          child: stack(<Widget>[
            label(title, size: 12),
            if (detail.isNotEmpty) label(detail, size: 11, muted: true),
          ], gap: 2),
        ),
      ]),
    ));
  }

  void _solo(int id) {
    final _DesignState ui = designUI..solo = designUI.solo == id ? null : id;
    ui.refresh();
  }

  // The settings beside the canvas

  Widget _designControls(double w) {
    final _DesignState ui = designUI;
    final int? id = ui.selected;
    return id == null || id == Design.output ? _resultControls(w) : _nodeControls(id, w);
  }

  Widget _resultControls(double w) {
    final _DesignState ui = designUI;
    final _NoiseState shown = ui.shown;
    final List<Link> users = index.usedBy[path] ?? const <Link>[];
    Widget number(String name, num value, void Function(num) write, {num? min, num? max, bool decimal = false}) => inspectorField(
      name,
      value,
      (dynamic next) => ui.view?.setState(() => write(next as num)),
      min: min,
      max: max,
      decimal: decimal,
      live: true,
    );
    return stack(<Widget>[
      if (ui.design.nodes.isNotEmpty) ...<Widget>[
        heading('Result'),
        _portRow(Design.output, 0, w),
        rule(),
      ],
      stack(<Widget>[
        label('Formula', size: 12, muted: true),
        _FormulaField(ui, key: ValueKey<String>('$path/formula')),
      ], gap: 3),
      if (ui.design.nodes.isNotEmpty) ...<Widget>[
        rule(),
        heading('Preview'),
        number('Seed', shown.seed, (num next) => shown.seed = next.toInt()),
        number('Span', shown.span, (num next) => shown.span = next.toDouble(), min: 4, max: 65536, decimal: true),
        number('Center X', shown.x, (num next) => shown.x = next.toInt(), min: -30000000, max: 30000000),
        number('Center Z', shown.z, (num next) => shown.z = next.toInt(), min: -30000000, max: 30000000),
        if (shown.relief)
          number('3D height', shown.elevation, (num next) => shown.elevation = next.toDouble(), min: .01, max: 1.08, decimal: true),
      ],
      if (users.isNotEmpty) ...<Widget>[
        rule(),
        heading('Used by ${users.length}'),
        for (final Link link in users.take(12)) linkRow(link),
      ],
    ], gap: 6);
  }

  Widget _nodeControls(int id, double w) {
    final _DesignState ui = designUI;
    final DesignNode node = ui.design[id];
    final List<int> users = <int>{for (final (int user, _) in ui.design.usesOf(id)) user}.toList();
    final String title = _nodeTitle(id);
    return stack(<Widget>[
      part((ui, id, title, ui.shown.palette), () => Row(spacing: 8, children: <Widget>[
        _nodePicture(id, 60),
        Expanded(
          child: stack(<Widget>[
            heading(title),
            _NodeWatch(ui, id, ui.shown.palette, (NodeField? field) => hint(switch (field) {
              NodeField(:final NoiseGrid grid?) => '${_short(grid.min)} to ${_short(grid.max)}',
              NodeField(:final String problem) => problem,
              null => '',
            })),
          ], gap: 4),
        ),
      ])),
      part((ui, id, ui.solo == id), () => bar(<Widget>[
        tool('Solo', () => _solo(id), active: ui.solo == id),
        tool('Duplicate', () => _duplicate(id)),
        tool('Delete', () => _delete(id)),
      ], gap: 2)),
      rule(),
      if (node.name.isNotEmpty) ..._sourceControls(node) else ...<Widget>[
        if (node.kind.ports.isNotEmpty)
          choiceButton('operation', node.kind.title, () => _turn(id), title: 'Operation'),
        for (int port = 0; port < node.feeds.length; port++) _portRow(id, port, w),
      ],
      if (users.isNotEmpty) ...<Widget>[
        rule(),
        heading('Goes to'),
        for (final int user in users)
          if (user == Design.output)
            rowItem('Edit the result', () => ui.select(Design.output), text: 'Result')
          else
            _nodeRow('Edit', user, () => ui.select(user)),
      ],
    ], gap: 7);
  }

  Widget _portRow(int id, int port, double w) {
    final _DesignState ui = designUI;
    final Design design = ui.design;
    final Port kind = design.portOf(id, port);
    final Feed feed = design.feedsOf(id)[port];
    final String name = kind.label;
    final bool marked = ui.selected == id && ui.port == port;
    if (feed is Level && kind is! PatternPort && id != Design.output) {
      return _slideRow(
        name,
        feed.value,
        kind.low,
        kind.high,
        (num value) => ui.stage(ui.design.set(id, port, Level(value.toDouble()))),
        whole: kind.whole,
        tools: <Widget>[tool('Connect $name', () => _feedPort(id, port), icon: ArcaneIcon.link, padding: 4)],
      );
    }
    return stack(<Widget>[
      Row(spacing: 2, children: <Widget>[
        Expanded(child: label(name, size: 12, muted: !marked, color: marked ? paint.link : null)),
        tool('Connect $name', () => _feedPort(id, port), icon: ArcaneIcon.link, padding: 4),
        if (feed is Wire) ...<Widget>[
          tool('Insert before $name', () => _insert(id, port), icon: ArcaneIcon.plus, padding: 4),
          tool('Disconnect $name', () => ui.apply(design.disconnect(id, port)), icon: ArcaneIcon.x, padding: 4),
        ],
      ]),
      if (feed is Wire)
        _nodeRow('Edit', feed.from, () => ui.select(feed.from), active: marked)
      else
        action('Connect a noise', () => _feedPort(id, port)),
    ], gap: 2);
  }

  /// A slider for the usual values and a field for all of them.
  Widget _slideRow(
    String name,
    num value,
    num low,
    num high,
    void Function(num value) write, {
    bool whole = false,
    num? min,
    num? max,
    List<Widget> tools = const <Widget>[],
  }) {
    final int digits = whole ? 0 : math.max(0, 2 - (math.log((high - low).abs()) / math.ln10).floor());
    return part((designUI, designUI.selected, name, value, low, high, min, max), () => Row(spacing: 6, children: <Widget>[
      SizedBox(width: 68, child: label(name, size: 12, muted: true)),
      Expanded(
        child: Slider(
          label: name,
          min: low.toDouble(),
          max: high.toDouble(),
          value: value.clamp(low, high).toDouble(),
          onChanged: (double next) => write(double.parse(next.toStringAsFixed(digits))),
        ),
      ),
      SizedBox(
        width: 66,
        child: _Scalar(
          key: ValueKey<String>('$path/${designUI.selected}/$name'),
          name: name,
          value: value,
          schema: <String, dynamic>{'type': whole ? 'integer' : 'number', 'minimum': ?min, 'maximum': ?max},
          write: (dynamic next) => write(next as num),
        ),
      ),
      ...tools,
    ]));
  }

  List<Widget> _sourceControls(DesignNode node) {
    final _DesignState ui = designUI;
    final int id = node.id;
    void edit(void Function(Json data) write) => ui.apply(ui.design.edit(id, write));
    Widget engine(String key, String title, List<String> values) =>
        enumRow(key, '${node.data[key]}', values, (String value) => edit((Json data) => data[key] = value), title: title);
    return <Widget>[
      if (node.entry case final String snippet) ...<Widget>[
        rowItem('Open shared setting', () => openResource('$snippet.json'), text: sharedName(snippet)),
        action('Use own settings', () => edit((Json data) {})),
      ] else ...<Widget>[
        inspectorField('Name', node.name, (dynamic name) => _rename(id, '$name')),
        ...switch (node.kind) {
          Sources.number => <Widget>[
            _slideRow('Value', node.number, math.min(0, node.number), math.max(1, node.number), (num value) {
              ui.stage(ui.design.edit(id, (Json data) => data['staticValue'] = plain(value.toDouble())));
            }),
          ],
          Sources.engine => <Widget>[engine('engineValue', 'Value', IrisEnums.IrisEngineValueType)],
          Sources.stream => <Widget>[engine('engineStreamValue', 'Stream', IrisEnums.IrisEngineStreamType)],
          _ => _styleControls(node),
        },
      ],
    ];
  }

  static const Map<String, String> _styleLabels = <String, String>{'cellularFrequency': 'Cells', 'cellularZoom': 'Cell zoom'};

  /// The seed has its own row. The multiplier only counts in a warp, and the
  /// cache changes no value.
  static const Set<String> _elsewhere = <String>{'seed', 'multiplier', 'cacheSize'};

  List<Widget> _styleControls(DesignNode node) {
    final _DesignState ui = designUI;
    final int id = node.id;
    final Object? own = node.style;
    if (own is! Json) return <Widget>[rowItem('Open style', () => openResource('$own.json'), text: sharedName(own))];
    Design edited(void Function(Json style) write) =>
        ui.design.edit(id, (Json data) => write(data['styleValue'] as Json));
    void source(String key, String value) => ui.apply(edited((Json style) {
      style
        ..remove('expression')
        ..remove('imageMap')
        ..[key] = value;
    }));
    // Zoom and the like come from the schema, so a setting that Iris adds is here too.
    final Json form = widget.schemas.at('expressions', <String, dynamic>{'variables': <dynamic>[node.data]}, const <dynamic>['variables', 0, 'styleValue']);
    final Json properties = widget.schemas.resolve(form, own)['properties'] as Json;
    Widget? number(String key) {
      final Setting setting = widget.schemas.resolve(properties[key] as Json, own[key]);
      if (setting case {'type': 'number' || 'integer', 'default': final num usual}) {
        final String name = _styleLabels[key] ?? words(key);
        final num value = own[key] is num ? own[key] as num : usual;
        final num? least = setting['minimum'] as num?, most = setting['maximum'] as num?;
        void write(num next) => ui.stage(edited((Json style) {
          if (next == usual) {
            style.remove(key);
          } else {
            style[key] = plain(next);
          }
        }));
        final SettingScale? scale = SettingScale.forField(
          'generators',
          const <dynamic>['style'],
          key,
          setting,
          const <String, dynamic>{},
          advanced: false,
        );
        return scale == null
            ? inspectorField(name, value, (dynamic next) => write(next as num), min: least, max: most, decimal: setting['type'] == 'number', width: 68)
            : _slideRow(name, value, scale.low, scale.high, write, whole: scale.integer, min: least, max: most);
      }
      return null;
    }

    final bool cells = own['cellularFrequency'] is num && own['cellularFrequency'] as num > 0;
    // Iris has no octaves for a formula or an image.
    final Iterable<String> settings = properties.keys.where(
      (String key) => !_elsewhere.contains(key) && (key != 'octaves' || own['expression'] == null && own['imageMap'] == null),
    );
    void reseed() => ui.apply(edited((Json style) => style['seed'] = ui.design.freeSeed));
    final String style = '${own['style'] ?? IrisGeneratorStyle.style}';
    final String? linked = switch (own) {
      {'expression': final String key} => 'expressions/$key.json',
      {'imageMap': final String key} => 'image-maps/$key.json',
      _ => null,
    };
    return <Widget>[
      if (linked != null)
        rowItem(
          'Open ${called(linked)}',
          () => openResource(linked, section: 'Design'),
          text: nameOf(linked).full,
          trailing: ArcaneIcon.chevronRight(size: IconSize.xs),
        )
      else
        rowItem(
          'Choose noise style',
          () => chooseNoise(style, (String chosen) => source('style', chosen)),
          text: style,
          height: 40,
          trailing: ArcaneIcon.chevronDown(size: IconSize.xs),
        ),
      bar(<Widget>[
        if (linked != null)
          tool('Noise style', () => chooseNoise(style, (String chosen) => source('style', chosen))),
        for (final (String folder, String key, String title) in const <(String, String, String)>[
          ('expressions', 'expression', 'Noise design'),
          ('image-maps', 'imageMap', 'Image map'),
        ])
          tool(
            title,
            () => pickChoice(
              title,
              '${own[key] ?? ''}',
              Choices.of(<Choice>[
                for (final Choice choice in widget.schemas.values.resource(folder, index).items)
                  if ('$folder/${choice.key}.json' != path) choice,
              ]),
              (String chosen) => source(key, chosen),
            ),
            active: own[key] != null,
          ),
      ], gap: 2),
      for (final String key in settings)
        if (!key.startsWith('cellular')) ?number(key),
      if (own['seed'] case final int seed)
        Row(spacing: 6, children: <Widget>[
          Expanded(
            child: inspectorField(
              'Seed',
              seed,
              (dynamic next) => ui.apply(edited((Json style) => style['seed'] = next)),
              width: 68,
            ),
          ),
          tool('Another seed', reseed, icon: ArcaneIcon.shuffle, padding: 4),
        ])
      else
        action('Set seed', reseed),
      for (final String key in settings)
        if (key == 'cellularFrequency' || cells && key.startsWith('cellular')) ?number(key),
      tool('All settings', () => _openEntry(node)),
    ];
  }

  void _openEntry(DesignNode node) {
    designUI.commit();
    final Json doc = pack.read(path);
    for (final String list in const <String>['variables', 'functions']) {
      final Object? entries = doc[list];
      if (entries is! List) continue;
      final int at = entries.indexWhere((Object? entry) => entry is Json && entry['name'] == node.name);
      if (at >= 0) return openResource(path, trail: <dynamic>[list, at, 'styleValue']);
    }
  }

  // Edits

  void _rename(int id, String name) {
    try {
      designUI.apply(designUI.design.rename(id, name.trim()));
    } on FormatException catch (error) {
      setState(() => message = error.message);
    }
  }

  void _duplicate(int id) {
    final _DesignState ui = designUI;
    final (Design next, int copy) = ui.design.duplicate(id);
    final Spot place = ui.places[id]!;
    ui
      .._select(copy)
      ..apply(next, at: (x: place.x + 24, y: place.y + NodeBox.heightOf(ui.design, id) + 18))
      ..select(copy);
  }

  void _delete(int id) => designUI.apply(designUI.design.remove(<int>{id}));

  void _turn(int id) {
    final Design design = designUI.design;
    final int? source = design[id].feeds.whereType<Wire>().firstOrNull?.from;
    _pickNode(
      'Operation',
      operations.where(_offered),
      source,
      (NodeKind kind) => designUI.apply(designUI.design.turn(id, kind)),
      selected: design[id].kind.id,
    );
  }

  /// A function with more coordinates only comes from a file that has one.
  bool _offered(NodeKind kind) => switch (kind.pattern?.coordinates) {
    null || IrisExpressionFunction.args => true,
    final int count => designUI.design.nodes.values.any((DesignNode node) => node.coordinates == count),
  };

  void _insert(int id, int port) {
    final _DesignState ui = designUI;
    final Wire feed = ui.design.feedsOf(id)[port] as Wire;
    final bool pattern = ui.design.portOf(id, port) is PatternPort;
    if (pattern) return _insertAfter(feed.from);
    _pickNode('Insert', operations.where(_offered), feed.from, (NodeKind kind) {
      if (kind.id == 'warp') return _warp(id, port);
      final (Design next, int added) = ui.design.insert(kind, id, port);
      ui
        ..apply(next)
        ..select(added);
    });
  }

  void _insertAfter(int id) => _pickNode('Insert', operations.where(_offered), id, (NodeKind kind) => _operate(kind, id));

  /// Shifts every noise behind [port] of [id] by two new ones.
  void _warp(int id, int port) {
    final _DesignState ui = designUI;
    Design next;
    final int x, z;
    (next, x) = ui.design.addNoise(_shiftStyle, zoom: 2.5, seed: ui.design.freeSeed, name: 'shiftX');
    (next, z) = next.addNoise(_shiftStyle, zoom: 2.5, seed: next.freeSeed, name: 'shiftZ');
    final int first = next.next;
    next = next.warpInto(id, port, Wire(x), Wire(z), kinds['warp']!.ports.last.initial);
    if (next.next == first) return setState(() => message = 'There is no noise to warp here.');
    ui
      ..apply(next)
      ..select(first);
  }

  /// Puts an operation behind [id], in its place.
  void _operate(NodeKind kind, int? id) {
    final _DesignState ui = designUI;
    if (kind.id == 'warp' && id != null) {
      final (int, int)? use = ui.design.usesOf(id).where(((int, int) use) => ui.design.portOf(use.$1, use.$2) is! PatternPort).firstOrNull;
      if (use != null) return _warp(use.$1, use.$2);
    }
    final Design next;
    final int added;
    if (id == null) {
      final (Design made, int node) = ui.design.add(kind);
      next = made.connect(node, Design.output, 0);
      added = node;
    } else {
      (next, added) = ui.design.after(kind, id);
    }
    ui
      ..apply(next)
      ..select(added);
  }

  void _addNoise() => chooseNoise('', (String style) {
    final (Design next, int noise) = designUI.design.addNoise(style, seed: designUI.design.freeSeed);
    _mixIn(next, noise);
  });

  void _mixIn(Design next, int source) {
    final _DesignState ui = designUI;
    final int? selected = ui.selected;
    final Design mixed = next.mixIn(source, selected);
    ui.apply(mixed);
    // The next noise goes to the next free port of the same mix.
    final int user = mixed.usesOf(source).first.$1;
    ui.select(user == Design.output ? source : user);
  }

  void _addOperation() {
    final _DesignState ui = designUI;
    final int? from = ui.selected == null || ui.selected == Design.output
        ? (ui.design.result is Wire ? (ui.design.result as Wire).from : null)
        : ui.selected;
    _pickNode('Add operation', <NodeKind>[...operations.where(_offered), ..._sources], from, (NodeKind kind) {
      if (kind.isSource) return _addSource(kind);
      _operate(kind, from);
    });
  }

  static final List<NodeKind> _sources = <NodeKind>[Sources.number, Sources.x, Sources.z, Sources.engine, Sources.stream];

  static Json _sourceData(NodeKind kind) => <String, dynamic>{
    if (kind == Sources.number) 'staticValue': .5,
    if (kind == Sources.engine) 'engineValue': IrisEnums.IrisEngineValueType.first,
    if (kind == Sources.stream) 'engineStreamValue': IrisEnums.IrisEngineStreamType.first,
  };

  void _addSource(NodeKind kind) {
    final (Design next, int added) = designUI.design.add(kind, data: _sourceData(kind));
    _mixIn(next, added);
  }

  /// A wire was dropped where nothing is. Offers what can take it.
  void _useNode(int from, {required Spot at}) {
    final _DesignState ui = designUI;
    _pickNode(
      'Add operation',
      operations.where((NodeKind kind) => _offered(kind) && ui.design.freePortOf(kind, from) != null),
      from,
      (NodeKind kind) {
        final (Design next, int added) = ui.design.add(kind, feeds: <int, Feed>{ui.design.freePortOf(kind, from)!: Wire(from)});
        ui
          ..apply(next, at: at)
          ..select(added);
      },
    );
  }

  /// Chooses what goes into [port] of [id]: a node of the design or a new one.
  void _feedPort(int id, int port, {Spot? at}) {
    final _DesignState ui = designUI;
    final Design design = ui.design;
    final bool pattern = design.portOf(id, port) is PatternPort;
    final Feed now = design.feedsOf(id)[port];
    void connect(Design next, int from) => ui
      ..apply(next.connect(from, id, port), at: at)
      ..select(id);
    void noise() => chooseNoise('', (String style) {
      final (Design next, int added) = ui.design.addNoise(style, seed: ui.design.freeSeed);
      connect(next, added);
    });
    if (at != null && pattern) return noise();
    const String newNoise = '+noise';
    pickChoice(
      'Connect ${design.portOf(id, port).label}',
      now is Wire ? '${now.from}' : '',
      Choices.of(<Choice>[
        const Choice(newNoise, 'New', null, 'Noise'),
        if (!pattern)
          for (final NodeKind kind in _sources) Choice(kind.id, 'New', null, kind.title),
        for (final int from in design.nodes.keys)
          if (at == null && design.refusal(from, id, port) == null) Choice('$from', design[from].kind.title, null, _nodeTitle(from)),
      ]),
      (String key) {
        if (key == newNoise) return noise();
        if (kinds[key] case final NodeKind kind?) {
          final (Design next, int added) = ui.design.add(kind, data: _sourceData(kind));
          return connect(next, added);
        }
        connect(ui.design, int.parse(key));
      },
      art: (Choice choice) => switch (int.tryParse(choice.key)) {
        final int node => _nodePicture(node, 44),
        null => SizedBox(width: 44, height: 44, child: Center(child: ArcaneIcon.plus(size: IconSize.sm))),
      },
      artHeight: 52,
    );
  }

  /// The operations with a picture of what each one makes of [source].
  void _pickNode(String title, Iterable<NodeKind> offered, int? source, void Function(NodeKind kind) onPick, {String selected = ''}) {
    final _DesignState ui = designUI;
    final Object subject = (ui.design, ui.area, ui.shown.palette, source);
    pickChoice(
      title,
      selected,
      Choices.of(<Choice>[for (final NodeKind kind in offered) Choice(kind.id, kind.group.title, null, kind.title)]),
      (String key) => onPick(kinds[key]!),
      art: (Choice choice) {
        final NodeKind kind = kinds[choice.key]!;
        return kind.isSource
            ? SizedBox(width: 44, height: 44, child: Center(child: ArcaneIcon.plus(size: IconSize.sm)))
            : _Sketched(ui.operations, (kind.id, subject), kind.id, () => ui.operationPicture(kind, source), width: 44, height: 44);
      },
      artHeight: 52,
    );
  }
}

/// The formula of the design as text. It is taken once a graph can show it.
class _FormulaField extends StatefulWidget {
  final _DesignState ui;
  const _FormulaField(this.ui, {super.key});
  @override
  State<_FormulaField> createState() => _FormulaFieldState();
}

class _FormulaFieldState extends State<_FormulaField> {
  String? _text;
  String _problem = '';

  void _take() {
    final _DesignState ui = widget.ui;
    final String? text = _text?.trim();
    if (text == null || text == ui.design.formula) return setState(() => _text = null);
    try {
      final Json doc = <String, dynamic>{...ui.design.write(), 'expression': text};
      final Design design = Design.read(doc, snippets: ui._snippet, loose: ui.design.loose);
      _text = null;
      _problem = '';
      ui.replace(design);
    } on FormatException catch (error) {
      setState(() => _problem = error.message);
    }
  }

  @override
  Widget build(BuildContext context) => stack(<Widget>[
    TextArea(
      name: 'Formula',
      value: _text ?? widget.ui.design.formula,
      rows: 4,
      resize: TextAreaResize.vertical,
      onChanged: (String text) => setState(() => _text = text),
    ),
    if (_text != null)
      bar(<Widget>[
        action('Apply formula', _take, primary: true),
        action('Cancel', () => setState(() {
          _text = null;
          _problem = '';
        }), quiet: true),
      ]),
    if (_problem.isNotEmpty) label(_problem, size: 12, wrap: true, color: StudioColors(context.isDark).problem),
  ], gap: 5);
}
