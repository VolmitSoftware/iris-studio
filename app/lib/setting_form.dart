part of 'studio.dart';

/// The settings of an object as Iris lists them, for a design view. A new
/// setting of Iris gets its row without a change here.
extension _SettingForms on _Studio {
  /// The settings of the object at [trail] in the open file. [names] picks and
  /// orders them, and [without] leaves some out.
  Widget settingForm(
    dynamic doc,
    List<dynamic> trail, {
    Iterable<Object>? names,
    Set<String> without = const <String>{},
    String? owner,
  }) {
    final _Cursor c = _Cursor(this, doc, trail);
    return settingsArea(stack(<Widget>[
      for (final Object key in names ?? c.available.keys)
        if (!without.contains(key)) ..._FormRow(this, c, key, 0, owner: owner).build(),
    ], gap: 1));
  }

  void openSettings(Iterable<List<dynamic>> trails) => setState(() => expanded.addAll(trails.map(jsonEncode)));
  void toggleSetting(String pointer) => setState(() {
    if (!expanded.remove(pointer)) expanded.add(pointer);
  });

  /// Asks for a name that is not among [taken].
  void namePanel(String title, String field, String initial, Iterable<Object?> taken, void Function(String) save) {
    String text = initial;
    panel(title, (double w, double h) {
      final String name = text.trim();
      final bool used = taken.contains(name);
      return stack(<Widget>[
        TextInput(
          label: field,
          autofocus: true,
          value: text,
          onChanged: (String s) => setPanel(() => text = s),
        ),
        if (used && name != initial) hint('This name is already in use.'),
        bar(<Widget>[
          action(
            title,
            name.isEmpty || used
                ? null
                : () {
                    closePanel();
                    save(name);
                  },
            primary: true,
          ),
        ]),
      ]);
    }, fits: true);
  }
}

/// One setting of a form, with the settings inside it when it is open.
class _FormRow {
  final _Studio app;
  final _Cursor c;
  final dynamic key;
  final int depth;

  /// What the form is for, where several are on screen.
  final String? owner;
  _FormRow(this.app, this.c, this.key, this.depth, {this.owner});

  late final List<Setting> forms = c.forms(key);
  late final Setting form = c.selected(key);
  late final Object? value = c.get(key);
  late final List<dynamic> trail = <dynamic>[...c.trail, key];
  late final String pointer = jsonEncode(trail);
  late final bool has = c.has(key);
  late final bool number = form.definition == 'procedural-value';
  late final Choices? choices = number ? null : c.options(key as Object, form);
  late final OptionPicker? picker = number ? null : form.options?.picker;
  late final Setting? list = number ? null : forms.where((Setting form) => form['type'] == 'array').firstOrNull;
  late final Setting? item = switch (list) {
    final Setting list => app.widget.schemas.forms(app.widget.schemas.property(list, 0)).first,
    null => null,
  };

  /// What the list holds. Another value than a list is replaced.
  static List<dynamic> _items(Object? value) => value is List ? value : const <dynamic>[];
  late final List<dynamic> items = _items(value);

  String _title(Object? key) => settingCaption('$key', c.schema.definition);

  /// The setting with its place, for the labels that are read out.
  late final String name = <String>[
    ?owner,
    for (final (int i, Object? step) in trail.skip(math.max(0, trail.length - 1 - depth)).indexed)
      step is int ? '${step + 1}' : i == 0 && owner == null ? _title(step) : _title(step).toLowerCase(),
  ].join(' ');

  /// Parts have a tree of their own.
  bool get holdsParts {
    final Schemas schemas = app.widget.schemas;
    final Setting part = schemas.forms(schemas.at('procedural', null, <dynamic>['parts', 0])).first;
    bool holds(Setting form) => form.definition == part.definition;
    return forms.any(holds) ||
        item != null &&
            (holds(item!) ||
                (item!['properties'] as Json? ?? const <String, dynamic>{}).values.any(
                  (Object? node) => schemas.forms(node! as Json).any(holds),
                ));
  }

