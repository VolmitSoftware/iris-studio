part of 'studio.dart';

typedef _LinkFile = void Function(Pack next, String key);

/// What a new file starts with: the contents by path when it goes to [file], with the files
/// that it brings.
typedef _Start = Map<String, Object> Function(String file);

/// New files, and what can be done with a file as a whole. People choose what it is and type
/// a name; the key follows from both.
extension _PackNew on _Studio {
  /// The types that a new thing of [kind] can have.
  List<String> typesOf(PackKind kind) => switch (kind) {
    PackKind.trees || PackKind.plants || PackKind.objects => const <String>['procedural', 'objects'],
    PackKind.images => const <String>['image-maps', 'images'],
    PackKind.shared => widget.schemas.snippets.keys.toList()
      ..sort((String a, String b) => typeTitle(a).compareTo(typeTitle(b))),
    PackKind.castles || PackKind.dungeons || PackKind.towns => const <String>['structures'],
    PackKind.water || PackKind.parts || PackKind.doors || PackKind.other => const <String>[],
    _ => <String>[
      for (final String type in widget.schemas.types)
        if (PackKind.ofType(type) == kind) type,
    ],
  };

  /// Where the objects of [kind] are. That is what makes them trees or plants.
  String folderOf(PackKind? kind) => switch (kind) {
    PackKind.trees => 'trees',
    PackKind.plants => 'plants',
    _ => '',
  };

  /// Makes a file of [type], or of one of the types of [kind]. With [linked] it goes to
  /// whatever wanted it instead of opening. A spawn group is for the land on screen.
  void newResource({
    PackKind? kind,
    String? type,
    Json? initial,
    bool recipes = true,
    String name = '',
    _LinkFile? linked,
  }) {
    final PackKind? wanted = kind;
    if (wanted == PackKind.regions && linked == null) return newRegion();
    if (wanted == PackKind.biomes && linked == null) return newBiome();
    if (wanted == PackKind.images || type == 'image-maps') return newImageMap(name: name, linked: linked);
    if (linked == null && type == 'objects' && !recipes) return importObjects();
    final List<String> types = wanted != null
        ? typesOf(wanted)
        : type == 'objects' && recipes ? const <String>['procedural', 'objects'] : <String>[type!];
    // An object of its own comes before one that a file has already.
    String folder = types.first == 'procedural' || !types.contains(type) ? types.first : type!, start = '';
    bool opened = false;
    if (types.contains('structures') && assets.assemblies == null) run(assets.assembled);
    PackKind kindNow() => wanted ?? PackKind.ofType(folder);
    Population? spawns = types.contains('spawners') && initial == null ? Population(linked == null ? _shownLand : '') : null;
    void pick(
      String title,
      String current,
      Choices choices,
      void Function(String choice) take, {
      Widget Function(Choice)? art,
      double? artHeight,
    }) {
      final Widget Function(double, double) back = dialog!;
      final String owner = dialogName;
      pickChoice(title, current, choices, (String choice) {
        take(choice);
        panel(owner, back, fits: true);
      }, art: art, artHeight: artHeight);
    }

    panel('New ${wanted?.noun ?? typeNoun(type!)}', (double w, double h) {
      final bool first = !opened;
      opened = true;
      final bool file = extensionFor(folder) != 'json', builds = linked == null && folder == 'objects';
      final Map<String, _Start> starts = file
          ? const <String, _Start>{}
          : <String, _Start>{
              ..._starts(kindNow(), folder, initial, every: wanted == null),
              if (spawns case final Population plan) ..._spawnStarts(plan),
            };
      final String begins = starts.containsKey(start) ? start : starts.keys.firstOrNull ?? '';
      final _Start? chosen = starts[begins];
      final Map<String, String> branch = initial == null && !begins.startsWith(_blank) ? _missingBranch(folder) : const <String, String>{};
      final bool ready = (builds || name.trim().isNotEmpty) && !busy;

      void add(Map<String, Object> Function(String file) make) {
        String unused(String name) => freeFile(index.paths, folder, name, folder: folderOf(wanted));
        String dest = unused(name);
        Map<String, Object> files = make(dest);
        for (int n = 2; files.keys.any(pack.files.containsKey); n++) {
          dest = unused('$name $n');
          files = make(dest);
        }
        final Pack made = _withBranch(_written(pack, files, dest, name.trim()), branch);
        closePanel();
        if (linked != null) return linked(made, referenceKey(type ?? folder, dest));
        final Population? plan = spawns?..key = loadKey(dest);
        change(() => history!.edit(plan?.place(made) ?? made));
        openResource(
          plan != null && plan.marker ? 'markers/${plan.key}.json' : dest,
          section: _PackDesign._edits(folder) ? 'Design' : 'Settings',
        );
      }

      void create() {
        if (!ready) return;
        if (builds) return importObjects(kind: wanted);
        if (!file) return add(chosen!);
        run(() async {
          final ObjectBuild? build = folder == 'objects' ? await pickObject() : null;
          final Uint8List? data = folder == 'objects' ? build?.object : await host.pick(extensionFor(folder));
          if (data == null) return;
          add((String file) => <String, Object>{file: data});
          if (build != null) tellUnknown(build);
        });
      }

      return form(h, <Widget>[
        if (types.length > 4)
          choiceField(
            'type',
            'Setting',
            typeTitle(folder),
            () => pick(
              'Shared settings',
              folder,
              Choices.of(<Choice>[for (final String each in types) Choice(each, '', null, typeTitle(each))]),
              (String each) => folder = each,
            ),
          )
        else if (types.length > 1)
          bar(<Widget>[
            for (final String each in types)
              tool(switch (each) {
                'procedural' => 'Procedural',
                'objects' => 'Import',
                _ => capital(typeNoun(each)),
              }, () => setPanel(() => folder = each), active: each == folder, tab: true),
          ], gap: 2),
        if (!builds)
          TextInput(
            label: 'Name',
            value: name,
            autofocus: first,
            size: ComponentSize.sm,
            onChanged: (String text) => setPanel(() => name = text),
            onSubmitted: (_) => create(),
          ),
        if (starts.length > 1)
          choiceField(
            'start',
            'Start with',
            begins,
            () => pick(
              'Start with',
              begins,
              folder == 'caves' ? caveStarts(starts.keys) : Choices.values(starts.keys),
              (String choice) {
                start = choice;
                if (spawns case final Population old) {
                  spawns = Population(old.owner);
                  if (PopulationPreset.titled(choice) case final PopulationPreset preset?) spawns!.preset(preset);
                }
              },
              art: folder == 'caves' ? caveStartArt : null,
              artHeight: folder == 'caves' ? 64 : null,
            ),
          ),
        if (spawns case final Population plan) ...<Widget>[
          if (linked == null && !plan.marker) _spawnPlace(plan, pick),
          if (plan.entity.isNotEmpty) ..._spawnFields(plan, pick, linked: linked != null),
        ],
        for (final MapEntry<String, String> entry in branch.entries)
          hint('Also creates the ${typeNoun(entry.key)} ${words(entry.value)}'),
      ], <Widget>[
        action(builds ? 'Import objects' : file ? importName(folder) : 'Create', ready ? create : null, primary: true),
        action(
          'My templates',
          () => templateLibrary(
            type: types.contains('objects') ? 'objects' : folder,
            folder: wanted == null ? null : folderOf(wanted),
            linked: linked,
          ),
        ),
        action('Cancel', closePanel, quiet: true),
      ]);
    }, fits: true);
  }

