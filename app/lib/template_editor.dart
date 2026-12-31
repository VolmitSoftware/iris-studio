part of 'studio.dart';

typedef _LinkTemplate = void Function(Pack next, String key);

extension _Templates on _Studio {
  Future<Json> templateList() async {
    final stored = await host.read('templates');
    return stored == null ? {} : jsonDecode(stored) as Json;
  }

  Future<Raster?> templatePreview(StudioTemplate item) async {
    final source = item.source;
    if (item.project || item.type == 'regions') {
      final MapRequest request = MapRequest('BIOME', region: item.project ? null : loadKey(item.root), size: 96, scale: 12);
      try {
        return (await sketches.map(source, seed, request).result).image;
      } on NoiseProblem {
        // Its blocks stand in for a world that Iris cannot draw here.
      }
    }
    if (await drawSmall(source, widget.atlas, sketches, seed, item.root).result case final Raster image) return image;
    final object = item.index
        .targets('objects')
        .where((s) => s.endsWith('.iob'))
        .firstOrNull;
    if (object != null) {
      return objectUI.icon(source.files[object]!, widget.atlas);
    }
    final png = item.index.targets('images').firstOrNull;
    if (png != null) {
      try {
        return Pixels.decode(source.files[png]!).scaled(80, 80);
      } on FormatException {
        // Its blocks stand in for an unreadable image.
      }
    }
    final blocks = item.index.blocks.keys
        .map(normalizeBlock)
        .where(widget.atlas.knows)
        .toSet()
        .take(3)
        .toList();
    if (blocks.isEmpty) return null;
    final Pixels image = Pixels(96, 96);
    for (final (i, block) in blocks.reversed.indexed) {
      final offset = blocks.length == 1 ? 17 : i * 34 ~/ (blocks.length - 1);
      image.draw(widget.atlas.render(block).scaled(62, 62), offset, offset);
    }
    return image;
  }

  Future<void> addTemplate(
    StudioTemplate item,
    String collection,
    bool favorite,
  ) async {
    final library = await templateList();
    final id = 'template-${DateTime.now().microsecondsSinceEpoch}';
    Raster? preview;
    try {
      preview = await templatePreview(item);
    } catch (_) {
      // The original files remain available even without a thumbnail.
    }
    library[id] = {
      'name': item.name,
      'collection': collection.trim(),
      'favorite': favorite,
      'root': item.root,
      'count': item.source.files.length,
      if (preview != null) 'preview': base64Encode(preview.png()),
    };
    await host.write(id, base64Encode(await host.writeArchive(item.archive)));
    await host.write('templates', jsonEncode(library));
  }

  void saveTemplate(String file) {
    final project = file.startsWith('dimensions/');
    final paths = project
        ? pack.files.keys.toList()
        : index.dependencies(file).toList();
    final missing = paths.where((p) => !pack.files.containsKey(p)).toList();
    final selected = <String>{};
    String name = nameOf(file).title,
        collection = '',
        filter = '';
    bool favorite = false;
    late final List<TemplateField> fields;
    try {
      fields = StudioTemplate.fields(pack, file, widget.schemas);
    } catch (e) {
      setState(() => message = 'Cannot read ${called(file)}. ${problemText(e)}');
      return;
    }
    panel('Save as template', (w, h) {
      final choices = fields
          .where((f) => f.trail.length > 1 || f.trail.single != nameSettings[Schemas.forPath(file)])
          .where((f) => f.label.toLowerCase().contains(filter.toLowerCase()))
          .toList();
      return scroll(
        stack([
          nameLabel(file, bold: true),
          hint(
            project
                ? 'Includes the whole project (${counted(paths.length, 'file')}).'
                : 'Includes ${counted(paths.length - 1, 'linked file')}. Each use creates a separate copy.',
          ),
          if (missing.isNotEmpty)
            Text('Missing ${missing.map(called).join(", ")}', color: TextColor.error),
          TextInput(
            label: 'Template name',
            value: name,
            onChanged: (s) => setPanel(() => name = s),
          ),
          TextInput(
            label: 'Collection',
            value: collection,
            onChanged: (s) => setPanel(() => collection = s),
          ),
          Checkbox(
            label: 'Favorite',
            value: favorite,
            onChanged: (v) => setPanel(() => favorite = v),
          ),
          if (fields.isNotEmpty) ...[
            group('Starting parameters   ·   ${selected.length} selected'),
            hint(
              'Select the settings to ask for each time you use this template.',
            ),
            searchBox(
              'Filter parameters',
              filter,
              (s) => setPanel(() => filter = s),
            ),
            if (choices.isNotEmpty)
              ListView.builder(
                key: ValueKey('template-fields-$filter'),
                itemCount: choices.length,
                itemExtent: 32,
                height: math.min(160, choices.length * 32.0),
                itemBuilder: (_, i) {
                  final f = choices[i];
                  return rowItem(
                    'Parameter ${f.label}',
                    () => setPanel(() {
                      if (!selected.add(f.id)) selected.remove(f.id);
                    }),
                    text: f.label,
                    active: selected.contains(f.id),
                    leading: selected.contains(f.id)
                        ? ArcaneIcon.check(size: IconSize.sm)
                        : const SizedBox(width: 16),
                    trailing: Container(
                      constraints: BoxConstraints(maxWidth: w * .32),
                      child: label('${f.value}', muted: true, size: 12),
                    ),
                  );
                },
              ),
          ],
          bar([
            action(
              'Save template',
              busy || name.trim().isEmpty || missing.isNotEmpty
                  ? null
                  : () => run(() async {
                      final item = StudioTemplate.capture(
                        index,
                        file,
                        name,
                        widget.schemas,
                        editable: selected,
                      );
                      await addTemplate(item, collection, favorite);
                      if (mounted) {
                        closePanel();
                        message = 'Saved ${item.name} in My templates.';
                      }
                    }),
              primary: true,
            ),
            action('Cancel', closePanel),
          ]),
        ]),
        h,
        id: 'save-template',
      );
    });
  }

