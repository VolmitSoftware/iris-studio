part of 'studio.dart';

const _biomeChannels = {
  'layers': 'Surface',
  'seaLayers': 'Sea water',
  'caveCeilingLayers': 'Cave ceiling',
  'wall': 'Walls',
  'slab': 'Slabs',
};
const _dimensionChannels = {
  'rockPalette': 'Base rock',
  'fluidPalette': 'Fluid',
};

const List<String> _paletteSnippets = <String>['snippet/biome-palette', 'snippet/palette'];

/// The materials on screen: one channel of the open file and the layer chosen in it.
typedef _Materials = ({
  Map<String, String> channels,
  String channel,

  /// Whether the channel is a stack of layers, and whether a layer says how thick it is.
  bool multiple,
  bool thickness,
  List<dynamic> layers,
  int layer,
});

class _PaletteState {
  String channel = 'layers';
  int layer = 0, salt = 0;
  bool solo = false;
  String? signature;
  Object? subject;
  Pack? pack;
  LatestSketch<BlockSketch> sketch = LatestSketch<BlockSketch>();
  BlockSketch? sample;
  String error = '';

  /// What Iris found, where [error] is about a file of the pack.
  NoiseProblem? problem;
  void select(String key) {
    channel = key;
    layer = 0;
  }
}

extension _Palettes on _Studio {
  void pickMaterialBlock(Json? source, void Function(Json) receive) {
    final String block = switch (source?['block']) {
      final String block => block,
      _ when source == null => 'minecraft:stone',
      _ => IrisBlockData.block,
    };
    final data = source?['data'];
    browse(
      (String name) {
        final next = <String, dynamic>{...?source, 'block': name}
          ..remove('data');
        if (state.isNotEmpty) {
          next['data'] = {
            for (final e in state.entries)
              e.key:
                  data is Map &&
                      data.containsKey(e.key) &&
                      '${data[e.key]}' == e.value
                  ? data[e.key]
                  : e.value,
          };
        }
        receive(next);
      },
      block,
      {
        ...inlineStates(block),
        if (data is Map)
          for (final e in data.entries) '${e.key}': '${e.value}',
      },
    );
  }

  void paletteTemplate(String channel) {
    panel(
      'Material templates',
      (w, h) => scroll(
        stack([
          for (final preset in materialPresets.keys) ...[
            rule(),
            heading(preset),
            bar([
              for (final layer in materialPresets[preset]!)
                for (final block in layer.$3.keys) blockIcon(block, 36),
            ]),
            bar([
              for (final replace in [false, true])
                tool('${replace ? "Replace with" : "Append"} $preset', () {
                  closePanel();
                  mutate((doc) {
                    final list = doc[channel];
                    final start = replace || list is! List ? 0 : list.length;
                    doc[channel] = [
                      if (!replace && list is List) ...list,
                      ...materialLayers(preset),
                    ];
                    paletteUI.layer = start;
                  });
                }),
            ]),
          ],
        ], gap: 7),
        h,
      ),
    );
  }