  /// The first start that is more than blank. A blank file would be the next thing to repair.
  _Start _fullStart(PackKind kind, String type) {
    final Map<String, _Start> starts = _starts(kind, type, null, every: true);
    // A noise design is usable from its empty canvas on.
    if (type == 'expressions') return starts[_blank]!;
    return starts[starts.keys.where((String name) => !name.startsWith(_blank)).firstOrNull] ?? starts.values.first;
  }

  /// Makes the missing [file], so that everything that refers to it works again.
  void restoreFile(String file) => run(() async {
    final String type = Schemas.forPath(file);
    final ObjectBuild? build = type == 'objects' ? await pickObject() : null;
    final Object? data = extensionFor(type) == 'json'
        ? _fullStart(nameOf(file).kind, type)(file)[file]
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

  static const String _blank = 'Blank';

  /// What a new file of [type] can start with, the usual first. What is drawn or built starts blank.
  Map<String, _Start> _starts(PackKind kind, String type, Json? initial, {required bool every}) {
    _Start plain(Object Function() make) => (String file) => <String, Object>{file: make()};
    if (initial != null) {
      return <String, _Start>{
        type.startsWith('snippet/') ? 'Current settings' : 'Template': plain(() => Schemas.copy(initial) as Json),
        if (type.startsWith('snippet/')) _blank: plain(() => _required(type)),
      };
    }
    if (type == 'procedural') {
      return <String, _Start>{
        _blank: plain(() => <String, dynamic>{..._required(type) as Json, 'parts': <dynamic>[]}),
        for (final String template in <String>[...recipeTemplates, ...buildingTemplates])
          if (every || _suits(template, kind)) template: plain(() => recipeTemplate(template)),
      };
    }
    if (type == 'structures') {
      bool planned(String plan) => every || (PackKind.plans[plan] ?? PackKind.structures) == kind;
      final List<String> plans = layoutKinds(widget.schemas).where(planned).toList();
      return <String, _Start>{
        for (final String plan in plans)
          plans.length == 1 ? _blank : '$_blank ${words(plan).toLowerCase()}':
              (String file) => <String, Object>{file: layoutStructure(plan)},
        for (final MapEntry<String, String> template in layoutTemplates.entries)
          if (planned(template.value) && (template.value != 'assembly' || assets.assemblies != null))
            template.key: (String file) => layoutTemplate(template.key, loadKey(file), assets.assemblies),
      };
    }
    return <String, _Start>{
      // Blank land would be a hole in the world. A world without a cave is whole.
      if ((kind.group == 'World' || kind.group == 'Land') && !const <String>['caves', 'expressions'].contains(type))
        'Starter settings': plain(() => starter(type)),
      // A block is one of Minecraft from the start, and Iris reads no empty expression.
      _blank: plain(() => type == 'blocks' || type == 'expressions' ? starter(type) : _required(type)),
      if (type == 'entities') 'Zombie': plain(() => starter(type)),
      if (type == 'loot') 'Sample drops': plain(() => starter(type)),
      if (type == 'caves')
        for (final MapEntry<String, Json> template in caveTemplates.entries)
          template.key: plain(() => Schemas.copy(template.value) as Json),
      if (type == 'generators')
        for (final String template in noiseTemplates.keys)
          template: plain(() {
            final Json shape = starter(type);
            NoiseGraph(shape).replace(template);
            return shape;
          }),
      if (type == 'expressions')
        for (final MapEntry<String, String> template in expressionTemplates.entries)
          template.key: plain(() => <String, dynamic>{'expression': template.value}),
    };
  }

  /// Whether the object [template] belongs on the list of [kind].
  bool _suits(String template, PackKind kind) {
    if (recipeTemplate(template)['rootRole'] != null) return kind == PackKind.trees;
    return kind == PackKind.objects || kind == PackKind.plants && plantTemplates.contains(template);
  }

  /// A file of [type] with nothing but what Iris can not do without.
  Object _required(String type) => widget.schemas.initial(widget.schemas.root(type), reference: index.firstKey)!;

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
      'blocks' => <String, dynamic>{'block': 'minecraft:stone'},
      'entities' => <String, dynamic>{'type': 'minecraft:zombie', 'surface': 'LAND'},
      'loot' => sample.read('loot/drops.json'),
      'expressions' => <String, dynamic>{'expression': '0'},
      'image-maps' => <String, dynamic>{'source': index.firstKey('images') ?? ''},
      _ => widget.schemas.initial(widget.schemas.root(type), reference: index.firstKey)! as Json,
    };
  }

