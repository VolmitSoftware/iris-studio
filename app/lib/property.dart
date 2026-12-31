part of 'studio.dart';

/// A cursor is short lived. Each transaction starts from the current draft,
/// even when a text field loses focus as another control is pressed.
class _Cursor {
  final _Studio app;
  final String path, type;
  final List<dynamic> trail;
  final dynamic document;
  late final dynamic value;
  late final Setting schema;
  late final Json available;
  _Cursor(this.app, this.document, [List<dynamic>? branch])
    : path = app.path,
      type = app.fileType,
      trail = List.of(branch ?? app.crumbs) {
    final schemas = app.widget.schemas;
    dynamic target = document;
    var node = schemas.root(type, document);
    dynamic parent;
    for (final step in trail) {
      node = schemas.property(schemas.resolve(node, target), step);
      parent = target;
      target = target[step];
    }
    value = target;
    schema = schemas.resolve(node, value);
    available = {...?schema['properties'] as Json?};
    available.removeWhere((String key, _) => hasNoEffect(type, document, trail, key) && !has(key));
    if (schema.states &&
        parent is Json &&
        parent['block'] is String) {
      for (final state
          in schemas.values
              .states(app.appearance(parent['block']).id)
              .entries) {
        available[state.key] = <String, dynamic>{
          'type': 'string',
          'x-doc': '${parent["block"]} block state',
          'x-options': <String, dynamic>{
            'open': false,
            'sources': <dynamic>[
              <String, dynamic>{'kind': 'values', 'values': state.value.toList()},
            ],
          },
        };
      }
    }
  }

  /// This branch in the open file as it is now. A row stays on screen while
  /// other settings change.
  _Cursor get now {
    if (app.path != path) return this;
    final Object? current = app.document.value;
    return identical(current, document) || validTrail(current, trail).length < trail.length
        ? this
        : _Cursor(app, current, trail);
  }

  /// The settings it does not have yet, the required ones first.
  late final List<String> unset = <String>[
    for (final bool needed in const <bool>[true, false])
      for (final String key in available.keys)
        if (!has(key) && required(key) == needed) key,
  ];

  Json raw(dynamic key) =>
      available[key] ?? app.widget.schemas.property(schema, key);
  bool has(dynamic key) => value is List
      ? key is int && key >= 0 && key < value.length
      : value is Map && value.containsKey(key);
  dynamic get(dynamic key) => has(key) ? value[key] : null;
  bool required(dynamic key) =>
      (schema['required'] as List? ?? []).contains(key);
  List<Setting> forms(dynamic key) => app.widget.schemas.forms(raw(key));

  /// The form of the value. Without one, the form that its default has.
  Setting selected(dynamic key) => app.widget.schemas.resolve(raw(key), get(key));
  Choices? options(Object key, Setting schema) => app.widget.schemas.values.choicesFor(
    schema,
    (file: path, trail: [...trail, key]),
    document,
    app.index,
  );

  void commit(
    void Function(dynamic owner) apply, {
    Pack? withResources,
    void Function()? after,
  }) {
    if (app.history == null ||
        app.path != path ||
        !app.pack.files.containsKey(path)) {
      return;
    }
    final pack = withResources ?? app.pack;
    final root = jsonDecode(utf8.decode(pack.files[path]!));
    dynamic owner = root;
    for (final step in trail) {
      if (!(owner is Map && owner.containsKey(step) ||
          owner is List && step is int && step >= 0 && step < owner.length)) {
        return;
      }
      owner = owner[step];
    }
    apply(owner);
    app.change(() {
      app.history!.edit(pack.write(path, root));
      app.activateBranch(trail);
      after?.call();
      app.activateBranch(validTrail(root, app.crumbs));
    });
  }

  void put(
    dynamic key,
    dynamic next, {
    Pack? withResources,
    bool enter = false,
    Map<String, String>? states,
  }) {
    commit(
      (owner) {
        if (owner is List && owner.length == key) {
          owner.add(next);
        } else {
          owner[key] = next;
        }
        if (states != null && owner is Map) {
          if (states.isEmpty) {
            owner.remove('data');
          } else {
            final old = owner['data'];
            owner['data'] = {
              for (final pair in states.entries)
                pair.key:
                    old is Map &&
                        old.containsKey(pair.key) &&
                        '${old[pair.key]}' == pair.value
                    ? old[pair.key]
                    : pair.value,
            };
          }
        }
      },
      withResources: withResources,
      after: () {
        app.selectedKey = '$key';
        if (!has(key) && app.filter.isNotEmpty) app.filter = '$key';
        if (enter) {
          app.activateBranch([...trail, key]);
          app.filter = app.selectedKey = '';
          app.allKeys = true;
        }
        if (enter || !has(key) && value is List) app.revealBranch = true;
      },
    );
  }

  void remove(dynamic key) => commit(
    (owner) {
      if (owner is List) {
        owner.removeAt(key);
      } else {
        owner.remove(key);
      }
    },
    after: () {
      app.selectedKey = '';
    },
  );
  void reorder(int from, int to) => commit(
    (owner) => owner.insert(to, owner.removeAt(from)),
    after: () {
      app.selectedKey = '$to';
    },
  );
  void duplicate(int i) => commit(
    (owner) => owner.insert(i + 1, Schemas.copy(owner[i])),
    after: () {
      app.selectedKey = '${i + 1}';
    },
  );
}

/// The offset at which a list shows its rows [from] to [to]. It stays where it
/// is when they are on the screen, and otherwise begins above [branch].
double revealRows(
  double offset, {
  required double height,
  required double extent,
  required int branch,
  required int from,
  required int to,
}) {
  if (from * extent >= offset && (to + 1) * extent <= offset + height) return offset;
  final double top = math.max(0, branch - 2) * extent;
  if ((from + 1) * extent <= top + height) return top;
  return math.max(0, from - height ~/ extent ~/ 2) * extent;
}

