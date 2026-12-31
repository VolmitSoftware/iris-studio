part of 'studio.dart';

/// Bind a specialist inspector to a nested object. The trail is replayed on
/// a fresh revision on commit, so independent fields never replace a sibling.
class _Fields {
  final _Studio app;
  final Json doc;
  final String file;
  final List<dynamic> trail;
  final String prefix;
  final void Function(Json)? initialize;
  _Fields(
    this.app,
    this.doc, {
    this.trail = const [],
    String? file,
    this.prefix = '',
    this.initialize,
  }) : file = file ?? app.path;
  _Fields child(dynamic key, {String? prefix}) => _Fields(
    app,
    doc,
    file: file,
    initialize: initialize,
    trail: [...trail, key],
    prefix: prefix ?? this.prefix,
  );

  /// The object at [key]. Once a pack writes one, Iris drops all of
  /// [fallback], so the first edit writes the rest of it as well.
  _Fields whole(String key, Json fallback, {String? prefix}) => _Fields(
    app,
    doc,
    file: file,
    initialize: (Json root) {
      initialize?.call(root);
      _target(root).putIfAbsent(key, () => <String, dynamic>{...fallback});
    },
    trail: [...trail, key],
    prefix: prefix ?? this.prefix,
  );
  dynamic get object {
    dynamic v = doc;
    for (final key in trail) {
      if (v is Map) {
        v = v[key];
      } else if (v is List && key is int && key >= 0 && key < v.length) {
        v = v[key];
      } else {
        return null;
      }
    }
    return v;
  }

  dynamic get(String field, [dynamic fallback]) {
    final v = object;
    return (v is Map ? v[field] : null) ?? (fallback is num ? plain(fallback) : fallback);
  }

  String name(String field) => prefix.isEmpty ? field : '$prefix $field';
  void update(void Function(Json) write) {
    app.mutate((d) {
      initialize?.call(d);
      write(_target(d));
    }, resource: file);
  }

  Json _target(Json root) {
    Object? value = root;
    for (final Object? step in trail) {
      if (value is Json) {
        value = value.putIfAbsent('$step', () => <String, dynamic>{});
      } else if (value is List &&
          step is int &&
          step >= 0 &&
          step < value.length) {
        value = value[step];
      } else {
        throw FormatException('Open $file in Settings to edit this value.');
      }
    }
    if (value is! Json) {
      throw FormatException('Open the linked value in Settings.');
    }
    return value;
  }

  void set(String field, dynamic value) => update((d) {
    if (value == null) {
      d.remove(field);
    } else {
      d[field] = value;
    }
  });
  void open([dynamic field]) =>
      app.openResource(file, trail: [...trail, ?field]);
  void append(String field, Object value) => update((d) {
    final list = d.putIfAbsent(field, () => <dynamic>[]);
    if (list is! List) throw FormatException('Expected a list at $field');
    list.add(value);
  });
  void removeAt(String field, int i) => update((d) {
    final list = d[field] as List;
    list.removeAt(i);
    if (list.isEmpty) d.remove(field);
  });
  Widget number(
    String key,
    num fallback, {
    String? title,
    num? min,
    num? max,
    double width = 125,
  }) {
    final Setting spec = schema(key);
    return app.inspectorField(
      name(key),
      get(key, fallback),
      (v) => set(key, v),
      title: title ?? words(key),
      decimal: spec['type'] != 'integer',
      min: min ?? spec['minimum'],
      max: max ?? spec['maximum'],
      width: width,
    );
  }
  Widget text(
    String key, {
    String? title,
    String fallback = '',
    bool inline = false,
    double width = 98,
  }) => app.inspectorField(
    name(key),
    get(key, fallback),
    (v) => set(key, v),
    title: title ?? words(key),
    inline: inline,
    width: width,
  );
  Widget toggle(String key, bool fallback, [String? title]) => _switch(
    label: title ?? words(key),
    value: get(key, fallback) == true,
    onChanged: (v) => set(key, v),
  );
  Choices? choicesAt(String key) => app.widget.schemas.values.choicesFor(
    schema(key),
    (file: file, trail: [...trail, key]),
    doc,
    app.index,
  );