  /// The values of a short list that can each be in it once.
  late final List<String>? chips = _chips();
  List<String>? _chips() {
    final SettingOptions? options = item?.options;
    if (options == null ||
        options.open ||
        !options.sources.every((OptionSource source) => source is ValueSource || source is LocalSource) ||
        items.toSet().length != items.length) {
      return null;
    }
    final Choices choices = app.widget.schemas.values.choicesFor(item!, (file: c.path, trail: <dynamic>[...trail, 0]), c.document, app.index)!;
    final Set<String> values = <String>{for (final Choice choice in choices.items) choice.key, for (final Object? old in items) '$old'};
    return values.isEmpty || values.length > 12 ? null : values.toList();
  }

  /// Whether the list is a pair of numbers.
  bool get pair =>
      list?['minItems'] == 2 &&
      (list!['maxItems'] == 2 || _items(form['default']).length == 2) &&
      const <String>{'number', 'integer'}.contains(item?['type']);

  bool get nested => !number && choices == null && chips == null && !pair && (value is Json || value is List);
  bool get open => nested && app.expanded.contains(pointer);
  String get fallback => switch (form['default']) {
    final Object usual when number => valueText(usual),
    _ => app._defaultText(form).isEmpty ? _meaning : app._defaultText(form),
  };

  /// What Iris takes for a setting that is left out.
  String get _meaning => switch (form.follows ?? form.unset) {
    final num usual => valueText(usual),
    final String other when form.follows != null || other == 'parent' => 'As ${words(other).toLowerCase()}',
    'none' || null => 'Not set',
    final Object other => words('$other'),
  };

  /// Only the earlier params are known to a param.
  List<Json>? get params => c.trail.firstOrNull == 'params' && c.trail.length > 1
      ? app.params?.take(c.trail[1] as int).toList()
      : app.params;

  void put(Object? next) => next == '' ? c.remove(key) : c.put(key, next);
  void edit() => app.curveEditor(name, value ?? form['default'] ?? (form.unset is num ? form.unset : null) ?? 1, put, params: params);

  void create() {
    put(app.widget.schemas.initial(form, reference: app.index.firstKey));
    app.openSettings(<List<dynamic>>[trail]);
  }

  void append() {
    final List<dynamic> items = _items(c.now.get(key));
    final List<dynamic> next = <dynamic>[...trail, items.length];
    void add(Object? entry) {
      put(<dynamic>[...items, entry]);
      app.openSettings(<List<dynamic>>[trail, if (entry is Json) next]);
    }

    if (item!.options?.picker == OptionPicker.blocks) {
      app.browse((String block) => add('$block${app.stateSuffix(app.state)}'), 'minecraft:stone', const <String, String>{});
      return;
    }
    final Choices? entries = app.widget.schemas.values.choicesFor(item!, (file: c.path, trail: next), c.document, app.index);
    if (entries == null) {
      add(app.widget.schemas.initial(item!, reference: app.index.firstKey));
      return;
    }
    final String? folder = item!.resource;
    app.pickChoice(
      name,
      '',
      entries,
      add,
      other: folder == null
          ? null
          : app.createResource(
              type: folder,
              linked: (Pack pack, String id) => c.put(key, <dynamic>[...items, id], withResources: pack),
            ),
    );
  }

  Widget field(Object? value, Json schema, String placeholder, void Function(dynamic) write, [int? place]) => _Scalar(
    key: ValueKey<String>('$pointer/${place ?? ''}'),
    name: place == null ? name : '$name ${place + 1}',
    placeholder: placeholder,
    value: value ?? '',
    schema: schema,
    write: write,
  );

  Widget link(String name, void Function() open, String text, {bool muted = false, bool unknown = false, Widget? leading}) => _Press(
    name,
    open,
    fill: true,
    padding: 6,
    child: Row(
      spacing: 5,
      children: <Widget>[
        ?leading,
        Expanded(
          child: label(text, size: 12, muted: muted, color: unknown ? app.paint.problem : muted ? null : app.paint.link),
        ),
        if (unknown) app.unknownMark(),
      ],
    ),
  );