/// What a row takes from the width of its list.
typedef _RowShape = ({bool tall, bool wide, double title, double number});

class _SettingRow extends StatefulWidget {
  final Widget child;
  final Color background;
  final String help;
  const _SettingRow(this.background, this.help, this.child);
  @override
  State<_SettingRow> createState() => _SettingRowState();
}

class _SettingRowState extends State<_SettingRow> {
  bool hover = false;
  @override
  Widget build(BuildContext context) => OnHover(
    action: (v) {
      if (mounted && v != hover) setState(() => hover = v);
    },
    child: Tooltip(
      message: widget.help,
      child: Container(
        color: hover ? StudioColors(context.isDark).hover : widget.background,
        child: widget.child,
      ),
    ),
  );
}

extension _Properties on _Studio {
  Set<String> get expanded => expandedSettings.putIfAbsent(path, () => {});
  void activateBranch(List<dynamic> trail) {
    crumbs
      ..clear()
      ..addAll(trail);
    for (int i = 1; i <= trail.length; i++) {
      expanded.add(jsonEncode(trail.take(i).toList()));
    }
  }

  void descend(_Cursor c, dynamic key) => setState(() {
    final next = [...c.trail, key];
    revealBranch = filter.isNotEmpty;
    if (expanded.remove(jsonEncode(next))) {
      activateBranch(c.trail);
      selectedKey = '$key';
    } else {
      activateBranch(next);
      selectedKey = '';
    }
    filter = '';
  });
  void selectKey(_Cursor c, dynamic key) {
    setState(() {
      activateBranch(c.trail);
      selectedKey = '$key';
    });
    if (!settingsSide) {
      panel('Setting details', (w, h) => scroll(detail(c, key), h));
    }
  }

  void setBlock(_Cursor c, dynamic key) {
    final data = c.value is Map ? c.value['data'] : null;
    final current = c.get(key);
    final separate = key == 'block' && c.available.containsKey('data');
    final id = current is String && current.isNotEmpty
        ? current
        : 'minecraft:stone';
    browse(
      (String block) {
        c.put(
          key,
          separate ? block : '$block${stateSuffix(state)}',
          states: separate ? Map.of(state) : null,
        );
      },
      id,
      {
        ...inlineStates(id),
        if (separate && data is Map)
          for (final e in data.entries) '${e.key}': '${e.value}',
      },
    );
  }

  void chooseProperty(_Cursor c, dynamic key, Setting schema) {
    final Object? existing = c.get(key);
    final String caption = key is int ? 'Item ${key + 1}' : settingWords('$key');
    final String text = existing is String ? existing : '';
    void take(Object? next) {
      if (next != existing) c.put(key, next);
    }

    switch (schema.options?.picker) {
      case OptionPicker.color:
        return pickColor(caption, text, take);
      case OptionPicker.blocks:
        return setBlock(c, key);
      case OptionPicker.noise:
        return chooseNoise(text.isEmpty ? '${schema['default'] ?? ''}' : text, take);
      case _:
    }
    if (c.options(key, schema) case final Choices choices) {
      final List<ResourceSource> folders = <ResourceSource>[
        ...?schema.options?.sources.whereType<ResourceSource>(),
      ];
      final String? folder = folders.length == 1 ? folders.single.type : null;
      final Object? value = switch (existing) {
        final Json entry when folder != null => entry[_entryKey(c, key, folder)],
        null => choices.find('${schema['default']}') == null ? null : schema['default'],
        _ => existing,
      };
      pickChoice(
        folder == null ? caption : 'Choose ${typeNoun(folder)}',
        value == null || value is Map || value is List ? '' : _choiceKey(schema, value),
        choices,
        (String s) => take(
          (schema['enum'] as List<dynamic>?)?.firstWhere((dynamic number) => '$number' == s) ?? s,
        ),
        art: _choiceArt(schema.options),
        other: folder == null
            ? null
            : createResource(
                type: folder,
                initial: folder.startsWith('snippet/') && existing is Json ? existing : null,
                linked: (Pack pack, String name) => c.put(key, name, withResources: pack),
              ),
      );
      return;
    }
    if (existing is String && schema['type'] == 'object' && c.selected(key).snippet) {
      final file = targetPath(c.selected(key).resource!, existing);
      if (file != null && pack.files.containsKey(file)) {
        try {
          c.put(key, pack.read(file), enter: true);
          return;
        } on FormatException catch (e) {
          setState(() => message = 'Could not read ${called(file)}. ${e.message}');
          return;
        }
      }
    }
    final Object? next = widget.schemas.initial(schema, reference: index.firstKey);
    if (next is Json && existing is String) {
      if (c.selected(key).resource case final String folder) {
        if (_entryKey(c, key, folder) case final String name) next[name] = existing;
      }
    }
    if (next is Json && schema.label == 'Weighted entry') next.putIfAbsent('weight', () => 1);
    c.put(key, next, enter: next is List || next is Map);
  }

  /// The property of a weighted entry that names its file.
  String? _entryKey(_Cursor c, dynamic key, String folder) => <String>[
    for (final Setting form in c.forms(key))
      if (form['properties'] case final Json properties)
        for (final MapEntry<String, dynamic> entry in properties.entries)
          if (widget.schemas.resolve(entry.value as Json).resource == folder) entry.key,
  ].firstOrNull;

  /// The choice for [value]. A fixed number can be written as 2 or 2.0.
  String _choiceKey(Setting schema, Object? value) =>
      '${(schema['enum'] as List<dynamic>?)?.firstWhere((dynamic number) => number == value, orElse: () => value) ?? value}';