  /// Creates a resource and links it to this object in one edit.
  PanelAction create(String type, void Function(Json owner, String id) link) =>
      app.createResource(
        type: type,
        linked: (Pack next, String id) {
          final Json root = next.read(file);
          initialize?.call(root);
          link(_target(root), id);
          app.change(() => app.history!.edit(next.write(file, root)));
        },
      );

  Widget reference(
    String key,
    String type, {
    String? title,
    bool optional = true,
    Choices? choices,
  }) {
    final String value = '${get(key, '')}';
    final String? path = targetPath(type, value);
    return Row(
      spacing: 2,
      children: [
        Expanded(
          child: app.choiceRow(
            name(key),
            value,
            choices ?? app.widget.schemas.values.resource(type, app.index),
            (String s) => set(key, s),
            title: title ?? words(key),
            placeholder: 'Choose',
            other: create(type, (Json owner, String id) => owner[key] = id),
          ),
        ),
        if (path != null && app.pack.files.containsKey(path))
          tool(
            'Open ${app.called(path)}',
            () => app.openResource(path),
            icon: ArcaneIcon.externalLink,
          ),
        if (optional && value.isNotEmpty)
          tool('Clear ${name(key)}', () => set(key, null), icon: ArcaneIcon.x),
      ],
    );
  }

  Widget style(String key, Json fallback, {String? title}) {
    final Object? raw = get(key);
    final String caption = title ?? words(key), shown = app.noiseName(raw ?? fallback);
    Widget row(String name, void Function() open, IconData icon, [Widget? art]) => _Press(
      name,
      open,
      fill: true,
      height: 39,
      tip: shown,
      padding: 8,
      child: Row(
        spacing: 8,
        children: [
          ?art,
          Expanded(child: stack([label(caption), label(shown, size: 12, color: app.paint.link)], gap: 1)),
          icon(size: IconSize.xs),
        ],
      ),
    );
    if (raw is String) {
      final String file = '$raw.json';
      return row('Open ${app.called(file)}', () => app.openResource(file), ArcaneIcon.externalLink);
    }
    final bool other = raw is Json && (raw['expression'] ?? raw['imageMap']) != null;
    final Object? zoom = fallback['zoom'];
    return stack([
      Row(
        spacing: 3,
        children: [
          Expanded(
            child: row(
              'Choose ${name(key)}',
              () => app.chooseNoise(
                other ? '' : shown,
                (value) => child(key).update((d) {
                  d
                    ..remove('expression')
                    ..remove('imageMap')
                    ..['style'] = value;
                  if (raw == null && zoom != IrisGeneratorStyle.zoom) d['zoom'] = zoom;
                }),
              ),
              ArcaneIcon.chevronDown,
              other || !app.knowsStyle(shown) ? null : app.stylePicture(shown, 33, alt: '$shown sample'),
            ),
          ),
          if (raw is Json)
            tool('Edit ${name(key)}', () => open(key), icon: ArcaneIcon.pencil),
          if (raw != null)
            tool(
              'Clear ${name(key)}',
              () => set(key, null),
              icon: ArcaneIcon.x,
            ),
        ],
      ),
      if (raw is Json)
        child(key, prefix: name(key)).number(
          'zoom',
          IrisGeneratorStyle.zoom,
          title: '$caption zoom',
        ),
    ], gap: 4);
  }

  Widget block(
    String key,
    String fallback, {
    String? title,
    bool data = false,
  }) {
    final id = '${get(key, fallback)}';
    final props = blockStates(id, data ? get('data') : null);
    final bool known = app.widget.schemas.values.knowsBlock(id, app.index);
    return app.rowItem(
      'Choose ${name(key)}',
      () => app.browse(
        (String block) => update((Json d) {
          d[key] = data ? block : '$block${app.stateSuffix(app.state)}';
          if (data) {
            if (app.state.isEmpty) {
              d.remove('data');
            } else {
              d['data'] = Map<String, String>.of(app.state);
            }
          }
        }),
        id,
        props,
      ),
      text: title ?? id.split(':').last,
      leading: app.blockIcon(id, 32, props),
      height: 40,
      tip: id,
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 4,
        children: [
          if (!known) app.unknownMark(),
          ArcaneIcon.pencil(size: IconSize.xs),
        ],
      ),
    );
  }
}