  /// The templates of [type]. What is made of one goes to [folder] below its type, or where
  /// the template has it.
  void templateLibrary({String? type, String? folder, _LinkTemplate? linked}) => run(() async {
    unawaited(assets.media());
    await Future.wait(<Future<void>>[assets.landscapes(), assets.shapes(), assets.editor()]);
    final library = await templateList();
    String term = '';
    bool favorites = false;
    if (!mounted) return;
    void organizeTemplate(String id, void Function() show) {
      final meta = library[id] as Json;
      final name = meta['name'];
      String group = meta['collection'];
      bool remove = false;
      panel(
        'Organize $name',
        (w, h) => stack([
          TextInput(
            label: 'Collection',
            value: group,
            onChanged: (s) => setState(() => group = s),
          ),
          if (remove)
            hint(
              'Remove the saved template from this device? Drafts keep their own files.',
            ),
          bar([
            if (!remove)
              action(
                'Save collection',
                busy
                    ? null
                    : () => run(() async {
                        final next = {
                          ...library,
                          id: {...meta, 'collection': group.trim()},
                        };
                        await host.write('templates', jsonEncode(next));
                        library.addAll(next);
                        show();
                      }),
                primary: true,
              ),
            action(
              remove ? 'Confirm removal' : 'Remove template',
              busy
                  ? null
                  : () => run(() async {
                      if (!remove) {
                        remove = true;
                        return;
                      }
                      final next = {...library}..remove(id);
                      await host.write('templates', jsonEncode(next));
                      library.remove(id);
                      await host.write(id, '');
                      show();
                    }),
            ),
            action('Back', show),
          ]),
        ]),
        fits: true,
      );
    }

    void open(String id, void Function() show) => run(() async {
      if (!RegExp(r'^template-[0-9]+$').hasMatch(id)) {
        throw const FormatException('Invalid template ID.');
      }
      final encoded = await host.read(id);
      if (encoded == null) {
        throw const FormatException('Missing template archive.');
      }
      final StudioTemplate item = StudioTemplate.open(
        await host.readArchive(base64Decode(encoded)),
        widget.schemas,
      );
      if (mounted) {
        useTemplate(
          item,
          show,
          type: type,
          folder: folder,
          linked: linked,
          organize: () => organizeTemplate(id, show),
        );
      }
    });

    void show() {
      panel('My templates', (w, h) {
        final list = library.keys
            .where((id) {
              final meta = library[id];
              final kind = Schemas.forPath(meta['root']);
              return (type == null ||
                      type == kind ||
                      type == 'objects' && kind == 'procedural') &&
                  (!favorites || meta['favorite'] == true) &&
                  '${meta["name"]} ${meta["collection"]} ${meta["root"]}'
                      .toLowerCase()
                      .contains(term.toLowerCase());
            })
            .toList()
            .reversed
            .toList();
        return scroll(
          stack([
            bar([
              if (widget.catalog != null &&
                  (type == null || editions.where(_fits).any((String source) => widget.catalog!.types(source).contains(type))))
                action(
                  'Browse Iris templates',
                  () => builtIns(show, type: type, folder: folder, linked: linked),
                ),
              action(
                'Import template ZIP',
                busy
                    ? null
                    : () => run(() async {
                        final bytes = await host.pick('zip');
                        if (bytes == null) return;
                        final StudioTemplate item = StudioTemplate.open(
                          await host.readArchive(bytes),
                          widget.schemas,
                        );
                        await addTemplate(item, 'Imported', false);
                        library.addAll(await templateList());
                        favorites = false;
                        term = '';
                        message = 'Imported ${item.name}.';
                      }),
              ),
              tool(
                'Favorites',
                () => setPanel(() => favorites = !favorites),
                active: favorites,
              ),
            ]),
            searchBox(
              'Search templates and collections',
              term,
              (s) => setPanel(() => term = s),
            ),
            if (list.isEmpty)
              hint(
                library.isEmpty
                    ? 'Save as template is in the menu of every file.'
                    : 'No templates match this selection.',
              ),
            if (list.isNotEmpty)
              ListView.builder(
                key: ValueKey('templates-$term-$favorites'),
                itemExtent: 66,
                itemCount: list.length,
                height: math.min(math.max(132, h - 155), list.length * 66.0),
                itemBuilder: (_, i) {
                  final id = list[i];
                  final meta = library[id] as Json;
                  final name = meta['name'], fav = meta['favorite'] == true;
                  return Row(
                    children: [
                      Expanded(
                        child: _Press(
                          'Open template $name',
                          busy ? null : () => open(id, show),
                          fill: true,
                          height: 62,
                          child: Row(
                            spacing: 10,
                            children: [
                              if (meta['preview'] != null)
                                picture(
                                  PngImage(base64Decode(meta['preview'])),
                                  width: 48,
                                  height: 48,
                                  alt: name,
                                )
                              else
                                fileIcon(meta['root']),
                              Expanded(
                                child: stack([
                                  label(name, bold: true),
                                  label(
                                    '${capital(typeNoun(Schemas.forPath(meta['root'])))}   ·   ${counted(meta['count'], 'file')}',
                                    size: 11,
                                    muted: true,
                                  ),
                                  if (meta['collection'] != '')
                                    label(
                                      meta['collection'],
                                      size: 11,
                                      color: paint.link,
                                    ),
                                ], gap: 2),
                              ),
                            ],
                          ),
                        ),
                      ),
                      tool(
                        'Favorite $name',
                        busy
                            ? null
                            : () => run(() async {
                                final next = {
                                  ...library,
                                  id: {...meta, 'favorite': !fav},
                                };
                                await host.write('templates', jsonEncode(next));
                                library.addAll(next);
                              }),
                        active: fav,
                        icon: ArcaneIcon.star,
                      ),
                    ],
                  );
                },
              ),
            if (history == null)
              hint(
                'Open a project before adding a component. Dimension templates open as new drafts.',
              ),
          ]),
          h,
          id: 'template-library',
        );
      });
    }

    show();
  });

