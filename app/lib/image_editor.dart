part of 'studio.dart';

Widget drawImage(State<Studio> studio, double w, double h) => (studio as _Studio).imageDesign(w, h);

class _ImageState {
  String file = '',
      section = 'Map',
      dimension = '',
      binding = '',
      issue = '',
      readout = '';
  PngSource? source;
  ImagePreview? preview;
  NoiseGrid? sample;
  NoiseRequest? sampleGrid;
  Pixels? sampleImage;
  void clearSample() {
    sample = null;
    sampleGrid = null;
    sampleImage = null;
  }

  ImageField? field;
  Object? cached, rendered;
  int? chosen;
  String channel = 'SURFACE_BLOCK';
  bool chunks = false, regions = false, border = true;
  double zoom = 1, x = 0, z = 0;
  void reset() {
    zoom = 1;
    x = z = 0;
    readout = '';
  }

  void load(
    Pack pack,
    String path,
    Json? doc,
    MapBindings bindings,
    Json? current,
  ) {
    if (file != path) {
      reset();
      chosen = null;
      section = 'Map';
      file = path;
    }
    final png = doc == null ? path : 'images/${doc["source"]}.png';
    final bytes = pack.files[png];
    final key = (path, pack.files[path], bytes);
    if (key != cached) {
      issue = '';
      cached = key;
      field = null;
      readout = '';
      if (source?.bytes != bytes) source = null;
      try {
        if (bytes == null) {
          throw FormatException('Choose a source PNG. Missing $png.');
        }
        source ??= ImageField.decoded(bytes);
        if (doc != null) field = ImageField.load(pack, loadKey(path), source);
      } on FormatException catch (e) {
        issue = e.message;
      }
    }
    final state = (
      cached,
      pack,
      dimension,
      binding,
      chunks,
      regions,
      border,
      zoom,
      x,
      z,
    );
    if (state != rendered) {
      clearSample();
      rendered = state;
      preview = null;
      if (field != null) {
        issue = '';
        try {
          final boundary = bindings.dimension['worldBoundary'];
          preview = ImagePreview(
            pack,
            field!,
            bindings,
            current,
            zoom: zoom,
            offsetX: x,
            offsetZ: z,
            grid: chunks,
            regions: regions,
            boundary: border && boundary is Json ? boundary : null,
          );
        } on FormatException catch (e) {
          issue = e.message;
        }
      }
    }
  }
}

extension _ImageEditor on _Studio {
  void imageFromNoise() {
    final source = noiseUI.grid!;
    final bytes = grayscaleMap(source);
    createImageMap(
      PngSource(bytes),
      null,
      span: noiseUI.span,
      centerX: noiseUI.x,
      centerZ: noiseUI.z,
    );
  }

  void createImageMap(
    PngSource source,
    String? raw, {
    double? span,
    int centerX = 0,
    int centerZ = 0,
  }) {
    var name = raw == null ? '' : nameOf(raw).title;
    var type = source.types.first;
    final base = WorldHeight.read(pack.read(pack.dimension), pack);
    panel('Create image map', (w, h) {
      final bool valid = name.trim().isNotEmpty;
      return scroll(
        stack([
          TextInput(
            label: 'Name',
            value: name,
            autofocus: true,
            onChanged: (s) => setState(() => name = s),
          ),
          group('Interpretation'),
          bar([
            for (final s in source.types)
              tool(s, () => setState(() => type = s), active: type == s),
          ]),
          hint(
            '${source.width} × ${source.height} · ${source.depth}-bit ${source.layout}',
          ),
          bar([
            action(
              'Create map',
              !valid
                  ? null
                  : () {
                      final String key = freeKey(
                        'image-maps',
                        name,
                        (String key) => raw == null && pack.files.containsKey('images/$key.png'),
                      );
                      final String image = raw ?? 'images/$key.png', dest = 'image-maps/$key.json';
                      final doc = <String, dynamic>{
                        'source': loadKey(image),
                        'type': type,
                        'outOfBounds': 'CLAMP',
                        'sourceOrigin': {
                          'x': source.width ~/ 2,
                          'z': source.height ~/ 2,
                        },
                        'origin': {'x': centerX, 'z': centerZ},
                        if (span != null) 'blocksPerPixel': span / source.width,
                        'sampling': type == 'COLOR_MAP' || type == 'BINARY_MASK'
                            ? 'NEAREST'
                            : 'BILINEAR',
                        if (type.endsWith('_HEIGHT')) ...{
                          'minimumHeight': base.floor,
                          'maximumHeight': base.ceiling - 1,
                        },
                        if (type == 'COLOR_MAP') 'colors': <String, dynamic>{},
                      };
                      closePanel();
                      final data = raw == null
                          ? pack.write(image, source.bytes)
                          : pack;
                      change(() => history!.edit(data.write(dest, doc)));
                      openResource(dest, section: 'Design');
                    },
              primary: true,
            ),
            tool('Cancel', closePanel),
          ]),
        ]),
        h,
      );
    });
  }