extension _FieldGroups on _Fields {
  Setting schema(String field) => app.widget.schemas.resolve(
    app.widget.schemas.at(Schemas.forPath(file), doc, <dynamic>[...trail, field]),
    get(field),
  );

  Widget pair(
    String key,
    List<num> fallback, {
    num? min,
    num? max,
    bool decimal = false,
    String? title,
  }) {
    final raw = get(key);
    final value = raw is List && raw.length == 2 && raw.every((v) => v is num)
        ? raw
        : fallback;
    Widget half(int i) => app.inspectorField(
      name('$key ${i == 0 ? "min" : "max"}'),
      value[i],
      (v) => update((d) {
        final old = d[key];
        final next = <dynamic>[
          ...(old is List && old.length == 2 ? old : fallback),
        ];
        next[i] = v;
        d[key] = next;
      }),
      min: min,
      max: max,
      decimal: decimal,
      title: i == 0 ? 'Min' : 'Max',
      width: 31,
    );
    return stack([
      label(title ?? words(key), size: 12, muted: true),
      Row(
        spacing: 7,
        children: [
          Expanded(child: half(0)),
          Expanded(child: half(1)),
        ],
      ),
      if (value[0] > value[1]) hint('Minimum exceeds maximum.'),
    ], gap: 3);
  }

  /// Two settings of this object next to each other.
  Widget ends(String title, List<(String key, num usual, String title)> fields, {double width = 31}) => stack([
    label(title, size: 12, muted: true),
    Row(
      spacing: 7,
      children: [
        for (final (String key, num usual, String title) in fields)
          Expanded(child: number(key, usual, title: title, width: width)),
      ],
    ),
  ], gap: 3);

  /// Add an item from an existing registry or create it alongside its owner.
  void addReference(
    String key,
    String type, {
    String? title,
    bool unique = true,
    Object Function(String)? wrap,
  }) {
    void add(Json d, String s) {
      final list = d.putIfAbsent(key, () => <dynamic>[]);
      if (list is! List) throw FormatException('Expected a list at $key.');
      if (!unique || !list.contains(s)) list.add(wrap?.call(s) ?? s);
    }

    app.pickChoice(
      title ?? settingWords(key),
      '',
      app.widget.schemas.values.resource(type, app.index),
      (String s) => update((Json d) => add(d, s)),
      other: create(type, add),
    );
  }

  Widget references(
    String key,
    String type, {
    String? title,
    bool allowEmpty = false,
    String? single,
  }) {
    final values = get(key);
    final Choices choices = app.widget.schemas.values.resource(type, app.index);
    return stack([
      Row(
        children: [
          Expanded(child: app.group(title ?? words(key))),
          tool(
            'Add ${name(key)}',
            () => addReference(key, type, title: title),
            icon: ArcaneIcon.plus,
          ),
          if (allowEmpty)
            tool(
              'Clear ${name(key)}',
              () => set(key, <String>[]),
              icon: ArcaneIcon.x,
            ),
        ],
      ),
      if (values is List)
        for (final (i, v) in values.indexed)
          Row(
            children: [
              Expanded(
                child: app.rowItem(
                  'Edit ${name(key)} ${i + 1}',
                  v is! String
                      ? () => open(key)
                      : () => app.pickChoice(
                          title ?? words(key),
                          v,
                          choices,
                          (String s) => update((Json d) => d[key][i] = s),
                          other: create(
                            type,
                            (Json owner, String id) => owner[key][i] = id,
                          ),
                        ),
                  text: app.choiceName(choices, '$v'),
                  trailing: v is String && !choices.has(v)
                      ? app.unknownMark()
                      : null,
                ),
              ),
              if (v is String &&
                  targetPath(type, v) != null &&
                  app.pack.files.containsKey(targetPath(type, v)))
                tool(
                  'Open ${app.called(targetPath(type, v)!)}',
                  () => app.openResource(targetPath(type, v)!),
                  icon: ArcaneIcon.externalLink,
                ),
              tool(
                'Remove ${name(key)} ${i + 1}',
                () => allowEmpty && values.length == 1
                    ? set(key, <String>[])
                    : removeAt(key, i),
                icon: ArcaneIcon.x,
              ),
            ],
          ),
      if (values is! List || values.isEmpty)
        bar([
          action(
            'Choose ${single ?? words(key)}',
            () => addReference(key, type, title: title),
          ),
        ]),
      if (allowEmpty && values is List && values.isEmpty)
        hint('This empty list overrides the inherited selection.'),
    ], gap: 3);
  }