  /// The item that a setting or a loot entry names.
  ItemFace? _itemOf(_Cursor c, Setting schema, Object? value) => switch (value) {
    '' => null,
    final String id when schema.options?.items ?? false =>
      lootFace(<String, dynamic>{if (c.value case final Json entry) ...entry, 'type': id}),
    {'type': final String id} when id.isNotEmpty && _names(schema, 'type') => lootFace(value as Json),
    _ => null,
  };

  bool _names(Setting schema, String key) =>
      schema['properties'] is Json && (widget.schemas.resolve(widget.schemas.property(schema, key)).options?.items ?? false);

  /// Blocks show their picture, and files their type.
  Widget Function(Choice)? _choiceArt(SettingOptions? options) => options?.blocks ?? false
      ? (Choice choice) => switch (choice.file) {
          final String file => fileIcon(file),
          null when choice.key.startsWith('#') => const SizedBox(width: 24),
          null => blockIcon(choice.key, 24),
        }
      : null;

  void changeForm(_Cursor c, dynamic key, {bool adding = false}) {
    final List<Setting> options = c.forms(key);
    final Setting current = c.selected(key);
    if (options.length == 1) {
      chooseProperty(c, key, options.first);
      return;
    }
    pickChoice(
      adding ? 'Add item' : 'Value format',
      adding ? '' : current.label,
      Choices.of([
        for (final Setting schema in options) Choice(schema.label, schema.resource ?? schema.doc),
      ]),
      (value) {
        final Setting schema = options.firstWhere((Setting form) => form.label == value);
        if (!adding && current.label == schema.label && c.has(key)) {
          if (c.get(key) is List || c.get(key) is Map) descend(c, key);
          return;
        }
        chooseProperty(c, key, schema);
      },
    );
  }

  void addKey(_Cursor c) {
    void add(String key) {
      if (!unusedKey(c, key)) return;
      if (c.raw(key).isNotEmpty) {
        chooseProperty(c, key, c.selected(key));
        return;
      }
      pickChoice('Value type', '', Choices.values(Schemas.freeTypes), (type) {
        final Object? value = widget.schemas.initial(<String, dynamic>{'type': type});
        c.put(key, value, enter: value is Map || value is List);
      });
    }

    final List<String> unset = [
      for (final String key in c.available.keys)
        if (!c.has(key)) key,
    ];
    if (unset.isEmpty) {
      nameKey(c, 'Add property', add);
    } else {
      pickChoice('Add property', '', Choices.values(unset, open: true), add);
    }
  }

  bool unusedKey(_Cursor c, String key) {
    final bool taken = c.has(key);
    if (taken) setState(() => message = 'This property is already set.');
    return !taken;
  }

  void renameKey(_Cursor c, String key) =>
      nameKey(c, 'Rename property', (String next) {
        if (!unusedKey(c, next)) return;
        c.commit((owner) => owner[next] = owner.remove(key));
      }, key: key);

  /// Names a key of a map, from the values that Iris lists for it.
  void nameKey(
    _Cursor c,
    String title,
    void Function(String) done, {
    String key = '',
  }) {
    void take(String next) {
      if (next != key) done(next);
    }

    switch (c.schema.keyOptions?.picker) {
      case OptionPicker.blocks:
        return browse(take, key.isEmpty ? 'minecraft:stone' : key);
      case OptionPicker.color:
        return pickColor(title, key, take);
      case OptionPicker.noise:
        return chooseNoise(key, take);
      case OptionPicker.list:
        return pickChoice(
          title,
          key,
          widget.schemas.values.keysFor(c.schema, (file: path, trail: <dynamic>[...c.trail, key]), c.document, index)!,
          take,
        );
      case null:
    }
    String name = key;
    panel(title, (w, h) {
      final bool taken = name != key && c.has(name);
      void save() {
        closePanel();
        if (name != key) done(name);
      }

      return stack([
        TextInput(
          label: 'Property name',
          autofocus: true,
          value: name,
          onChanged: (v) => setPanel(() => name = v),
        ),
        if (taken) hint('This property is already set.'),
        bar([
          action(
            key.isEmpty ? title : 'Rename',
            name.isEmpty || taken ? null : save,
            primary: true,
          ),
        ]),
      ]);
    }, fits: true);
  }