  /// Whether the templates of [edition] fit. What the End has only grows in the End.
  bool _fits(String edition) => edition != 'end' || history != null && regionGrid.centered;

  void builtIns(void Function() back, {String? type, String? folder, _LinkTemplate? linked}) {
    String source = type == 'spawners' || type == 'entities'
        ? 'underworld'
        : _fits('end') ? 'end' : editions.first;
    String kind = type ?? 'regions', query = '';
    final Map<String, ResourceIndex> libraries = <String, ResourceIndex>{};
    final catalog = widget.catalog!;
    void show() => panel('Iris templates', (w, h) {
      final library = libraries.putIfAbsent(
        source,
        () => PackInspector(widget.schemas).index(catalog.components(source)),
      );
      final paths = library.byType[kind] ?? const <String>[];
      String name(String file) => library.names.of(file).full;
      final list = [
        for (final file in paths)
          if (query.isEmpty ||
              '${name(file)} $file'.toLowerCase().contains(query.toLowerCase()))
            file,
      ];
      return scroll(
        stack([
          bar([
            tool('Back', back),
            for (final String s in editions)
              if (_fits(s)) tool(
                words(s),
                () => setPanel(() => source = s),
                active: source == s,
                tab: true,
              ),
          ]),
          if (type == null || type == 'objects')
            bar([
              for (final t in catalog.types(source))
                if (type == null || t == 'objects' || t == 'procedural')
                  tool(
                    typeTitle(t),
                    () => setPanel(() {
                      kind = t;
                      query = '';
                    }),
                    active: kind == t,
                  ),
            ], gap: 2),
          searchBox(
            'Find an Iris template',
            query,
            (s) => setPanel(() => query = s),
          ),
          hint(
            '${list.length} ${list.length == 1 ? "template" : "templates"}   /   Each copy includes its dependencies.',
          ),
          if (paths.isEmpty)
            hint(
              'No ${typeTitle(kind).toLowerCase()} in ${words(source)}. Try the other pack.',
            ),
          if (list.isNotEmpty)
            ListView.builder(
              key: ValueKey('$source-$kind-$query'),
              itemExtent: 48,
              itemCount: list.length,
              height: math.min(math.max(144, h - 200), list.length * 48.0),
              itemBuilder: (_, i) {
                final file = list[i];
                final title = name(file);
                final count = library.dependencies(file).length;
                return _Press(
                  'Use $title',
                  busy
                      ? null
                      : () => run(() async {
                          final item = StudioTemplate.capture(
                            library,
                            file,
                            title,
                            widget.schemas,
                          );
                          Raster? preview;
                          try {
                            if (kind == 'biomes' || kind == 'regions' && !hasLand(item.source, file)) {
                              final biome = kind == 'regions'
                                  ? 'biomes/${item.source.read(file)["landBiomes"].first}.json'
                                  : file;
                              final BlockRequest request = BlockRequest.ground(item.source.read(biome));
                              final Model model = (await sketches.blocks(item.source, seed, request).result).model;
                              if (model.voxels.isNotEmpty) {
                                preview = model.render(
                                  widget.atlas,
                                  pixels: 360,
                                );
                              }
                            } else if (kind == 'procedural') {
                              preview = Growth(
                                item.source,
                                Recipe(item.source.read(file)),
                                seed,
                                0,
                              ).model().render(widget.atlas, pixels: 360);
                            } else if (kind == 'structures') {
                              final Landmark? landmark =
                                  catalog.landmarks[loadKey(file)];
                              final String? building = item.source.files.keys
                                  .where((String path) => path.startsWith('procedural/'))
                                  .firstOrNull;
                              if (landmark != null) {
                                preview = objectUI
                                    .fixed(landmark.variants.first)
                                    .model
                                    .render(widget.atlas, pixels: 360);
                              } else if (building != null) {
                                preview = Growth(
                                  item.source,
                                  Recipe(item.source.read(building)),
                                  seed,
                                  0,
                                ).model().render(widget.atlas, pixels: 360);
                              }
                            } else if (kind == 'objects') {
                              preview = objectUI
                                  .fixed(item.source.files[file]!)
                                  .model
                                  .render(widget.atlas, pixels: 360);
                            }
                          } on FormatException {
                            // A component can still be copied if it requires the native preview.
                          }
                          useTemplate(
                            item,
                            show,
                            type: type,
                            folder: folder,
                            linked: linked,
                            preview: preview,
                            initialRole:
                                BiomeRole.values
                                    .where(
                                      (role) =>
                                          library.usedBy[file]?.any(
                                            (link) =>
                                                link.trail.first == role.field,
                                          ) ??
                                          false,
                                    )
                                    .firstOrNull ??
                                BiomeRole.land,
                          );
                        }),
                  fill: true,
                  height: 46,
                  child: Row(
                    spacing: 9,
                    children: [
                      fileIcon(file),
                      Expanded(
                        child: stack([
                          label(title, bold: true),
                          label(library.names.of(file).what, size: 11, muted: true),
                        ], gap: 2),
                      ),
                      label(
                        '$count ${count == 1 ? "file" : "files"}',
                        size: 11,
                        muted: true,
                      ),
                    ],
                  ),
                );
              },
            ),
        ], gap: 7),
        h,
        id: 'iris-templates',
      );
    });
    show();
  }