  Widget paletteDesign(double w, double h) {
    final Json doc = pack.read(path);
    final _PaletteState ui = paletteUI;
    final _Materials shown = openMaterials(doc);
    final (
      :Map<String, String> channels,
      :String channel,
      :bool multiple,
      :bool thickness,
      :List<dynamic> layers,
      layer: int layerIndex,
    ) = shown;
    final Object? style = (thickness ? IrisBiomePaletteLayer.style : IrisMaterialPalette.style)['style'];
    final List<dynamic> trail = <dynamic>[
      if (channel.isNotEmpty) channel,
      if (multiple) layerIndex,
    ];
    final Object? raw = layers.isEmpty ? null : layers[layerIndex];
    final Json? layer = resolveMaterial(pack, raw);
    final List<dynamic> entries = _blocksOf(layer);
    final List<int> weights = <int>[for (final Object? entry in entries) weightOf(resolveMaterial(pack, entry))];
    final int total = weights.fold<int>(0, (int a, int b) => a + b);
    void editLayer(void Function(Json target) write) {
      mutate((root) {
        final target = layersFor(root, channel)[layerIndex];
        if (target is! Json) {
          throw const FormatException('Open the referenced layer to edit it.');
        }
        write(target);
      });
    }

    void updateList(void Function(List) edit) {
      mutate((root) {
        final list = root.putIfAbsent(channel, () => <dynamic>[]);
        if (list is! List) {
          throw const FormatException('Expected a layer list.');
        }
        edit(list);
        if (list.isEmpty && channel != 'layers') root.remove(channel);
      });
    }

    void addLayer() {
      pickMaterialBlock(null, (block) {
        final item = <String, dynamic>{
          'palette': [block],
        };
        if (multiple) {
          updateList((list) {
            list.add(item);
            ui.layer = list.length - 1;
          });
        } else {
          mutate((root) => root[channel] = item);
        }
      });
    }

    void move(int where) => updateList((list) {
      list.insert(where, list.removeAt(layerIndex));
      ui.layer = where;
    });
    final inspector = stack([
      heading(multiple ? 'Layer ${layerIndex + 1}' : '${channels[channel]}'),
      if (raw == null) ...[
        bar([action('Choose first block', addLayer, primary: true)]),
      ] else ...[
        bar([
          tool('Layer settings', () => jump(trail)),
          if (multiple) ...[
            tool(
              'Move layer up',
              layerIndex == 0 ? null : () => move(layerIndex - 1),
              icon: ArcaneIcon.arrowUp,
            ),
            tool(
              'Move layer down',
              layerIndex + 1 == layers.length
                  ? null
                  : () => move(layerIndex + 1),
              icon: ArcaneIcon.arrowDown,
            ),
            tool(
              'Duplicate layer',
              () => updateList((list) {
                list.insert(layerIndex + 1, Schemas.copy(list[layerIndex]));
                ui.layer = layerIndex + 1;
              }),
              icon: ArcaneIcon.copy,
            ),
            tool(
              'Remove layer',
              layers.length == 1 && channel == 'layers'
                  ? null
                  : () => updateList((list) => list.removeAt(layerIndex)),
              icon: ArcaneIcon.x,
            ),
          ],
        ], gap: 1),
        if (raw is String) ...[
          label(nameOf(_fileOf(raw)).full, wrap: true),
          bar([
            action(
              'Open shared setting',
              layer == null
                  ? null
                  : () => openResource(_fileOf(raw), section: 'Design'),
            ),
            if (layer != null)
              action(
                'Inline layer',
                () => mutate((d) {
                  if (multiple) {
                    d[channel][layerIndex] = layer;
                  } else {
                    d[channel] = layer;
                  }
                }),
              ),
          ]),
          if (layer != null) ..._linkedLayer(layer, thickness: thickness),
        ] else if (layer != null) ...[
          if (thickness) ...[
            inspectorField(
              'Minimum thickness',
              layer['minHeight'] ?? IrisBiomePaletteLayer.minHeight,
              (value) => editLayer((target) {
                target['minHeight'] = value;
                if (value > (target['maxHeight'] ?? IrisBiomePaletteLayer.maxHeight)) {
                  target['maxHeight'] = value;
                }
              }),
              title: 'Min thickness',
              min: IrisBiomePaletteLayer.minHeightRange.min,
              max: IrisBiomePaletteLayer.minHeightRange.max,
            ),
            inspectorField(
              'Maximum thickness',
              layer['maxHeight'] ?? IrisBiomePaletteLayer.maxHeight,
              (value) => editLayer((target) {
                target['maxHeight'] = value;
                if (value < (target['minHeight'] ?? IrisBiomePaletteLayer.minHeight)) {
                  target['minHeight'] = value;
                }
              }),
              title: 'Max thickness',
              min: IrisBiomePaletteLayer.maxHeightRange.min,
              max: IrisBiomePaletteLayer.maxHeightRange.max,
            ),
          ],
          inspectorField(
            'Layer zoom',
            layer['zoom'] ??
                plain(thickness ? IrisBiomePaletteLayer.zoom : IrisMaterialPalette.zoom),
            (value) => editLayer((target) => target['zoom'] = value),
            decimal: true,
            min: thickness
                ? IrisBiomePaletteLayer.zoomRange.min
                : IrisMaterialPalette.zoomRange.min,
          ),
          rowItem(
            'Layer noise',
            () {
              if (layer['style'] == null) {
                editLayer((target) => target['style'] = {'style': style});
              }
              jump([...trail, 'style']);
            },
            leading: art('noise'),
            trailing: label(
              layer['style'] == null ? '$style' : summary(layer['style']),
              muted: true,
            ),
          ),
          rule(),
          Row(
            children: [
              Expanded(child: heading('Blocks')),
              tool(
                'Add block',
                () => pickMaterialBlock(
                  null,
                  (block) => editLayer((target) {
                    (target.putIfAbsent('palette', () => []) as List).add(
                      block,
                    );
                  }),
                ),
                icon: ArcaneIcon.plus,
              ),
            ],
          ),
          if (total > 0) hint('Relative weights · $total total'),
          for (final (i, entry) in entries.indexed) ...[
            if (entry is Json) ...[
              Row(
                spacing: 4,
                children: [
                  Expanded(
                    child: _Press(
                      'Change block ${i + 1}',
                      () => pickMaterialBlock(
                        entry,
                        (next) => editLayer((d) => d['palette'][i] = next),
                      ),
                      fill: true,
                      height: 52,
                      padding: 2,
                      child: Row(
                        spacing: 6,
                        children: [
                          blockIcon(blockWithState(entry), 42),
                          Expanded(
                            child: stack([
                              label(
                                blockName(blockWithState(entry)),
                                bold: true,
                              ),
                              label(
                                '${_share(weights[i], total)}${entry["data"] is Map ? " · ${stateSuffix(inlineStates(blockWithState(entry)))}" : ""}',
                                size: 11,
                                muted: true,
                              ),
                            ], gap: 2),
                          ),
                        ],
                      ),
                    ),
                  ),
                  tool(
                    'Inspect block ${i + 1}',
                    () => inspectBlock(blockWithState(entry)),
                    icon: ArcaneIcon.search,
                  ),
                  tool(
                    'Block ${i + 1} settings',
                    () => jump([...trail, 'palette', i]),
                    icon: ArcaneIcon.pencil,
                  ),
                  tool(
                    'Remove block ${i + 1}',
                    entries.length <= 1
                        ? null
                        : () => editLayer(
                            (target) => target['palette'].removeAt(i),
                          ),
                    icon: ArcaneIcon.x,
                  ),
                ],
              ),
              inspectorField(
                'Weight ${i + 1}',
                entry['weight'] ?? IrisBlockData.weight,
                (value) => editLayer(
                  (target) => target['palette'][i]['weight'] = value,
                ),
                min: IrisBlockData.weightRange.min,
                max: IrisBlockData.weightRange.max,
                title: 'Weight',
              ),
            ] else
              rowItem(
                '$entry',
                () => jump([...trail, 'palette']),
                trailing: label(_share(weights[i], total), size: 11, muted: true),
              ),
            rule(),
          ],
        ],
      ],
    ], gap: 7);
    return splitView(
      w,
      h,
      paletteScene(h, shown, tools: <Widget>[
        if (multiple && raw != null) action('Add layer', addLayer),
        if (multiple) action('Material templates', () => paletteTemplate(channel)),
      ]),
      inspector,
      id: 'palette-$path-$channel-$layerIndex',
      keepScene: true,
    );
  }
}