  Widget properties(
    double width,
    double h,
    dynamic doc, {
    required bool preview,
  }) {
    activateBranch(validTrail(doc, crumbs));
    final c = _Cursor(this, doc);
    final maxSide = width - 490;
    final list = c.value is List;
    final keys = <dynamic>[
      if (list)
        for (int i = 0; i < c.value.length; i++) i,
      if (c.value is Map) ...c.value.keys,
    ];
    final absent = c.unset;
    final q = filter.toLowerCase();
    bool matches(dynamic key) =>
        q.isEmpty ||
        '$key ${settingWords('$key')} ${summary(c.get(key))} ${describe(path, [...c.trail, key], c.get(key))} ${c.selected(key).doc}'
            .toLowerCase()
            .contains(q);
    final visible = keys.where(matches).toList();
    final List<String> possible = q.isEmpty || allKeys ? absent.where(matches).toList() : const <String>[];
    final List<SettingPath> deep = q.trim().isEmpty
        ? const <SettingPath>[]
        : settingSearch.find(widget.schemas, fileType, doc, crumbs, filter.trim(), setOnly: !allKeys);
    final selected =
        [
          ...visible,
          ...possible,
        ].where((k) => '$k' == selectedKey).firstOrNull ??
        visible.firstOrNull ??
        possible.firstOrNull;
    final details = selected != null && (selectedKey.isNotEmpty || q.isNotEmpty);
    final side = width >= 760 && (preview || details)
        ? paneWidth('Inspector', (width * .29).clamp(260.0, 342.0),250,maxSide) : 0.0;
    settingsSide = side > 0;
    final w = width - side;
    settingsWide = w > 430;
    if (c.value is! List && c.value is! Map) {
      return scalarRoot(w, h, doc);
    }
    final String here = jsonEncode(crumbs);
    final Map<String, _Cursor> branches = <String, _Cursor>{here: c};
    _Cursor branchAt(List<dynamic> trail) => branches[jsonEncode(trail)] ??= _Cursor(this, doc, trail);
    final List<SettingRow> rows = settingRows(
      doc,
      from: q.isEmpty ? const <dynamic>[] : crumbs,
      open: (List<dynamic> trail) => expanded.contains(jsonEncode(trail)),
      unset: (List<dynamic> trail) => q.isNotEmpty
          ? jsonEncode(trail) == here ? possible : const <String>[]
          : allKeys ? branchAt(trail).unset : const <String>[],
      shown: q.isEmpty ? null : matches,
    );
    bool inBranch(SettingRow row) => jsonEncode(row.trail) == here;
    final tall = w < 525;
    final double extent = tall ? 68 : 36;
    final area = math.max(1.0, h - _filterHeight);
    if (revealBranch && q.isEmpty) {
      final int first = rows.indexWhere(inBranch);
      final int at = selectedKey.isEmpty
          ? -1
          : rows.indexWhere((SettingRow row) => '${row.key}' == selectedKey && inBranch(row));
      if (first >= 0) {
        branchOffset = revealRows(
          branchOffset,
          height: area,
          extent: extent,
          branch: first,
          from: at < 0 ? first : at,
          to: at < 0 ? rows.lastIndexWhere(inBranch) : at,
        );
      }
    }
    revealBranch = false;
    final add = list ? 'Add item' : 'Add property';
    final allowed =
        !list || c.value.length < (c.schema['maxItems'] ?? double.infinity);
    void insert() {
      final _Cursor branch = c.now;
      if (list) {
        final key = branch.value.length;
        final List<Setting> kinds = branch.forms(key);
        if (kinds.length == 1 || (kinds.length == 2 && kinds.last.snippet)) {
          chooseProperty(branch, key, kinds.first);
        } else {
          changeForm(branch, key, adding: true);
        }
      } else {
        addKey(branch);
      }
    }

    // A list has no settings of its own, so it shows the count of what it is in.
    final _Cursor owner = list && q.isEmpty
        ? branchAt(crumbs.sublist(0, math.max(0, crumbs.lastIndexWhere((dynamic step) => step is String))))
        : c;
    final ({int set, int unset})? counted = owner.value is Map && owner.unset.isNotEmpty
        ? (set: owner.value.length as int, unset: owner.unset.length)
        : null;
    final String place = crumbs.isEmpty
        ? nameOf(path).what
        : settingTitle(crumbs);
    final bool inside = crumbs.isNotEmpty;
    Widget crumbBar() => Row(
      children: [
        if (inside)
          tool(
            'Up one level',
            () => setState(() {
              expanded.remove(jsonEncode(crumbs));
              selectedKey = '${crumbs.removeLast()}';
              filter = '';
              revealBranch = true;
            }),
            icon: ArcaneIcon.arrowUp,
          ),
        if (inside && w > 400)
          tool(
            'Root',
            () => setState(() {
              crumbs.clear();
              expanded.clear();
              filter = selectedKey = '';
              branchOffset = 0;
            }),
          ),

        Expanded(
          child: label(place, bold: true),
        ),
        if (tall)
          tool(add, allowed ? insert : null, icon: ArcaneIcon.plus)
        else
          action(add, allowed ? insert : null, primary: true),
      ],
    );
    final bool focuses = settingSearch.focuses;
    settingSearch.focuses = false;
    Widget controls() => Row(
      spacing: 6,
      children: [
        Expanded(
          child: Container(
            key: ValueKey<int>(settingSearch.asked),
            child: startControl(
              searchBox(
                'Find a setting',
                filter,
                (s) => setState(() {
                  filter = s;
                  branchOffset = 0;
                  revealBranch = s.isEmpty;
                }),
              ),
              takes: focuses,
            ),
          ),
        ),
        if (counted != null || q.isNotEmpty) ...[
          tool(
            counted == null ? 'All' : 'All ${counted.set + counted.unset}',
            () => setState(() => allKeys = revealBranch = true),
            active: allKeys,
            padding: 6,
          ),
          tool(
            counted == null ? 'Set' : 'Set ${counted.set}',
            () => setState(() {
              allKeys = false;
              revealBranch = true;
            }),
            active: !allKeys,
            padding: 6,
          ),
        ] else
          label(
            '${keys.length} ${keys.length == 1 ? "entry" : "entries"}',
            size: 12,
            muted: true,
          ),
      ],
    );
    final _RowShape shape = (
      tall: tall,
      wide: settingsWide,
      title: (w * .35).clamp(170.0, 310.0),
      number: math.min(150.0, w * .26),
    );
    Widget inspector(double width,double height) {
      final previewHeight=paneWidth('Preview height',math.min(details ? height*.5 : height-8,width*.95+76),
          165,math.max(165,height-(details ? 152 : 8)));
      return Container(
      color: paint.panel,
      child:scroll(stack([
        if (preview) ...[
          resourcePreview(previewHeight,small:true),
          if(details && height>317) rowDivider('Preview height',previewHeight,165,height-152),
        ],
        if (details)
          part((
            doc, pack, settingPointer([...c.trail, selected]), seed, widget.atlas,
            widget.schemas.values.registries,
          ), () => inset(detail(c, selected),x:12,y:10)),
      ],gap:0),height,id:'resource-side-$path'),
    );
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: stack([
            part((
              settingPointer(crumbs), path, filter, allKeys, list, allowed, keys.length, counted, w > 400, tall, settingSearch.asked,
            ), () => filterHeader(crumbBar(), controls())),
            if (rows.isEmpty && deep.isEmpty)
              inset(
                hint(q.isEmpty ? 'No entries. Use $add to begin.' : 'No matching settings.'),
                y: 18,
              )
            else
              ListView.builder(
                key: ValueKey('$path-$q-$allKeys'),
                itemCount: rows.length + (deep.isEmpty ? 0 : deep.length + 1),
                scrollTop: branchOffset,
                onScroll: (double top) => branchOffset = top,
                itemExtent: extent,
                height: area,
                itemBuilder: (_, i) {
                  if (i == rows.length) {
                    return Container(
                      height: extent,
                      alignment: Alignment.centerLeft,
                      padding: const EdgeInsets.only(left: 10),
                      child: label('Other levels   ·   ${deep.length}', size: 12, muted: true),
                    );
                  }
                  if (i > rows.length) return foundRow(deep[i - rows.length - 1], doc, tall: tall);
                  final SettingRow row = rows[i];
                  final dynamic key = row.key;
                  if (key == null) {
                    final pad = math.min(
                      10.0 + row.trail.length * 14,
                      w * .25,
                    );
                    final text = row.unset == 0 ? 'Empty' : 'Available settings   ·   ${row.unset}';
                    return part((text, pad, tall), () => Container(
                      height: extent,
                      alignment: Alignment.centerLeft,
                      padding: EdgeInsets.only(left: pad),
                      child: label(text, size: 12, muted: true),
                    ));
                  }
                  final focused = selectedKey == '$key' && inBranch(row);
                  return propertyRow(branchAt(row.trail), key, shape, focused, i.isOdd);
                },
              ),
          ], gap: 0),
        ),
        if (side > 0) ...[
          paneDivider('Inspector',side,h,250,maxSide),
          SizedBox(width:side-6,height:h,child:inspector(side-6,h)),
        ],
      ],
    );
  }

  /// The file that a value names. A setting that takes other names too only
  /// has one when it exists.
  String? _linkedFile(Setting schema, Object? value) {
    if (value is! String) return null;
    final List<String> files = <String>[
      for (final ResourceSource source in schema.options?.sources.whereType<ResourceSource>() ?? const <ResourceSource>[])
        ?targetPath(source.type, value),
    ];
    return files.where(pack.files.containsKey).firstOrNull ??
        (schema.options?.sources.length == 1 ? files.firstOrNull : null);
  }

  String _defaultText(Setting schema) => switch (schema['default']) {
    null || '' || <dynamic>[] => '',
    final Map<dynamic, dynamic> value when value.isEmpty => '',
    final Object value => summary(value),
  };

  Widget propertyRow(_Cursor c, dynamic key, _RowShape shape, bool focused, bool odd) {
    final has = c.has(key);
    final Setting schema = c.selected(key);
    final value = c.get(key);
    final String? dest = _linkedFile(schema, value);
    final String summaryText = dest != null && value is String && index.linkAt(path, [...c.trail, key]) == null
        ? nameOf(dest).full
        : describe(path, [...c.trail, key], value);
    final title = key is int ? 'Item ${key + 1}' : '$key';
    final titleKey = key is int ? '#${key + 1}' : '$key';
    final Choices? options = c.options(key, schema);
    final bool color = schema.options?.picker == OptionPicker.color;
    // A value of the wrong type is replaced in the picker, not edited as it is.
    final bool pick = options != null || color;
    final bool isComplex = !pick && (value is Map || value is List);
    final block = schema.options?.blocks ?? false;
    final image = block && value is String
        ? value
        : value is Map && value['block'] is String
        ? value['block'] as String
        : null;
    final bool unknown = options != null && value != null && value != '' && !options.has(_choiceKey(schema, value));
    final String fallback = _defaultText(schema);
    final multi = c.forms(key).length > 1;
    final depth = c.trail.length;
    final pointer = settingPointer([...c.trail, key]);
    final open = isComplex && expanded.contains(jsonEncode([...c.trail, key]));
    final bool required = c.required(key);
    final bool linked = dest != null && pack.files.containsKey(dest);
    final int length = c.value is List ? c.value.length : 0;
    final bool full = length >= (c.schema['maxItems'] ?? double.infinity);
    final bool details = multi ||
        !settingsSide &&
            (value is num || schema['default'] is num ||
                key == 'dimensionHeight' || key is String && !c.available.containsKey(key));
    final _BlockFace? face = has && image != null
        ? blockFace(image, value is Json && value['data'] is Map
            ? {for (final e in value['data'].entries) '${e.key}': '${e.value}'}
            : null)
        : !has && block && fallback.isNotEmpty
        ? blockFace(fallback)
        : null;
    final ItemFace? item = has ? _itemOf(c, schema, value) : null;
    final String description = schema.doc;
    final help = [
      pointer,
      if (description.isNotEmpty) description,
      [
        schema.label,
        required ? 'Required' : 'Optional',
        if (fallback.isNotEmpty) 'Default   $fallback',
      ].join('   ·   '),
    ].join('\n');
    void control() {
      if (has && isComplex) {
        descend(c, key);
      } else if (has && !pick && value is bool) {
        c.put(key, !value);
      } else if (has && !pick) {
        setState(() {
          activateBranch(c.trail);
          selectedKey = '$key';
        });
      } else {
        final _Cursor branch = c.now;
        chooseProperty(branch, key, branch.selected(key));
      }
    }

    // The help names the setting, its form and its default.
    final Object shown = (
      help, summaryText, isComplex ? null : value, schema.label, isComplex || pick ? null : schema,
      (has: has, complex: isComplex, pick: pick, multi: multi, open: open, unknown: unknown, details: details),
      (dest, linked), color ? colorCode(value) : null, face ?? (item, item == null ? null : widget.atlas), key is int ? (length, full) : null,
    );
    Widget name() => _Press(
      titleKey,
      control,
      fill: true,
      flat: true,
      height: 36,
      padding: 0,
      child: Row(
        spacing: 6,
        children: [
          SizedBox(width: math.min(6, depth) * 14.0 + 4),
          SizedBox(
            width: 14,
            child: isComplex
                ? (open ? ArcaneIcon.chevronDown : ArcaneIcon.chevronRight)(
                    size: IconSize.xs,
                  )
                : !has
                ? ArcaneIcon.plus(size: IconSize.xs)
                : null,
          ),
          Expanded(
            child: label(
              title,
              mono: true,
              size: 12,
              muted: !has && !required,
            ),
          ),
        ],
      ),
    );
    Widget field() {
      final Widget editor;
      if (!has) {
        editor = _Press(
          'Add $titleKey',
          control,
          fill: true,
          flat: true,
          padding: 10,
          height: shape.tall ? 32 : 36,
          child: Row(
            spacing: 6,
            children: [
              if (face != null) faceIcon(face, 25),
              Expanded(
                child: label(
                  fallback.isNotEmpty
                      ? 'Default   $fallback'
                      : required
                      ? 'Required'
                      : '${schema.label}   ·   optional',
                  size: 12,
                  muted: true,
                ),
              ),
              label('Add', size: 12, color: paint.link),
            ],
          ),
        );
      } else if (!pick && value is bool) {
        editor = _switch(
          label: titleKey,
          inline: true,
          value: value,
          onChanged: (v) => c.put(key, v),
        );
      } else if (isComplex || pick || value == null) {
        editor = _Press(
          'Edit $titleKey',
          value == null ? () => changeForm(c.now, key) : control,
          fill: true,
          flat: true,
          height: shape.tall ? 32 : 36,
          padding: 10,
          child: Row(
            spacing: 6,
            children: [
              if (face != null) faceIcon(face, 26),
              if (item != null) itemPicture(item, 26),
              if (color && colorCode(value) != null)
                swatch(colorCode(value)!, 20),
              if (dest != null) fileIcon(dest),
              Expanded(
                child: label(
                  summaryText.isEmpty ? 'Choose…' : summaryText,
                  size: 12,
                  mono: !isComplex && dest == null,
                  color: unknown ? paint.problem : paint.link,
                ),
              ),
              if (unknown) unknownMark(),
              if (!isComplex) ArcaneIcon.chevronDown(size: IconSize.xs),
            ],
          ),
        );
      } else {
        editor = _Scalar(
          key: ValueKey('$path/${c.trail}/$titleKey'),
          name: titleKey,
          value: value,
          schema: schema,
          write: (v) => c.put(key, v),
          focus: control,
        );
      }
      return !has || isComplex || pick || value == null
          ? editor
          : Row(
              children: [
                const SizedBox(width: 8),
                if (value is bool)
                  editor
                else if (value is num)
                  SizedBox(width: shape.number, child: editor)
                else
                  Expanded(child: editor),
                if (value is bool || value is num)
                  Expanded(
                    child: _Press(
                      'Select $pointer',
                      control,
                      fill: true,
                      flat: true,
                      height: shape.tall ? 32 : 36,
                      padding: 0,
                      child: const SizedBox.shrink(),
                    ),
                  ),
              ],
            );
    }

    Widget buttons() => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (linked)
          tool(
            'Open ${called(dest)}',
            () => openResource(dest),
            icon: ArcaneIcon.externalLink,
          ),
        if (multi)
          tool(
            'Format $titleKey',
            () => changeForm(c.now, key),
            icon: ArcaneIcon.repeat,
            padding: 4,
          ),
        if (has && key is int && shape.wide) ...[
          tool(
            'Move $titleKey up',
            key == 0 ? null : () => c.reorder(key, key - 1),
            icon: ArcaneIcon.arrowUp,
            padding: 3,
          ),
          tool(
            'Move $titleKey down',
            key + 1 >= length ? null : () => c.reorder(key, key + 1),
            icon: ArcaneIcon.arrowDown,
            padding: 3,
          ),
          if (!full)
            tool(
              'Duplicate $titleKey',
              () => c.duplicate(key),
              icon: ArcaneIcon.copy,
              padding: 3,
            ),
        ],
        if (details)
          tool(
            'Details $titleKey',
            () => selectKey(c.now, key),
            icon: ArcaneIcon.slidersHorizontal,
            tip: 'Value controls and formats',
            padding: 4,
          ),
        if (value is String &&
            !pick &&
            (value.length > 60 || value.contains('\n')))
          tool(
            'Edit text',
            () => editText(c.now, key, value),
            icon: ArcaneIcon.maximize,
          ),
        if (has)
          tool(
            'Remove $titleKey',
            () => c.remove(key),
            icon: ArcaneIcon.x,
            padding: 4,
          ),
      ],
    );
    return part((shown, shape, focused, odd), () => _SettingRow(
      focused ? paint.selected : paint.propertyBackground(depth, odd),
      help,
      Container(
        height: shape.tall ? 68 : 36,
        padding: const EdgeInsets.only(right: 6),
        child: shape.tall
            ? stack([
                Row(
                  children: [
                    Expanded(child: part(shown, name)),
                    part((shown, shape.wide), buttons),
                  ],
                ),
                part((shown, shape.tall, shape.number), () => SizedBox(height: 32, child: field())),
              ], gap: 0)
            : Row(
                children: [
                  SizedBox(width: shape.title + 14, child: part(shown, name)),
                  Container(width: 1, height: 36, color: paint.divider),
                  Expanded(child: part((shown, shape.tall, shape.number), field)),
                  part((shown, shape.wide), buttons),
                ],
              ),
      ),
    ), key: ValueKey('$path/$pointer'));
  }

  Widget detail(_Cursor c, dynamic key) {
    final has = c.has(key);
    final value = c.get(key);
    final Setting schema = c.selected(key);
    final List<Setting> forms = c.forms(key);
    final String? target = schema.resource;
    final String? dest = _linkedFile(schema, value);
    final Setting? snippet = forms.where((Setting form) => form.snippet).firstOrNull;
    final block = value is Map
        ? value['block']
        : schema.options?.blocks ?? false
        ? value
        : null;
    final ItemFace? item = _itemOf(c, schema, value);
    final numeric = schema['type'] == 'integer' || schema['type'] == 'number';
    final options = schema['enum'];
    final candidate = has ? value : schema['default'];
    final issue = has ? numericIssue(schema, value) : null;
    final scale = candidate is num && candidate.isFinite && c.document is Json
        ? SettingScale.forField(
            c.type,
            c.trail,
            key,
            schema,
            c.document,
            advanced: true,
            pack: pack,
          )
        : null;
    final fallback = schema['default'];
    return stack([
      heading(key is int ? 'Item ${key + 1}' : '$key'),
        label(
          settingTitle([...c.trail, key]),
          size: 12,
          selectable: true,
          wrap: true,
        ),
      if (c.type == 'dimensions' &&
          c.trail.isEmpty &&
          const {
            'dimensionHeight',
            'logicalHeight',
            'fluidHeight',
          }.contains(key))
        bar([action('Edit build limits', () => editBuildLimits(c.path))]),
      if (forms.any((Setting form) => form.label == 'Keyframes'))
        bar([
          action(
            'Edit curve',
            () => curveEditor(
              '$key',
              value ??
                  fallback ??
                  [
                    [0, 0],
                    [1, 1],
                  ],
              (v) => c.put(key, v),
            ),
          ),
        ]),
      if (forms.length > 1)
        hint('Formats   ${forms.map((Setting form) => form.label).join(" / ")}'),
      for (final RegistrySource source
          in schema.options?.sources.whereType<RegistrySource>() ?? const <RegistrySource>[])
        label('Registry   ${source.key}', mono: true, size: 11, wrap: true),
      if (_defaultText(schema) case final String text when text.isNotEmpty)
        bar([
          hint('Default   $text'),
          if (has &&
              value != fallback &&
              (numeric &&
                      fallback is num &&
                      numericIssue(schema, fallback) == null ||
                  fallback is bool && schema['type'] == 'boolean'))
            tool(
              'Use default',
              () {
                closePanel();
                c.put(key, fallback);
              },
              height: 23,
              padding: 4,
            ),
        ]),
      if (issue != null)
        label(issue, size: 12, wrap: true, color: StudioColors(context.isDark).problem),
      if (numeric && options is List && options.isNotEmpty)
        bar([
          for (final n in options)
            _Press(
              'Set $key to $n',
              () {
                closePanel();
                c.put(key, n);
              },
              active: has && value == n,
              outlined: true,
              child: label('$n', mono: true),
            ),
        ])
      else if (scale != null)
        _SettingPreview(
          c,
          key,
          scale,
          candidate,
          seed,
          pack,
          key: ValueKey('${c.path}-${settingPointer([...c.trail, key])}'),
        )
      else if (schema['minimum'] != null || schema['maximum'] != null)
        hint(
          'Range   ${schema['minimum'] ?? "−∞"} to ${schema['maximum'] ?? "∞"}',
        ),
      if (schema['minItems'] != null)
        hint('Minimum entries   ${schema['minItems']}'),
      if (schema.details['$value'] case final String info) hint(info),
      if (block is String) ...[
        Center(
          child: blockIcon(
            block,
            100,
            value is Map && value['data'] is Map
                ? {
                    for (final e in value['data'].entries)
                      '${e.key}': '${e.value}',
                  }
                : null,
          ),
        ),
        label(block, mono: true, size: 11, wrap: true),
      ],
      if (item != null) ...[
        Center(child: itemPicture(item, 100)),
        label(item.name, mono: true, size: 11, wrap: true),
      ],
      if (dest != null)
        rowItem(
          'Open ${called(dest)}',
          pack.files.containsKey(dest) ? () => openResource(dest) : null,
          text: nameOf(dest).full,
          leading: filePicture(dest, 28),
          height: 40,
          trailing: pack.files.containsKey(dest) ? ArcaneIcon.externalLink(size: IconSize.xs) : unknownMark(),
        ),
      bar([
        if (snippet != null && value is Json)
          action('Make shared setting', () {
            newResource(
              type: snippet.resource!,
              initial: value,
              linked: (pack, name) => c.put(key, name, withResources: pack),
            );
          }),
        if (schema.snippet &&
            dest != null &&
            pack.files.containsKey(dest))
          action('Inline copy', () {
            closePanel();
            chooseProperty(
              c,
              key,
              forms.firstWhere((Setting form) => form['type'] == 'object'),
            );
          }),
        if (target == 'objects' &&
            dest != null &&
            dest.startsWith('procedural/') &&
            pack.files.containsKey(dest))
          action('Select variant', () {
            final int variants = Recipe.variantsOf(pack.read(dest));
            final root = (value as String).split('#').first;
            pickChoice(
              'Select variant',
              value,
              Choices.of([
                Choice(root, '', dest, 'All variants'),
                for (var i = 0; i < variants; i++)
                  Choice('$root#$i', '', null, 'Variant $i'),
              ], open: true),
              (s) => c.put(key, s),
            );
          }),
        if (!settingsWide && has && key is int) ...[
          if (key > 0)
            tool('Move up', () {
              closePanel();
              c.reorder(key, key - 1);
            }),
          if (key + 1 < c.value.length)
            tool('Move down', () {
              closePanel();
              c.reorder(key, key + 1);
            }),
          if (c.value.length < (c.schema['maxItems'] ?? double.infinity))
            tool('Duplicate', () {
              closePanel();
              c.duplicate(key);
            }),
        ],
        if (has && key is String && !c.available.containsKey(key))
          action('Rename key', () => renameKey(c, key)),
      ]),
    ], gap: 10);
  }

  void editText(_Cursor c, dynamic key, String original) {
    var text = original;
    panel(
      'Edit text',
      (w, h) => stack([
        TextArea(
          label: '$key',
          rows: 9,
          value: text,
          autofocus: true,
          onChanged: (s) => text = s,
        ),
        bar([
          action('Set text', () {
            try {
              final value = Schemas.parse(text, 'string', c.selected(key));
              closePanel();
              c.put(key, value);
            } on FormatException catch (e) {
              setState(() => message = e.message);
            }
          }, primary: true),
          action('Cancel', closePanel, quiet: true),
        ]),
      ]),
      fits: true,
    );
  }

  Widget scalarRoot(double w, double h, dynamic value) {
    return scroll(
      inset(
        stack([
          heading(nameOf(path).full),
          if (value is bool)
            _switch(
              label: 'Value',
              value: value,
              onChanged: (v) =>
                  change(() => history!.edit(pack.write(path, v))),
            )
          else if (value != null)
            _Scalar(
              name: 'Value',
              value: value,
              schema: <String, dynamic>{'type': Schemas.kind(value)},
              write: (v) => change(() => history!.edit(pack.write(path, v))),
            ),
          bar([
            for (final kind in Schemas.freeTypes)
              tool(
                words(kind),
                () => change(() {
                  final next = widget.schemas.initial(<String, dynamic>{'type': kind});
                  history!.edit(
                    pack.write(path, utf8.encode(jsonEncode(next))),
                  );
                }),
                active: kind == Schemas.kind(value),
              ),
          ]),
        ]),
      ),
      h,
    );
  }
}