  Widget blocks({
    String key = 'palette',
    String? title,
    bool required = false,
    bool weighted = false,
  }) {
    final entries = get(key);
    final bool shares = weighted && entries is List && entries.length > 1;
    void add() => app.pickMaterialBlock(null, (data) => append(key, data));
    return stack([
      Row(
        children: [
          Expanded(child: app.group(title ?? words(key))),
          tool('Add ${name(key)} block', add, icon: ArcaneIcon.plus),
          if (entries is List && entries.isNotEmpty)
            tool('Edit ${name(key)}', () => open(key), icon: ArcaneIcon.pencil),
        ],
      ),
      if (entries is List)
        for (final (i, v) in entries.indexed)
          Row(
            children: [
              Expanded(
                child: v is Json
                    ? child(key)
                          .child(i, prefix: '${name(key)} ${i + 1}')
                          .block('block', IrisBlockData.block, data: true)
                    : app.rowItem('$v', () => open(key)),
              ),
              if (shares && v is Json)
                SizedBox(
                  width: 64,
                  child: app.inspectorField(
                    '${name(key)} ${i + 1} weight',
                    v['weight'] ?? IrisBlockData.weight,
                    (value) => child(key).child(i).set('weight', value),
                    title: '×',
                    width: 10,
                    min: IrisBlockData.weightRange.min,
                    max: IrisBlockData.weightRange.max,
                  ),
                ),
              if (!required || entries.length > 1)
                tool(
                  'Remove ${name(key)} block ${i + 1}',
                  () => removeAt(key, i),
                  icon: ArcaneIcon.x,
                ),
            ],
          ),
      if (entries is! List || entries.isEmpty)
        bar([action('Choose ${title ?? words(key)} block', add)]),
    ], gap: 3);
  }
}

extension _NewResource on _Studio {
  /// What a setting takes in a resource that has no file yet.
  Choices choicesOf(String type, List<dynamic> trail) {
    final Schemas schemas = widget.schemas;
    return schemas.values.choicesFor(
      schemas.resolve(schemas.at(type, null, trail)),
      (file: '$type/', trail: trail),
      null,
      index,
    )!;
  }
}

extension _SettingChoices on _Fields {
  /// The values the setting lists, or its text where nothing lists them.
  Widget options(
    String key,
    String fallback, {
    String? title,
    bool optional = false,
  }) {
    final Choices? choices = choicesAt(key);
    if (choices == null) return text(key, title: title, fallback: fallback);
    final Object? value = get(key);
    final Widget row = app.choiceRow(
      name(key),
      value == null ? null : '$value',
      choices,
      (String s) {
        if (s != value) set(key, s);
      },
      title: title ?? words(key),
      placeholder: fallback,
    );
    if (!optional || value == null || value == '') return row;
    return Row(
      spacing: 2,
      children: [
        Expanded(child: row),
        tool('Clear ${name(key)}', () => set(key, null), icon: ArcaneIcon.x),
      ],
    );
  }
}