  void replaceImage(String image) => run(() async {
    final bytes = await host.pick('png');
    if (bytes == null) return;
    final src = PngSource(bytes);
    panel(
      'Replace image',
      (w, h) => scroll(
        stack([
          heading(nameOf(image).title),
          picture(
            PngImage(bytes),
            alt: 'Replacement pixels',
            height: math.min(310.0, h * .55),
            fillWidth: true,
          ),
          hint(
            '${src.width} × ${src.height}   ${src.depth}-bit ${src.layout}   ·   ${counted(index.usedBy[image]?.length ?? 0, 'linked map')}',
          ),
          bar([
            action('Replace in draft', () {
              closePanel();
              change(() => history!.edit(pack.write(image, bytes)));
            }, primary: true),
            tool('Cancel', closePanel),
          ]),
        ]),
        h,
      ),
    );
  });

  Widget imageSettings(Json doc) {
    final ui = imageUI, source = ui.source;
    final type = '${doc['type'] ?? IrisImageMap.type}';
    final exact = type == 'COLOR_MAP' || type == 'BINARY_MASK';
    final _Fields root = _Fields(this, doc);
    void update(String field, dynamic v) => mutate((d) => d[field] = v);
    return stack([
      rowItem(
        'Choose PNG',
        () => selectAsset(
          'Choose image',
          index.byType['images'] ?? [],
          'images/${doc["source"]}.png',
          (file) => update('source', loadKey(file)),
        ),
        text: doc['source'] is String ? nameOf('images/${doc['source']}.png').full : 'Choose image',
        leading: art('image-maps'),
        trailing: ArcaneIcon.chevronDown(size: IconSize.xs),
      ),
      choiceRow(
        'map type',
        type,
        Choices.of(<Choice>[
          for (final Choice choice in root.choicesAt('type')!.items)
            if (source?.types.contains(choice.key) ?? true) choice,
        ]),
        (next) => mutate((d) {
          d['type'] = next;
          if (next == 'BINARY_MASK' || next == 'COLOR_MAP') {
            d['sampling'] = 'NEAREST';
          }
          if (next == 'ALPHA_MASK') d['alpha'] = 'IGNORE';
          if (next == 'COLOR_MAP') d['smoothingRadius'] = 0;
        }),
      ),
      choiceRow(
        'sampling',
        '${doc['sampling'] ?? IrisImageMap.sampling}',
        Choices.of(<Choice>[
          for (final Choice choice in root.choicesAt('sampling')!.items)
            if (!exact || choice.key == 'NEAREST') choice,
        ]),
        (s) => update('sampling', s),
      ),
      root.options('outOfBounds', IrisImageMap.outOfBounds),
      if (type != 'ALPHA_MASK') root.options('alpha', IrisImageMap.alpha),
      if (type == 'COLOR_MAP') ...[
        group('Color matching'),
        root.number('colorTolerance', IrisImageMap.colorTolerance, width: 130),
        root.options('unknownColor', IrisImageMap.unknownColor),
        rowItem(
          'Fallback target',
          () => imageTarget(null),
          text: 'Fallback target',
          trailing: label('${doc['fallbackTarget'] ?? 'Choose'}', size: 11),
        ),
        bar([
          action('Map colors', () => setState(() => ui.section = 'Legend')),
        ]),
      ] else ...[
        if (type.endsWith('_HEIGHT')) ...[
          group('Height'),
          root.number('minimumHeight', IrisImageMap.minimumHeight, width: 130),
          root.number('maximumHeight', IrisImageMap.maximumHeight, width: 130),
          root.number('verticalOffset', IrisImageMap.verticalOffset, width: 130),
          root.toggle('clamp', IrisImageMap.clamp),
        ],
        if (type == 'BINARY_MASK') ...[
          group('Threshold'),
          root.number('threshold', IrisImageMap.threshold, width: 130),
          root.number('falloff', IrisImageMap.falloff, width: 130),
        ],
        root.toggle('inverted', IrisImageMap.inverted),
        root.number('curveExponent', IrisImageMap.curveExponent, width: 130),
        root.number('smoothingRadius', IrisImageMap.smoothingRadius, width: 130),
        root.number('fallbackValue', IrisImageMap.fallbackValue, width: 130),
      ],
    ], gap: 7);
  }

