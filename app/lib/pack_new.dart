part of 'studio.dart';

typedef _LinkFile = void Function(Pack next, String key);

/// What a new file starts with. [files] are the contents by path when it goes to the given
/// path, with the files it brings. Noises, recipes and buildings open on their Design tab.
typedef _Start = ({Map<String, Object> Function(String file) files, bool design});

/// New files, and what can be done with a file as a whole. People choose what it is and type
/// a name; the key follows from both.
extension _PackNew on _Studio {
  /// The types that a new thing of [kind] can have.
  List<String> typesOf(PackKind kind) => switch (kind) {
    PackKind.trees => const <String>['procedural', 'objects'],
    PackKind.plants => const <String>['objects'],
    PackKind.images => const <String>['image-maps', 'images'],
    PackKind.shared => widget.schemas.snippets.keys.toList()
      ..sort((String a, String b) => typeTitle(a).compareTo(typeTitle(b))),
    PackKind.castles || PackKind.dungeons || PackKind.towns => const <String>['structures'],
    PackKind.water || PackKind.parts || PackKind.doors || PackKind.other => const <String>[],
    _ => <String>[
      for (final String type in <String>[...widget.schemas.types, 'objects'])
        if (PackKind.ofType(type) == kind) type,
    ],
  };

  /// Asks what the new thing is, unless its [kind] is known.
  void newThing([PackKind? kind]) {
    if (kind != null) return newResource(kind: kind);
    final List<PackKind> kinds = PackKind.values.where((PackKind kind) => typesOf(kind).isNotEmpty).toList();
    panel('New resource', (double w, double h) => scroll(
      stack(<Widget>[
        for (final String name in <String>{for (final PackKind kind in kinds) kind.group})
          stack(<Widget>[
            group(name),
            bar(<Widget>[
              for (final PackKind kind in kinds)
                if (kind.group == name)
                  _Press(
                    capital(kind.noun),
                    () => newResource(kind: kind),
                    outlined: true,
                    height: 34,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      spacing: 7,
                      children: <Widget>[art(kind.icon), label(capital(kind.noun))],
                    ),
                  ),
            ]),
          ], gap: 4),
      ], gap: 8),
      h,
    ));
  }

  /// Makes a file of [type], or of one of the types of [kind]. With [linked] it goes to
  /// whatever wanted it instead of opening.
  void newResource({
    PackKind? kind,
    String? type,
    Json? initial,
    bool recipes = true,
    String name = '',
    _LinkFile? linked,
  }) {
    final PackKind? wanted = kind;
    if (wanted == null && type == null) return newThing();
    if (linked == null && (type == 'objects' && !recipes || wanted != null && typesOf(wanted).join() == 'objects')) {
      return importObjects();
    }
    final List<String> types = wanted != null
        ? typesOf(wanted)
        : type == 'objects' && recipes ? const <String>['objects', 'procedural'] : <String>[type!];
    String folder = types.contains(type) ? type! : types.first, start = '';
    if (types.contains('structures') && assets.assemblies == null) run(assets.assembled);
    PackKind kindNow() => wanted ?? PackKind.ofType(folder);
    panel('New ${wanted?.noun ?? typeNoun(type!)}', (double w, double h) {
      final bool file = extensionFor(folder) != 'json', builds = linked == null && folder == 'objects';
      final Map<String, _Start> starts = file ? const <String, _Start>{} : _starts(kindNow(), folder, initial, every: wanted == null);
      final _Start? chosen = starts[start] ?? starts.values.firstOrNull;
      final Map<String, String> branch = initial == null && start != _required ? _missingBranch(folder) : const <String, String>{};
      final bool ready = (builds || name.trim().isNotEmpty) && !busy;

      void add(Map<String, Object> Function(String file) make) {
        String unused(String name) => freeFile(index.paths, folder, name, tree: wanted == PackKind.trees);
        String dest = unused(name);
        Map<String, Object> files = make(dest);
        for (int n = 2; files.keys.any(pack.files.containsKey); n++) {
          dest = unused('$name $n');
          files = make(dest);
        }
        final Pack next = _withBranch(_written(pack, files, dest, name.trim()), branch);
        closePanel();
        if (linked != null) return linked(next, referenceKey(type ?? folder, dest));
        change(() => history!.edit(next));
        openResource(dest, section: file || (chosen?.design ?? false) ? 'Design' : 'Settings');
      }

      void create() {
        if (!ready) return;
        if (builds) return importObjects(folder: wanted == PackKind.trees ? 'trees' : null);
        if (!file) return add(chosen!.files);
        run(() async {
          final ObjectBuild? build = folder == 'objects' ? await pickObject() : null;
          final Uint8List? data = folder == 'objects' ? build?.object : await host.pick(extensionFor(folder));
          if (data == null) return;
          add((String file) => <String, Object>{file: data});
          if (build != null) tellUnknown(build);
        });
      }

      return stack(<Widget>[
        if (types.length > 4)
          choiceField(
            'type',
            'Setting',
            typeTitle(folder),
            () => pickChoice(
              'Shared settings',
              folder,
              Choices.of(<Choice>[for (final String each in types) Choice(each, '', null, typeTitle(each))]),
              (String each) => newResource(kind: wanted, type: each, name: name, initial: initial, linked: linked),
            ),
          )
        else if (types.length > 1)
          bar(<Widget>[
            for (final String each in types)
              tool(capital(typeNoun(each)), () => setPanel(() => folder = each), active: each == folder, tab: true),
          ], gap: 2),
        if (!builds)
          TextInput(
            label: 'Name',
            value: name,
            autofocus: true,
            size: ComponentSize.sm,
            onChanged: (String text) => setPanel(() => name = text),
            onSubmitted: (_) => create(),
          ),
        if (starts.length > 1)
          choiceField(
            'start',
            'Start with',
            starts.containsKey(start) ? start : starts.keys.first,
            () {
              final Widget Function(double, double)? back = dialog;
              final String title = dialogName;
              pickChoice(
                'Start with',
                starts.containsKey(start) ? start : starts.keys.first,
                Choices.values(starts.keys),
                (String choice) {
                  start = choice;
                  panel(title, back!, fits: true);
                },
              );
            },
          ),
        for (final MapEntry<String, String> entry in branch.entries)
          hint('Also creates the ${typeNoun(entry.key)} ${words(entry.value)}'),
        bar(<Widget>[
          action(builds ? 'Import objects' : file ? importName(folder) : 'Create', ready ? create : null, primary: true),
          if (linked == null && folder == 'spawners') action('Spawn templates', newPopulation),
          action('My templates', () => templateLibrary(type: type, linked: linked)),
          action('Cancel', closePanel, quiet: true),
        ]),
      ]);
    }, fits: true);
  }

  /// Makes the missing [file], so that everything that refers to it works again.
  void restoreFile(String file) => run(() async {
    final String type = Schemas.forPath(file);
    final ObjectBuild? build = type == 'objects' ? await pickObject() : null;
    final Object? data = extensionFor(type) == 'json'
        ? _starts(nameOf(file).kind, type, null, every: true).values.first.files(file)[file]
        : type == 'objects' ? build?.object : await host.pick(extensionFor(type));
    if (data == null) return;
    closePanel();
    change(() => history!.edit(_withBranch(_written(pack, <String, Object>{file: data}, file, nameOf(file).title), _missingBranch(type))));
    openResource(file);
    if (build != null) tellUnknown(build);
  });

  /// [into] with [files], of which [main] gets [name] where files of its type keep one.
  Pack _written(Pack into, Map<String, Object> files, String main, String name) => into.edit(<String, Uint8List?>{
    for (final MapEntry<String, Object> file in files.entries)
      file.key: switch (file.value) {
        final Uint8List data => data,
        final Json document when file.key == main => encodeDocument(_titled(document, Schemas.forPath(main), name)),
        final Object document => encodeDocument(document),
      },
  });

  /// [next] with defaults for the [branch] of files that starter settings refer to.
  Pack _withBranch(Pack next, Map<String, String> branch) {
    Pack grown = next;
    for (final MapEntry<String, String> entry in branch.entries) {
      grown = grown.write('${entry.key}/${entry.value}.json', _titled(starter(entry.key), entry.key, words(entry.value)));
    }
    return grown;
  }

  static const String _required = 'Required fields only';

  /// What a new file of [type] can start with, the usual first.
  Map<String, _Start> _starts(PackKind kind, String type, Json? initial, {required bool every}) {
    final bool drawn = kind == PackKind.terrain || kind == PackKind.noise || type == 'procedural';
    _Start plain(Object Function() make) => (files: (String file) => <String, Object>{file: make()}, design: drawn);
    bool planned(String plan) => every || (PackKind.plans[plan] ?? PackKind.structures) == kind;
    return <String, _Start>{
      if (initial != null)
        type.startsWith('snippet/') ? 'Current settings' : 'Template': plain(() => Schemas.copy(initial) as Json)
      else ...<String, _Start>{
        if (type == 'structures') ...<String, _Start>{
          for (final String plan in layoutKinds(widget.schemas))
            if (planned(plan)) words(plan): (files: (String file) => <String, Object>{file: layoutStructure(plan)}, design: true),
          for (final MapEntry<String, String> template in layoutTemplates.entries)
            if (planned(template.value) && (template.value != 'assembly' || assets.assemblies != null))
              template.key: (files: (String file) => layoutTemplate(template.key, loadKey(file), assets.assemblies), design: true),
        },
        if (type == 'procedural')
          for (final String template in <String>[...recipeTemplates, ...buildingTemplates])
            if (every || (recipeTemplate(template)['rootRole'] != null) == (kind == PackKind.trees))
              template: plain(() => recipeTemplate(template)),
        if (type != 'procedural' && type != 'structures') 'Starter settings': plain(() => starter(type)),
        if (type == 'caves')
          for (final MapEntry<String, Json> template in caveTemplates.entries)
            template.key: plain(() => Schemas.copy(template.value) as Json),
        if (type == 'expressions')
          for (final MapEntry<String, String> template in expressionTemplates.entries)
            template.key: plain(() => <String, dynamic>{'expression': template.value}),
      },
      // Who comes with a template has chosen already.
      if (type != 'structures' && (initial == null || type.startsWith('snippet/')))
        _required: plain(() {
          final Object fields = widget.schemas.initial(widget.schemas.root(type), reference: index.firstKey)!;
          return type == 'procedural' ? <String, dynamic>{...fields as Json, 'parts': <dynamic>[]} : fields;
        }),
    };
  }

  /// [document] with [name], where files of [type] keep one.
  Json _titled(Json document, String type, String name) => switch (nameSettings[type]) {
    final String setting => <String, dynamic>{setting: name, ...document, setting: name},
    null => document,
  };

  /// The files that a new one of [type] needs and that the pack has none of. Its starter
  /// settings refer to the first there is.
  Map<String, String> _missingBranch(String type) {
    final Map<String, String> files = <String, String>{};
    String owner = type;
    for (final (String parent, String child, String key) in const <(String, String, String)>[
      ('dimensions', 'regions', 'starter'),
      ('regions', 'biomes', 'starter'),
      ('biomes', 'generators', 'terrain'),
    ]) {
      if (parent != owner || index.firstKey(child) != null) continue;
      files[child] = key;
      owner = child;
    }
    return files;
  }

  /// A new file of [type] that generates something at once.
  Json starter(String type) {
    final Pack sample =
        (Creation(Foundation.overworld)
              ..name = 'Starter'
              ..key = 'sample'
              ..caves = true
              ..trees = true
              ..spawns = true)
            .build();
    return switch (type) {
      'dimensions' => <String, dynamic>{
        'version': IrisDimension.version,
        'fluidHeight': IrisDimension.fluidHeight,
        'mode': IrisDimension.mode,
        'dimensionHeight': IrisDimension.dimensionHeight,
        'logicalHeight': 384,
        'regions': <dynamic>[index.firstKey('regions') ?? 'starter'],
      },
      'regions' => <String, dynamic>{
        'landBiomes': <dynamic>[index.firstKey('biomes') ?? 'starter'],
      },
      'biomes' => <String, dynamic>{
        for (final String key in const <String>['derivative', 'vanillaDerivative', 'layers']) key: sample.read('biomes/starter.json')[key],
        'generators': <dynamic>[
          <String, dynamic>{'generator': index.firstKey('generators') ?? 'terrain', 'min': 3, 'max': 32},
        ],
      },
      'generators' => sample.read('generators/terrain.json'),
      'caves' => sample.read('caves/halls.json'),
      'blocks' => <String, dynamic>{'block': 'minecraft:stone'},
      'entities' => <String, dynamic>{'type': 'minecraft:zombie', 'surface': 'LAND'},
      'loot' => sample.read('loot/drops.json'),
      'expressions' => <String, dynamic>{'expression': '0'},
      'image-maps' => <String, dynamic>{'source': index.firstKey('images') ?? ''},
      'spawners' => <String, dynamic>{'group': 'NORMAL', 'maxEntitiesPerChunk': 3},
      _ => widget.schemas.initial(widget.schemas.root(type), reference: index.firstKey)! as Json,
    };
  }

  void manageResource() {
    final String source = path, type = fileType;
    final PackName called = nameOf(source);
    String name = called.title;
    bool deleting = false;
    final List<Link> links = index.usedBy[source] ?? const <Link>[];
    panel(called.what, (double w, double h) {
      final bool changed = name.trim().isNotEmpty && name.trim() != called.title;
      void rename() {
        if (!changed) return;
        final (Pack next, String dest) = index.renameTo(source, name);
        closePanel();
        change(() => history!.edit(next));
        openResource(dest, remember: false);
      }

      return scroll(
        stack(<Widget>[
          Row(spacing: 10, children: <Widget>[
            filePicture(source, 44),
            Expanded(child: nameLabel(source, bold: true, size: 14)),
          ]),
          if (!deleting) ...<Widget>[
            TextInput(
              label: 'Name',
              value: name,
              size: ComponentSize.sm,
              onChanged: (String text) => setPanel(() => name = text),
              onSubmitted: (_) => rename(),
            ),
            bar(<Widget>[
              action('Rename', changed ? rename : null, primary: true),
              action('Duplicate', () => duplicateResource(source)),
              if (type != doorType && (widget.schemas.root(type).isNotEmpty || type == 'images' || type == 'objects'))
                action('Save as template', () => saveTemplate(source)),
              action('Save file', () => run(() async {
                await host.save(source.split('/').last, pack.files[source]!);
              })),
              if (source != pack.dimension) action('Delete', () => setPanel(() => deleting = true)),
              if (type == 'dimensions' && source != pack.dimension)
                action('Use for preview', () {
                  closePanel();
                  change(() => history!.edit(Pack(loadKey(source), pack.files)));
                  showLayer('BIOME');
                }),
            ]),
          ] else ...<Widget>[
            heading('Delete from the draft?'),
            if (type != doorType && links.isNotEmpty) hint('This will leave ${counted(links.length, 'broken reference')}.'),
            bar(<Widget>[
              action('Delete ${called.kind.noun}', () {
                closePanel();
                change(() => history!.edit(without(pack, source)));
                openResource(pack.dimension, remember: false);
              }),
              action('Cancel', () => setPanel(() => deleting = false)),
            ]),
          ],
          if (links.isNotEmpty) group('Used by'),
          for (final Link link in links) linkRow(link),
        ]),
        h,
      );
    });
  }

  void duplicateResource(String source) {
    final PackName called = nameOf(source);
    String name = '${called.title} copy';
    panel('Duplicate ${called.kind.noun}', (double w, double h) {
      void copy() {
        if (name.trim().isEmpty) return;
        final (Pack next, String dest) = index.copyTo(source, name);
        closePanel();
        change(() => history!.edit(next));
        openResource(dest);
      }

      return stack(<Widget>[
        TextInput(
          label: 'Name',
          value: name,
          autofocus: true,
          size: ComponentSize.sm,
          onChanged: (String text) => setPanel(() => name = text),
          onSubmitted: (_) => copy(),
        ),
        bar(<Widget>[
          action('Duplicate', name.trim().isEmpty ? null : copy, primary: true),
          action('Cancel', closePanel, quiet: true),
        ]),
      ]);
    }, fits: true);
  }
}