  void useTemplate(
    StudioTemplate item,
    void Function() back, {
    String? type,
    String? folder,
    _LinkTemplate? linked,
    void Function()? organize,
    Raster? preview,
    BiomeRole initialRole = BiomeRole.land,
  }) {
    var role = initialRole;
    String name = item.name;
    final List<TemplateField> parameters = item.parameters
        .where((TemplateField field) => field.trail.length > 1 || field.trail.single != nameSettings[item.type])
        .toList();
    final inputs = {
      for (final field in parameters) field.id: field.value.toString(),
    };
    final project = item.project;
    final target = project || history == null ? null : pack;
    final usable = project || target != null;
    const skip = 'Leave unassigned';
    String owner = skip;
    final owners = target == null || linked != null
        ? <String>[]
        : [
            for (final kind in switch (item.type) {
              'regions' => ['dimensions'],
              'biomes' => ['regions'],
              'objects' || 'procedural' => ['biomes', 'regions'],
              'spawners' ||
              'structures' ||
              'caves' => ['dimensions', 'regions', 'biomes'],
              _ => <String>[],
            })
              for (final String file in index.targets(kind))
                if (item.type != 'biomes' && item.type != 'caves' || !hasLand(target, file)) file,
          ];
    void show() => panel(item.name, (w, h) {
      String error = '';
      Map<String, String> paths = {};
      if (usable) {
        try {
          paths = item.destinations(target, name, folder: folder);
          for (final field in parameters) {
            field.parse(inputs[field.id]!);
          }
        } on FormatException catch (e) {
          error = e.message;
        }
      }
      final entries = paths.entries.toList();
      return scroll(
        stack([
          label(item.index.names.of(item.root).what, muted: true),
          if (preview != null)
            picture(preview, alt: item.name, height: 152, fillWidth: true),
          if (!usable) hint('Open a project to add this component.'),
          if (usable) ...[
            TextInput(
              label: 'Name',
              value: name,
              onChanged: (String text) => setPanel(() => name = text),
            ),
            if (owners.isNotEmpty)
              choiceRow('placement', owner, Choices.of(<Choice>[const Choice(skip), ...fileChoices(owners).items]), (s) {
                owner = s;
                show();
              }, title: item.type == 'biomes' ? 'Add to region' : 'Place in'),
            if (item.type == 'biomes' && owner != skip)
              bar([
                label('Biome role', muted: true),
                for (final r in BiomeRole.values)
                  tool(
                    r.label,
                    () => setPanel(() => role = r),
                    active: r == role,
                  ),
              ]),
            if (parameters.isNotEmpty) group('Starting parameters'),
            for (final f in parameters)
              if (f.value is bool)
                _switch(
                  label: f.label,
                  value: inputs[f.id] == 'true',
                  onChanged: (v) => setPanel(() => inputs[f.id] = v.toString()),
                )
              else if (f.schema['enum'] is List &&
                  (f.schema['enum'] as List).isNotEmpty)
                enumRow(
                  'Parameter ${f.label}',
                  inputs[f.id]!,
                  List<String>.from(f.schema['enum']),
                  (s) {
                    inputs[f.id] = s;
                    show();
                  },
                  title: f.label,
                )
              else
                TextInput(
                  label: f.label,
                  value: inputs[f.id]!,
                  onChanged: (v) => setPanel(() => inputs[f.id] = v),
                ),
            if (error.isNotEmpty) Text(error, color: TextColor.error),
            if (entries.isNotEmpty) ...[
              group(counted(paths.length, 'file')),
              ListView.builder(
                itemCount: entries.length,
                itemExtent: 28,
                height: math.min(140, entries.length * 28.0),
                itemBuilder: (_, i) {
                  final e = entries[i];
                  final PackName copied = item.index.names.of(e.key);
                  return rowItem(
                    '${copied.what} ${copied.full}',
                    null,
                    text: e.key == item.root ? name : copied.full,
                    leading: art(copied.kind.icon),
                    trailing: label(copied.what, size: 11, muted: true),
                  );
                },
              ),
            ],
          ],
          bar([
            if (usable)
              action(
                project ? 'Create from template' : 'Add to project',
                error.isNotEmpty || busy || name.trim().isEmpty
                    ? null
                    : () {
                        try {
                          final copy = item.instantiate(target, name, inputs, folder: folder);
                          final file = paths[item.root]!;
                          final next = owner == skip
                              ? copy
                              : copy.attach(owner, file, role: role);
                          closePanel();
                          if (project) {
                            unawaited(run(() => openPack(next)));
                          } else if (linked != null) {
                            linked(next, referenceKey(type!, file));
                          } else {
                            change(() => history!.edit(next));
                            openResource(file);
                          }
                        } catch (e) {
                          setState(() => message = problemText(e));
                        }
                      },
                primary: true,
              ),
            action(
              'Export template ZIP',
              busy
                  ? null
                  : () => run(() async {
                      await host.save(
                        '${slug(item.name)}-template.zip',
                        await host.writeArchive(item.archive),
                      );
                    }),
            ),
            if (organize != null) action('Organize', organize),
            action('Back', back),
          ]),
        ]),
        h,
        id: 'use-${item.root}',
      );
    });
    show();
  }
}