class _Scalar extends StatefulWidget {
  final String name;
  final dynamic value;
  final Json schema;
  final void Function(dynamic) write;
  final void Function()? focus;
  final String? placeholder;

  /// Writes each valid value while it is typed, for a draft that a button takes.
  final bool live;
  const _Scalar({
    super.key,
    required this.name,
    this.placeholder,
    required this.value,
    required this.schema,
    required this.write,
    this.focus,
    this.live = false,
  });
  @override
  State<_Scalar> createState() => _ScalarState();
}

class _ScalarState extends State<_Scalar> {
  bool focused = false;
  String? text, error;

  /// The value before the typing began.
  Object? before;
  @override
  void didUpdateWidget(_Scalar oldWidget) {
    if (oldWidget.name != widget.name ||
        oldWidget.value != widget.value && !(widget.live && (typed ?? before) == widget.value)) {
      text = error = null;
    }
  }

  Object parse(String text) => Schemas.parse(
    text,
    widget.schema['type'] ?? Schemas.kind(widget.value),
    widget.schema,
  );

  /// The value of the text in the field, unless it is not one yet.
  Object? get typed {
    try {
      return text == null ? null : parse(text!);
    } on FormatException {
      return null;
    }
  }

  void save() {
    if (text == null) return;
    try {
      final Object parsed = parse(text!);
      text = null;
      error = null;
      if (parsed != widget.value) widget.write(parsed);
      if (mounted) setState(() {});
    } on FormatException catch (e) {
      if (mounted) setState(() => error = e.message);
    }
  }