  Widget get control {
    if (number) {
      if (value != null && value is! num) return link('Edit $name', edit, valueText(value));
      final Setting constant = forms.firstWhere((Setting form) => form['type'] == 'number');
      return field(value, constant, fallback, put);
    }
    if (pair) {
      final List<dynamic> ends = _items(value), usual = _items(form['default']);
      return Row(
        spacing: 4,
        children: <Widget>[
          for (int i = 0; i < 2; i++)
            Expanded(
              child: field(ends.elementAtOrNull(i), item!, valueText(usual.elementAtOrNull(i) ?? ''), (dynamic next) {
                put(<dynamic>[for (int j = 0; j < 2; j++) j == i ? next : ends.elementAtOrNull(j) ?? usual.elementAtOrNull(j) ?? next]);
              }, i),
            ),
        ],
      );
    }
    if (choices != null || picker != null) {
      final bool blocks = picker == OptionPicker.blocks, unset = value == null || value == '';
      final String text = unset ? fallback : '$value';
      return link(
        'Choose $name',
        () => app.chooseProperty(c.now, key, form),
        blocks ? text.replaceFirst('minecraft:', '') : choices == null ? text : app.choiceName(choices!, text),
        muted: unset,
        unknown: !unset && choices != null && !choices!.has('$value'),
        leading: blocks && text.contains(':')
            ? app.faceIcon(app.blockFace(text), 22)
            : switch (app._itemOf(c, form, value)) {
                final ItemFace item => app.itemPicture(item, 22),
                null => null,
              },
      );
    }
    if (form['type'] == 'boolean' && form.unset != null) {
      Widget part(String text, bool? state, [int share = 1]) {
        final bool active = value == state;
        return Expanded(
          flex: share,
          child: _Press(
            '$name ${text.toLowerCase()}',
            () => state == null ? c.remove(key) : put(state),
            primary: active,
            fill: true,
            height: 24,
            padding: 0,
            child: Center(
              child: label(text, size: 12, bold: active, color: active ? Color(app.paint.palette.onAccent) : null),
            ),
          ),
        );
      }

      return Row(
        children: <Widget>[
          Expanded(
            child: Container(
              decoration: BoxDecoration(border: Border.all(color: app.paint.border), borderRadius: Radius.xs),
              child: Row(children: <Widget>[part(fallback, null, 2), part('True', true), part('False', false)]),
            ),
          ),
        ],
      );
    }
    if (form['type'] == 'boolean') {
      return Row(
        children: <Widget>[
          _switch(
            label: name,
            inline: true,
            value: (value ?? form['default']) == true,
            onChanged: put,
          ),
        ],
      );
    }
    if (list != null || form['type'] == 'object') {
      final bool given = app._defaultText(form).isNotEmpty;
      return link(given ? 'Defaults of $name' : 'Add $name', given || list == null ? create : append, given ? 'Defaults' : 'Add');
    }
    return field(value, form, fallback, put);
  }

  Widget get caption {
    final String text = key is int ? '${(key as int) + 1}' : _title(key);
    if (!nested) return inset(label(text, size: 12, muted: !has), x: 17, y: 0);
    final String about = value is List ? '${items.length}' : app.describe(c.path, trail, value);
    return _Press(
      '${open ? 'Close' : 'Open'} $name',
      () => app.toggleSetting(pointer),
      fill: true,
      padding: 0,
      child: Row(
        spacing: 3,
        children: <Widget>[
          (open ? ArcaneIcon.chevronDown : ArcaneIcon.chevronRight)(size: IconSize.xs),
          label(text, size: 12),
          const SizedBox(width: 4),
          if (app._itemOf(c, form, value) case final ItemFace item) app.itemPicture(item, 22),
          Expanded(child: label(about, size: 12, muted: true)),
        ],
      ),
    );
  }

  String get help => <String>[
    if (form.doc.isNotEmpty) form.doc,
    <String>[
      if (app._defaultText(form) case final String text when text.isNotEmpty) 'Default $text',
      if (number ? forms.firstOrNull : form case final Setting limits
          when limits['minimum'] != null || limits['maximum'] != null)
        _bounds(limits['minimum'], limits['maximum']),
    ].join(' · '),
  ].where((String line) => line.isNotEmpty).join('\n');