  Widget coordinateSettings(Json doc) {
    final ui = imageUI, source = ui.source;
    return stack([
      heading('World placement'),
      inspectorField(
        'Blocks per pixel',
        doc['blocksPerPixel'] ?? plain(IrisImageMap.blocksPerPixel),
        (n) => mutate((d) => d['blocksPerPixel'] = n),
        min: IrisImageMap.blocksPerPixelRange.min,
        decimal: true,
      ),
      _Fields(this, doc).options('rotation', IrisImageMap.rotation),
      for (final (String k, bool fallback) in const [
        ('mirrorX', IrisImageMap.mirrorX),
        ('mirrorZ', IrisImageMap.mirrorZ),
      ])
        _switch(
          label: words(k),
          value: flagOr(doc[k], fallback),
          onChanged: (v) => mutate((d) => d[k] = v),
        ),
      for (final pair in ['origin', 'sourceOrigin']) ...[
        group(pair == 'origin' ? 'World origin' : 'Source pixel'),
        for (final (String key, double fallback) in const [
          ('x', IrisImageMapOrigin.x),
          ('z', IrisImageMapOrigin.z),
        ])
          inspectorField(
            '$pair $key',
            objectOrEmpty(doc[pair])[key] ?? plain(fallback),
            (v) => mutate((d) {
              final origin = d.putIfAbsent(pair, () => <String, dynamic>{});
              origin[key] = v;
            }),
            decimal: true,
            title: key.toUpperCase(),
            width: 45,
          ),
      ],
      if (source != null)
        bar([
          action(
            'Center source',
            () => mutate(
              (d) => d['sourceOrigin'] = {
                'x': source.width ~/ 2,
                'z': source.height ~/ 2,
              },
            ),
          ),
        ]),
    ], gap: 6);
  }

  void imageTarget(int? colour) {
    final ui = imageUI;
    void done(String key) => mutate((d) {
      if (colour == null) {
        d['fallbackTarget'] = key;
        return;
      }
      final colors = d.putIfAbsent('colors', () => <String, dynamic>{}) as Json;
      colors.removeWhere((k, v) => k.toUpperCase() == rgbKey(colour));
      colors[rgbKey(colour)] = key;
    });
    if (ui.channel == 'SURFACE_BLOCK') {
      browse(done);
    } else {
      final type = ui.channel == 'REGION' ? 'regions' : 'biomes';
      selectAsset(
        'Choose $type',
        index.byType[type] ?? [],
        '',
        (s) => done(loadKey(s)),
      );
    }
  }

  Widget legendSettings() {
    final ui = imageUI, src = ui.source!, model = ui.field!;
    final colors = <int>{
      ?ui.chosen,
      ...model.legend.keys,
      ...src.colours.keys,
    }.toList();
    final selected = ui.chosen;
    return stack([
      enumRow(
        'legend targets',
        ui.channel,
        colorApplications,
        (s) => setState(() => ui.channel = s),
      ),
      if (selected != null)
        bar([
          swatch(selected, 26),
          label(rgbKey(selected), mono: true),
          action('Assign target', () => imageTarget(selected)),
        ]),
      bar([
        action(
          'Add color',
          () => pickColor('Legend color', '#548D42', (s) {
            setState(() => ui.chosen = colorCode(s));
            imageTarget(ui.chosen);
          }),
        ),
      ]),
      if (colors.length > 64 || src.omitted > 0)
        hint('First 64 colors'),
      for (final rgb in colors.take(64))
        Row(
          spacing: 4,
          children: [
            Expanded(
              child: _Press(
                'Assign ${rgbKey(rgb)}',
                () => imageTarget(rgb),
                height: 46,
                fill: true,
                active: rgb == selected,
                child: Row(
                  spacing: 8,
                  children: [
                    swatch(rgb, 27),
                    Expanded(
                      child: stack([
                        label(
                          '${rgbKey(rgb)}   ·   ${src.colours[rgb] ?? 0} px',
                          size: 12,
                        ),
                        label(
                          model.match(rgb) ?? 'Choose target',
                          size: 12,
                          color: paint.link,
                        ),
                      ], gap: 2),
                    ),
                    if (ui.channel == 'SURFACE_BLOCK' &&
                        (model.match(rgb) ?? '').startsWith('minecraft:'))
                      blockIcon(model.match(rgb)!, 30),
                  ],
                ),
              ),
            ),
            if (model.legend.containsKey(rgb))
              tool(
                'Remove ${rgbKey(rgb)}',
                () => mutate(
                  (d) => (d['colors'] as Json).removeWhere(
                    (key, v) => key.toUpperCase() == rgbKey(rgb),
                  ),
                ),
                icon: ArcaneIcon.x,
              ),
          ],
        ),
    ], gap: 5);
  }