  @override
  Widget build(BuildContext context) => Row(
    spacing: 4,
    children: [
      Expanded(
        child: _FieldFrame(
          TextInput(
            borderless: true,
            name: widget.name,
            placeholder: widget.placeholder ?? widget.name,
            type: TextInputType.text,
            size: ComponentSize.sm,
            fullWidth: true,
            value: text ?? '${widget.value is num ? plain(widget.value as num) : widget.value}',
            onChanged: (s) {
              if (text == null) before = widget.value;
              setState(() {
                text = s;
                error = null;
              });
              if (!widget.live) return;
              if (typed ?? before case final Object value when value != widget.value) widget.write(value);
            },
            onSubmitted: (_) => save(),
            onFocus: () {
              if (mounted) setState(() => focused = true);
              widget.focus?.call();
            },
            onBlur: () {
              if (!mounted) return;
              setState(() => focused = false);
              save();
            },
          ),
          focused: focused,
        ),
      ),
      if (text != null && error == null && !widget.live) tool('Set', save, active: true),
      if (error != null)
        _Press(
          'Reset',
          () => setState(() {
            text = error = null;
          }),
          tip: 'Reset to ${widget.value}',
          padding: 3,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            spacing: 4,
            children: [
              Container(
                constraints: const BoxConstraints(maxWidth: 70),
                child: label(error!, size: 11, color: StudioColors(context.isDark).problem),
              ),
              ArcaneIcon.undo2(size: IconSize.xs),
            ],
          ),
        ),
    ],
  );
}