  Widget get row {
    final String? file = app._linkedFile(form, value);
    final bool map = value is Json && form['additionalProperties'] is Json;
    Widget button(String name, void Function() press, IconData icon) => tool(name, press, icon: icon, padding: 3);
    final List<Widget> buttons = <Widget>[
      if (number) button('Value of $name', edit, ArcaneIcon.pencil),
      if (file != null && app.pack.files.containsKey(file))
        button('Open ${app.called(file)}', () => app.openResource(file), ArcaneIcon.externalLink),
      if (nested && list != null && items.length < (list!['maxItems'] as num? ?? double.infinity))
        button('Add to $name', append, ArcaneIcon.plus),
      if (key is int && open && (c.value as List<dynamic>).length < (c.schema['maxItems'] as num? ?? double.infinity))
        button('Duplicate $name', () => c.duplicate(key as int), ArcaneIcon.copy),
      if (map) button('Add to $name', () => app.addKey(_Cursor(app, c.document, trail)), ArcaneIcon.plus),
      if (!number && forms.length > 1 && (has || forms.any(_offered)))
        button('Format of $name', () => app.changeForm(c.now, key), ArcaneIcon.repeat),
      if (has && !c.required(key))
        button('${key is int ? 'Remove' : 'Reset'} $name', () => c.remove(key), ArcaneIcon.x)
      else
        const SizedBox(width: 20),
    ];
    return _SettingRow(
      const Color(0x00000000),
      help,
      SizedBox(
        height: 32,
        child: Row(
          children: <Widget>[
            SizedBox(width: math.min(4, depth) * 10),
            Expanded(child: caption),
            if (nested || chips != null)
              ...buttons
            else
              Expanded(child: Row(children: <Widget>[Expanded(child: control), ...buttons])),
          ],
        ),
      ),
    );
  }

  bool _offered(Setting form) => form.snippet && (app.index.byType[form.resource]?.isNotEmpty ?? false);

  Widget _indented(Widget child) =>
      Padding(padding: EdgeInsets.only(left: 17.0 + math.min(4, depth) * 10, bottom: 5), child: child);

  Widget _picture() => _Press(
    'Edit $name graph',
    edit,
    fill: true,
    height: 66,
    padding: 1,
    child: _Drawn(
      (jsonEncode(<dynamic>[value, params]), app.dark),
      null,
      () => _CurveGraph(value, app.dark, params: Recipe(<String, dynamic>{'params': params}).usualParams).pixels,
      alt: '$name graph',
      height: 62,
      keep: true,
    ),
  );

  Widget _choices(List<String> values) {
    return bar(<Widget>[
      for (final String option in values)
        tool(
          option.length < 3 || option != option.toUpperCase() ? option : words(option.toLowerCase()),
          () {
            final List<dynamic> next = <dynamic>[
              for (final Object? old in items)
                if (old != option) old,
              if (!items.contains(option)) option,
            ];
            next.isEmpty ? c.remove(key) : put(next);
          },
          active: items.contains(option),
          height: 24,
          padding: 6,
        ),
    ], gap: 3);
  }

  Widget _order() {
    final int at = key as int, count = (c.value as List<dynamic>).length;
    return bar(<Widget>[
      tool('Move $name up', at == 0 ? null : () => c.reorder(at, at - 1), icon: ArcaneIcon.arrowUp),
      tool('Move $name down', at + 1 == count ? null : () => c.reorder(at, at + 1), icon: ArcaneIcon.arrowDown),
    ], gap: 2);
  }

  List<Widget> build() {
    if (holdsParts) return const <Widget>[];
    final _Cursor? inner = open ? _Cursor(app, c.document, trail) : null;
    return <Widget>[
      row,
      if (number && const <String>{'Keyframes', 'Curve'}.contains(_curveKind(value))) _indented(_picture()),
      if (chips case final List<String> values) _indented(_choices(values)),
      if (inner != null) ...<Widget>[
        if (key is int && (c.value as List<dynamic>).length > 1) _indented(_order()),
        for (final dynamic child in <dynamic>{
          for (int i = 0; i < items.length; i++) i,
          if (value case final Json object) ...<String>[...inner.available.keys, ...object.keys],
        })
          ..._FormRow(app, inner, child, depth + 1, owner: owner).build(),
      ],
    ];
  }
}