  void addBinding(Json doc, MapBindings model) {
    final ui = imageUI;
    final applications = imageApplications(
      '${doc["type"] ?? IrisImageMap.type}',
    );
    var name = loadKey(path).replaceAll('/', '-');
    var app = applications.contains(ui.channel)
        ? ui.channel
        : applications.first;
    panel('Bind to dimension', (w, h) {
      final duplicate = model.binding(name) != null;
      final occupied =
          !repeatedApplications.contains(app) &&
          model.items.any((e) => e['application'] == app);
      return scroll(
        stack([
          heading(nameOf(ui.dimension).title),
          TextInput(
            label: 'Name',
            value: name,
            onChanged: (v) => setState(() => name = v),
          ),
          bar([
            for (final item in applications)
              tool(item, () => setState(() => app = item), active: app == item),
          ]),
          if (duplicate)
            hint('${nameOf(ui.dimension).title} has a binding with this name.'),
          if (occupied) hint('This dimension already has a $app binding.'),
          bar([
            action(
              'Add binding',
              name.trim().isEmpty || occupied || duplicate
                  ? null
                  : () {
                      closePanel();
                      mutate((d) {
                        MapBindings(d).add(name, loadKey(path), app);
                        ui.binding = name;
                        if (colorApplications.contains(app)) {
                          ui.channel = app;
                        }
                      }, resource: ui.dimension);
                    },
              primary: true,
            ),
            tool('Cancel', closePanel),
          ]),
        ]),
        h,
      );
    });
  }