  void _askName(String title, String verb, String name, void Function(String name) take) {
    String next = name;
    panel(title, (double w, double h) {
      void done() {
        if (next.trim().isEmpty) return;
        closePanel();
        take(next);
      }

      return stack(<Widget>[
        TextInput(
          label: 'Name',
          value: next,
          autofocus: true,
          size: ComponentSize.sm,
          onChanged: (String text) => setPanel(() => next = text),
          onSubmitted: (_) => done(),
        ),
        bar(<Widget>[
          action(verb, next.trim().isEmpty ? null : done, primary: true),
          action('Cancel', closePanel, quiet: true),
        ]),
      ]);
    }, fits: true);
  }

  void renameResource(String source) {
    final PackName called = nameOf(source);
    _askName('Rename ${called.kind.noun}', 'Rename', called.title, (String name) {
      if (name.trim() == called.title) return;
      final (Pack next, String dest) = index.renameTo(source, name);
      final Map<String, String> moves = index.movesTo(source, dest);
      change(() {
        history!.edit(next);
        moves.forEach(renameEditor);
      });
    });
  }

  void duplicateResource(String source) {
    final PackName called = nameOf(source);
    _askName('Duplicate ${called.kind.noun}', 'Duplicate', '${called.title} copy', (String name) {
      final (Pack next, String dest) = index.copyTo(source, name);
      change(() => history!.edit(next));
      openResource(dest);
    });
  }

  /// Everything that shows the world shows [dimension] from now on.
  void useAsWorld(String dimension) {
    change(() => history!.edit(pack.edit(const <String, Uint8List?>{}, key: loadKey(dimension))));
    showLayer('BIOME');
  }
}
