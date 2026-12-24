part of 'studio.dart';

String _fileOf(String snippet) => snippet.endsWith('.json') ? snippet : '$snippet.json';

List<dynamic> _blocksOf(Json? layer) => layer?['palette'] is List ? layer!['palette'] as List<dynamic> : const <dynamic>[];

/// The materials of a file as a cross-section. Changes come in from the editor.
extension _PalettePicture on _Studio {
  Widget palettePicture(double w, double h) {
    final _Materials shown = openMaterials(pack.read(path));
    return splitView(
      w,
      h,
      paletteScene(h, shown),
      materialFacts(shown),
      width: 302,
      id: 'palette-$path-${shown.channel}-${shown.layer}',
      keepScene: true,
    );
  }

  /// What the chosen layer is made of.
  Widget materialFacts(_Materials shown) {
    final Json? layer = shown.layers.isEmpty ? null : resolveMaterial(pack, shown.layers[shown.layer]);
    final List<Json> blocks = <Json>[
      for (final Object? entry in _blocksOf(layer))
        if (resolveMaterial(pack, entry) case final Json block) block,
    ];
    final int total = blocks.fold<int>(0, (int sum, Json block) => sum + weightOf(block));
    final Json usual = shown.thickness ? IrisBiomePaletteLayer.style : IrisMaterialPalette.style;
    Widget fact(String name, String value) => Row(
      spacing: 6,
      children: <Widget>[
        SizedBox(width: 98, child: label(name, size: 12, muted: true)),
        Expanded(child: label(value, size: 12)),
      ],
    );
    return stack(<Widget>[
      heading(shown.multiple ? 'Layer ${shown.layer + 1}' : shown.channels[shown.channel]!),
      if (layer != null) ...<Widget>[
        if (shown.thickness)
          fact('Thickness', _thickness(layer)),
        fact('Zoom', '${layer['zoom'] ?? plain(shown.thickness ? IrisBiomePaletteLayer.zoom : IrisMaterialPalette.zoom)}'),
        fact('Noise', summary(layer['style'] ?? usual)),
        rule(),
        for (final Json block in blocks)
          rowItem(
            blockWithState(block),
            () => inspectBlock(blockWithState(block)),
            text: blockName(blockWithState(block)),
            leading: blockIcon(blockWithState(block), 30),
            height: 36,
            trailing: label('${(weightOf(block) * 100 / math.max(1, total)).toStringAsFixed(1)}%', size: 11, muted: true),
          ),
      ],
    ], gap: 7);
  }

  String _thickness(Json layer) {
    final Object low = layer['minHeight'] ?? IrisBiomePaletteLayer.minHeight;
    final Object high = layer['maxHeight'] ?? IrisBiomePaletteLayer.maxHeight;
    return '$low${high == low ? '' : '–$high'} ${low == 1 && high == 1 ? 'block' : 'blocks'}';
  }

  /// Samples the channel that is chosen in [doc].
  _Materials openMaterials(Json doc) {
    final ui = paletteUI;
    final channels = switch (fileType) {
      'biomes' => _biomeChannels,
      'dimensions' => _dimensionChannels,
      _ => const {'': 'Palette'},
    };
    final channel = channels.containsKey(ui.channel)
        ? ui.channel
        : channels.keys.first;
    final multiple = const [
      'layers',
      'seaLayers',
      'caveCeilingLayers',
    ].contains(channel);
    final thickness =
        fileType == 'biomes' || fileType == 'snippet/biome-palette';
    final layers = layersFor(doc, channel);
    final layerIndex = ui.layer
        .clamp(0, math.max(0, layers.length - 1))
        .toInt();
    final signature = jsonEncode([
      path,
      channel,
      layers,
      seed,
      ui.salt,
      if (ui.solo) layerIndex,
      noiseAtlas.revision,
    ]);
    if (ui.signature != signature || ui.pack != pack) {
      ui.pack = pack;
      ui.signature = signature;
      ui.sample = PaletteSample(
        pack,
        layers,
        seed + ui.salt,
        isolate: ui.solo ? layerIndex : null,
        noise: noiseAtlas,
        channel: channel,
      );
    }
    final monitor = toolModel;
    final target = path, salt = ui.salt, solo = ui.solo ? layerIndex : null;
    final model = ui.sample!.model;
    monitor.bind(pack,seed,'Palette cross-section',model,(source,worldSeed) {
      final stack=layersFor(source.read(target),channel);
      return PaletteSample(source,stack,worldSeed+salt,isolate:solo,noise:noiseAtlas,channel:channel).model;
    });
    return (
      channels: channels,
      channel: channel,
      multiple: multiple,
      thickness: thickness,
      layers: layers,
      layer: layerIndex,
    );
  }

  Widget paletteScene(double h, _Materials shown, {List<Widget> tools = const <Widget>[]}) {
    final _PaletteState ui = paletteUI;
    final (:String channel, :bool thickness, :List<dynamic> layers, layer: int layerIndex, channels: _, multiple: _) = shown;
    final _ModelMonitor monitor = toolModel;
    final Model model = ui.sample!.model;
    Widget layerRow(int i) {
      final entry = resolveMaterial(pack, layers[i]);
      final list = entry?['palette'];
      return _Press(
        'Layer ${i + 1}',
        () => setState(() => ui.layer = i),
        fill: true,
        height: 46,
        active: i == layerIndex,
        child: Row(
          spacing: 6,
          children: [
            label('${i + 1}', muted: true, size: 12),
            if (list is List)
              for (final item in list.take(3))
                if (resolveMaterial(pack, item) case final Json block)
                  blockIcon(blockWithState(block), 34),
            Expanded(
              child: label(
                entry == null
                    ? 'Missing layer'
                    : layers[i] is String
                    ? nameOf(_fileOf(layers[i] as String)).title
                    : summary(list),
                size: 12,
              ),
            ),
            if (thickness)
              label(_thickness(entry ?? const <String, dynamic>{}), muted: true, size: 11),
          ],
        ),
      );
    }

    return inset(
      stack([
        bar([
          for (final entry in shown.channels.entries)
            tool(
              entry.value,
              () => setState(() => ui.select(entry.key)),
              active: entry.key == channel,
              tab: true,
            ),
        ], gap: 2),
        if (model.voxels.isNotEmpty)
          if (!previewDetached) monitor.preview(this, math.max(172.0, h * .49)) else const SizedBox.shrink()
        else
          SizedBox(
            height: 140,
            child: Center(
              child: hint('No material'),
            ),
          ),
        bar([
          if (layers.length > 1)
            tool(
              'Only this layer',
              () => setState(() => ui.solo = !ui.solo),
              active: ui.solo,
            ),
          tool('Resample', () => setState(() => ui.salt++),icon:ArcaneIcon.repeat),
          if (model.voxels.isNotEmpty)
            tool(
              'Save palette image',
              () => run(() async {
                await monitor.save(this,'${loadKey(path).split("/").last}-palette.png');
              }),
              icon:ArcaneIcon.download,
            ),
        ]),
        hint('Sketch   ·   seed ${seed + ui.salt}'),
        if (ui.sample!.unresolved.isNotEmpty)
          hint(
            'Unresolved material references · ${ui.sample!.unresolved.length}',
          ),
        rule(),
        bar([
          heading(shown.channels[channel]!),
          ...tools,
        ]),
        for (var i = 0; i < layers.length; i++) layerRow(i),
      ], gap: 5),
      x: 14,
      y: 10,
    );
  }
}