  Widget bindingControls(Json doc, MapBindings model, Json? current) {
    final ui = imageUI;
    final name = ui.binding;
    final refs = current?['masks'];
    void edit(void Function(MapBindings) work) =>
        mutate((d) => work(MapBindings(d)), resource: ui.dimension);
    void masks(void Function(List) work) => edit((m) {
      final owner = m.binding(name)!;
      final list = owner['masks'] as List;
      work(list);
      if (list.isEmpty) owner.remove('masks');
    });
    void layer(int i, String field, dynamic v) =>
        masks((items) => items[i][field] = v);
    return stack([
      rowItem(
        'Choose dimension',
        () => selectAsset(
          'Choose dimension',
          index.byType['dimensions'] ?? [],
          ui.dimension,
          (v) => setState(() => ui.dimension = v),
        ),
        text: nameOf(ui.dimension).title,
        leading: fileIcon(ui.dimension),
        trailing: ArcaneIcon.chevronDown(size: IconSize.xs),
      ),
      bar([
        action(
          'Bind to dimension',
          () => addBinding(doc, model),
          primary: true,
        ),
      ]),
      if (model.items.isNotEmpty) group('Bindings of ${nameOf(ui.dimension).title}'),
      for (final entry in model.items)
        rowItem(
          'Binding ${entry["key"]}',
          () {
            final target = 'image-maps/${entry["map"]}.json';
            setState(() => ui.binding = '${entry['key']}');
            if (target != path && pack.files.containsKey(target)) {
              openResource(target, section: 'Design');
            }
          },
          text: '${entry["key"]}',
          active: entry == current,
          trailing: label(
            '${entry["application"] ?? IrisImageMapBinding.application}',
            muted: true,
            size: 11,
          ),
        ),
      if (current != null) ...[
        rule(),
        inspectorField(
          'Binding name',
          name,
          (v) => edit((m) {
            m.rename(name, v);
            ui.binding = v;
          }),
        ),
        bar([
          tool(
            'All binding settings',
            () => openResource(
              ui.dimension,
              trail: ['imageMaps', model.list.indexOf(current)],
            ),
          ),
          tool('Remove binding', () => edit((m) => m.remove(name))),
        ]),
        if (current['application'] != 'MASK') ...[
          group('Composed masks'),
          bar([
            action(
              'Add mask',
              () => pickChoice(
                'Mask binding',
                '',
                widget.schemas.values.masks(model),
                (s) => edit((m) => m.applyMask(name, s)),
              ),
            ),
          ]),
          if (!model.items.any((e) => e['application'] == 'MASK'))
            hint('No masks in ${nameOf(ui.dimension).title}'),
          if (refs is List)
            for (final (i, mask) in refs.indexed)
              if (mask is Json) ...[
                Row(
                  children: [
                    Expanded(child: label('${mask["map"]}', bold: true)),
                    tool(
                      'Move mask up',
                      i == 0
                          ? null
                          : () => masks(
                              (list) => list.insert(i - 1, list.removeAt(i)),
                            ),
                      icon: ArcaneIcon.arrowUp,
                    ),
                    tool(
                      'Move mask down',
                      i + 1 == refs.length
                          ? null
                          : () => masks(
                              (list) => list.insert(i + 1, list.removeAt(i)),
                            ),
                      icon: ArcaneIcon.arrowDown,
                    ),
                    tool(
                      'Remove mask',
                      () => masks((list) => list.removeAt(i)),
                      icon: ArcaneIcon.x,
                    ),
                  ],
                ),
                _Fields(
                  this,
                  model.dimension,
                  file: ui.dimension,
                  trail: ['imageMaps', model.list.indexOf(current), 'masks', i],
                ).options('operation', IrisImageMapMask.operation),
                _switch(
                  label: 'Invert mask',
                  value: flagOr(mask['inverted'], IrisImageMapMask.inverted),
                  onChanged: (v) => layer(i, 'inverted', v),
                ),
                for (final (String k, double fallback, ({num min, num max}) range)
                    in const [
                      (
                        'threshold',
                        IrisImageMapMask.threshold,
                        IrisImageMapMask.thresholdRange,
                      ),
                      (
                        'falloff',
                        IrisImageMapMask.falloff,
                        IrisImageMapMask.falloffRange,
                      ),
                    ])
                  inspectorField(
                    'Mask ${i + 1} $k',
                    mask[k] ?? plain(fallback),
                    (v) => layer(i, k, v),
                    title: words(k),
                    min: range.min,
                    max: range.max,
                    decimal: true,
                  ),
              ],
        ],
      ],
      for (final issue in model.errors(pack)) hint(issue),
    ], gap: 7);
  }

  Widget imageDesign(double w, double h) {
    final _ImageState ui = imageUI;
    final Json? doc = path.endsWith('.png') ? null : pack.read(path);
    final (MapBindings bindings, Json? current) = openImage(doc);
    final PngSource? source = ui.source;
    final String raw = rawImage(doc);
    final Widget panels = imageScene(
      h,
      doc,
      tools: <Widget>[
        tool(importName('images'), () => newResource(type: 'images')),
        if (pack.files.containsKey(raw)) tool('Replace image', () => replaceImage(raw)),
        if (source != null)
          action('Create image map', () => createImageMap(source, raw), primary: doc == null),
      ],
      choose: (int? color) {
        ui.chosen = color;
        if (color != null && ui.field?.categorical == true) ui.section = 'Legend';
      },
    );
    if (doc == null) return scroll(panels, h, id: 'png-$path');
    final List<String> tabs = <String>[
      'Map',
      'Position',
      if (ui.field?.categorical == true) 'Legend',
      'Bindings',
    ];
    if (!tabs.contains(ui.section)) ui.section = 'Map';
    return splitView(
      w,
      h,
      panels,
      stack([
        bar([
          for (final name in tabs)
            tool(
              name,
              () => setState(() => ui.section = name),
              active: ui.section == name,
              tab: true,
              padding: 6,
            ),
        ], gap: 2),
        switch (ui.section) {
          'Position' => coordinateSettings(doc),
          'Legend' => legendSettings(),
          'Bindings' => bindingControls(doc, bindings, current),
          _ => imageSettings(doc),
        },
      ], gap: 9),
      width: 352,
      id: 'image-$path',
    );
  }
}
