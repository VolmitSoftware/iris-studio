part of 'studio.dart';

/// What the plus of Image maps opens. A PNG and a sampled noise open it with their picture.
extension _ImageNew on _Studio {
  static const String _only = 'Image only';

  /// [source] is a picture that no file has yet and [raw] the file of one. A sampled noise is
  /// [span] blocks wide. With [linked] the map goes to whatever wanted it.
  void newImageMap({
    PngSource? source,
    String? raw,
    double? span,
    int centerX = 0,
    int centerZ = 0,
    String name = '',
    _LinkFile? linked,
  }) {
    PngSource? image = source;
    String? file = raw;
    String type = '';
    bool opened = false;
    void take(PngSource next, String? from) {
      image = next;
      file = from;
      type = next.types.first;
      if (name.trim().isEmpty && from != null) name = nameOf(from).title;
    }

    void create() {
      final PngSource? from = image;
      if (from == null || name.trim().isEmpty) return;
      final bool map = type != _only;
      final String key = freeKey(
        map ? 'image-maps' : 'images',
        name,
        (String key) => file == null && pack.files.containsKey('images/$key.png'),
      );
      final String png = file ?? 'images/$key.png', dest = map ? 'image-maps/$key.json' : png;
      Pack next = file == null ? pack.write(png, from.bytes) : pack;
      if (map) next = next.write(dest, _imageDocument(from, png, type, span: span, x: centerX, z: centerZ));
      closePanel();
      if (linked != null) return linked(next, referenceKey('image-maps', dest));
      change(() => history!.edit(next));
      openResource(dest, section: 'Design');
    }

    void show() => panel('New image map', (double w, double h) {
      final bool first = !opened;
      opened = true;
      final PngSource? shown = image;
      final List<String> images = index.byType['images'] ?? const <String>[];
      return form(h, <Widget>[
        TextInput(
          label: 'Name',
          value: name,
          autofocus: first,
          size: ComponentSize.sm,
          onChanged: (String text) => setPanel(() => name = text),
          onSubmitted: (_) => create(),
        ),
        if (images.isNotEmpty)
          choiceField(
            'image',
            'Image',
            switch (file) {
              final String used => nameOf(used).full,
              null => shown == null ? 'Choose' : 'New',
            },
            () => pickChoice('Image', file ?? '', fileChoices(images), (String chosen) {
              String problem = '';
              try {
                take(PngSource(pack.files[chosen]!), chosen);
              } on FormatException catch (e) {
                problem = e.message;
              }
              show();
              if (problem.isNotEmpty) setState(() => message = problem);
            }),
          ),
        if (shown != null) ...<Widget>[
          picture(PngImage(shown.bytes), alt: 'Source pixels', height: 170, fillWidth: true),
          hint('${shown.width} × ${shown.height}   ·   ${shown.depth}-bit ${shown.layout}'),
          group('Interpretation', flush: true),
          bar(<Widget>[
            for (final String each in <String>[...shown.types, if (file == null && linked == null) _only])
              tool(each, () => setPanel(() => type = each), active: each == type),
          ]),
        ],
      ], <Widget>[
        action('Create', shown == null || name.trim().isEmpty ? null : create, primary: true),
        action(importName('images'), () => run(() async {
          final Uint8List? data = await host.pick('png');
          if (data == null) return;
          take(PngSource(data), null);
          show();
        })),
        action('My templates', () => templateLibrary(type: 'image-maps', linked: linked)),
        action('Cancel', closePanel, quiet: true),
      ]);
    }, fits: true);
    if (source != null) take(source, raw);
    show();
  }

  /// A map that shows [image] around the block at [x] and [z].
  Json _imageDocument(PngSource image, String file, String type, {double? span, required int x, required int z}) {
    final WorldHeight world = WorldHeight.read(pack.read(pack.dimension), pack);
    return <String, dynamic>{
      'source': loadKey(file),
      'type': type,
      'outOfBounds': 'CLAMP',
      'sourceOrigin': <String, dynamic>{'x': image.width ~/ 2, 'z': image.height ~/ 2},
      'origin': <String, dynamic>{'x': x, 'z': z},
      if (span != null) 'blocksPerPixel': span / image.width,
      'sampling': type == 'COLOR_MAP' || type == 'BINARY_MASK' ? 'NEAREST' : 'BILINEAR',
      if (type.endsWith('_HEIGHT')) ...<String, dynamic>{
        'minimumHeight': world.floor,
        'maximumHeight': world.ceiling - 1,
      },
      if (type == 'COLOR_MAP') 'colors': <String, dynamic>{},
    };
  }
}
