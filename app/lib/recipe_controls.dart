part of 'studio.dart';

/// How the lean and the bend of a stem build up without a curve of their own.
final Json _evenly = <String, dynamic>{'shape': curveShapes.first.id};

extension _RecipeControls on _Studio {
  Widget partInspector(Recipe recipe, RecipePart part) {
    final data = part.data, shape = part.shape;
    final _Fields fields = _Fields(this, recipe.doc, trail: part.trail);
    void edit(
      String name,
      dynamic value, {
      String group = 'shape',
    }) => partEdit(part, (current) {
      final target = switch (group) {
        'part' => current.data,
        'offset' =>
          current.data.putIfAbsent('offset', () => <String, dynamic>{}) as Json,
        'along' =>
          current.shape.putIfAbsent('along', () => <String, dynamic>{}) as Json,
        _ => current.shape,
      };
      if (value == null) {
        target.remove(name);
      } else {
        target[name] = value;
      }
    });
    Widget valueField(
      String key,
      Object fallback, {
      String group = 'shape',
      String? title,
    }) {
      final owner = switch (group) {
        'part' => data,
        'offset' => data['offset'],
        _ => shape,
      };
      final value =
          (owner is Map ? owner[key] : null) ??
          (fallback is num ? plain(fallback) : fallback);
      final name = group == 'offset' ? 'offset $key' : key;
      final mode = _curveKind(value);
      void write(dynamic v) => edit(key, v, group: group);
      void curve() => curveEditor(name, value, write);
      final formatted = mode == 'Keyframes' || mode == 'Curve';
      return stack([
        Row(
          spacing: 3,
          children: [
            Expanded(
              child: mode == 'Constant'
                  ? inspectorField(
                      name,
                      value,
                      write,
                      title: title ?? name,
                      decimal: true,
                      width: 76,
                    )
                  : rowItem(
                      'Edit $name',
                      curve,
                      text: title ?? name,
                      trailing: label(
                        formatted ? mode : summary(value),
                        size: 12,
                        color: paint.link,
                      ),
                    ),
            ),
            tool('Curve $name', curve, icon: ArcaneIcon.pencil, padding: 4),
            if (owner is Map && owner.containsKey(key))
              tool(
                'Reset $name',
                () => write(null),
                icon: ArcaneIcon.x,
                padding: 3,
              ),
          ],
        ),
        if (formatted)
          _Press(
            'Edit $name graph',
            curve,
            fill: true,
            height: 78,
            padding: 1,
            child: _Drawn(
              (jsonEncode(value), dark),
              null,
              () => _CurveGraph(value, dark).pixels,
              alt: '$name graph',
              height: 74,
              keep: true,
            ),
          ),
      ], gap: 1);
    }

    final options = shape['along'];
    final bool stem = part.kind == 'stem';
    return stack([
      Row(
        children: [
          Expanded(child: heading(part.title)),
          tool('Part settings', () => jump(part.trail)),
        ],
      ),
      enumRow(
        'role',
        data['role'] ?? 'Inherit',
        ['Inherit', ...recipe.roles],
        (name) => edit('role', name == 'Inherit' ? null : name, group: 'part'),
      ),
      fields.options('mode', ProceduralPart.mode),
      inspectorField(
        'density',
        data['density'] ?? ProceduralPart.density,
        (v) => edit('density', v, group: 'part'),
        decimal: true,
        min: ProceduralPart.densityRange.min,
        max: ProceduralPart.densityRange.max,
      ),
      group('Attachment'),
      if (!part.isCopy) valueField('at', 1, group: 'part', title: 'Along'),
      for (final key in ['x', 'y', 'z']) valueField(key, 0, group: 'offset'),
      group(part.kind),
      if (part.kind == 'stem') ...[
        valueField('length', PartStem.length),
        valueField('radius', PartStem.radius),
        valueField('taper', 1),
        valueField('lean', PartStem.lean),
        valueField('bend', PartStem.bend),
        valueField('droop', PartStem.droop),
        valueField('sway', PartStem.sway),
        valueField('pitch', 90),
        valueField('azimuth', 0),
        valueField('facing', 0),
        valueField('leanCurve', _evenly),
        valueField('bendCurve', _evenly),
        valueField('wave', PartStem.wave),
        valueField('wavePeriods', PartStem.wavePeriods),
        valueField('helixRadius', PartStem.helixRadius),
        valueField('helixTurns', PartStem.helixTurns),
        inspectorField(
          'lengthScale',
          shape['lengthScale'] ?? PartStem.lengthScale,
          (v) => edit('lengthScale', v),
          decimal: true,
          min: PartStem.lengthScaleRange.min,
        ),
      ],
      if (part.kind == 'blob') ...[
        valueField('radius', PartBlob.radius),
        valueField(
          'height',
          recipeValue(shape['radius'], .5, fallback: PartBlob.radius),
        ),
        valueField(
          'depth',
          recipeValue(
            shape['height'] ?? shape['radius'],
            .5,
            fallback: PartBlob.radius,
          ),
        ),
        valueField('profile', 1),
        valueField('shell', PartBlob.shell),
        for (final (String key, num fallback, num least)
            in <(String, num, num)>[
              ('stretchX', PartBlob.stretchX, PartBlob.stretchXRange.min),
              ('stretchZ', PartBlob.stretchZ, PartBlob.stretchZRange.min),
            ])
          inspectorField(
            key,
            shape[key] ?? fallback,
            (v) => edit(key, v),
            decimal: true,
            min: least,
          ),
        _switch(
          label: 'Open shell',
          value: flagOr(shape['open'], PartBlob.open),
          onChanged: (v) => edit('open', v),
        ),
      ],
      if (part.kind == 'branches') ...[
        valueField('count', PartBranches.count),
        valueField('chance', 1),
        if (shape.containsKey('chance'))
          hint('Chance overrides count. Reset chance to use count.'),
        for (final (String name, num fallback, ({num min, num max}) limits)
            in const [
              ('from', ProceduralSpan.from, ProceduralSpan.fromRange),
              ('to', ProceduralSpan.to, ProceduralSpan.toRange),
            ])
          inspectorField(
            'along $name',
            (options is Map ? options[name] : null) ?? fallback,
            (v) => edit(name, v, group: 'along'),
            decimal: true,
            min: limits.min,
            max: limits.max,
          ),
        fields.child(part.kind).options('azimuth', PartBranches.azimuth),
        valueField('azimuthOffset', PartBranches.azimuthOffset),
        valueField('pitch', PartBranches.pitch),
        if (shape['azimuth'] == 'WHORL')
          inspectorField(
            'whorl',
            shape['whorl'] ?? PartBranches.whorl,
            (v) => edit('whorl', v),
            min: PartBranches.whorlRange.min,
          ),
        if (shape['azimuth'] == 'FAN')
          inspectorField(
            'fan',
            shape['fan'] ?? PartBranches.fan,
            (v) => edit('fan', v),
            decimal: true,
          ),
        inspectorField(
          'depth',
          shape['depth'] ?? PartBranches.depth,
          (v) => edit('depth', v),
          min: PartBranches.depthRange.min,
          max: PartBranches.depthRange.max,
        ),
        _switch(
          label: 'Relative to parent',
          value: flagOr(shape['relative'], PartBranches.relative),
          onChanged: (v) => edit('relative', v),
        ),
      ],
      if (part.kind == 'cluster') ...[
        valueField('count', PartCluster.count),
        valueField('radius', PartCluster.radius),
        valueField('tilt', PartCluster.tilt),
        fields.child(part.kind).options('layout', PartCluster.layout),
      ],
      if (['blob', 'stem'].contains(part.kind)) ...[
        fields
            .child(part.kind)
            .options('section', stem ? PartStem.section : PartBlob.section),
        for (final (String name, num fallback, ({num min, num max}) limits)
            in <(String, num, ({num min, num max}))>[
              (
                'roughness',
                stem ? PartStem.roughness : PartBlob.roughness,
                stem ? PartStem.roughnessRange : PartBlob.roughnessRange,
              ),
              (
                'jitter',
                stem ? PartStem.jitter : PartBlob.jitter,
                stem ? PartStem.jitterRange : PartBlob.jitterRange,
              ),
            ])
          inspectorField(
            name,
            shape[name] ?? fallback,
            (v) => edit(name, v),
            decimal: true,
            min: limits.min,
            max: limits.max,
          ),
      ],
      bar([
        tool('All part settings', () => jump(part.trail)),
        tool('Edit parts', () => jump(['parts'])),
      ]),
    ], gap: 5);
  }

  void materialRole({String? old}) {
    var name = old ?? '';
    panel(
      old == null ? 'Add role' : 'Rename role',
      (w, h) => scroll(
        stack([
          TextInput(
            label: 'Material role',
            value: name,
            onChanged: (s) => setState(() => name = s.trim()),
          ),
          if (old != null)
            hint(
              'Update all parts, role assignments and decorations that use this name.',
            ),
          bar([
            action(
              old == null ? 'Create role' : 'Rename role',
              name.isEmpty || name == old
                  ? null
                  : () {
                      closePanel();
                      recipeEdit((r) {
                        if (old != null) {
                          r.renameRole(old, name);
                          return;
                        }
                        if (r.roles.contains(name)) {
                          throw StateError(
                            'This material role is already in use.',
                          );
                        }
                        (r.doc.putIfAbsent('materials', () => []) as List).add({
                          'role': name,
                          'block': ProceduralMaterial.block,
                        });
                      });
                    },
              primary: true,
            ),
          ]),
        ]),
        h,
      ),
    );
  }

  Widget recipeMaterials(Recipe recipe) {
    void blockFor(Json item, void Function(Json root, String name) apply) {
      pickMaterialBlock(
        item,
        (next) => mutate((root) => apply(root, blockWithState(next))),
      );
    }

    final decorations = recipe.doc['decorations'];
    return stack([
      bar([
        action('Add role', () => materialRole()),
        tool('Edit materials', () => jump(['materials'])),
      ]),
      for (final (i, m) in recipe.materials.indexed)
        if (m is Json) ...[
          rule(),
          Row(
            children: [
              Expanded(child: heading('${m["role"]}')),
              tool(
                'Rename role ${m["role"]}',
                () => materialRole(old: m['role']),
                icon: ArcaneIcon.pencil,
              ),
              tool(
                'Material ${i + 1} settings',
                () => jump(['materials', i]),
                icon: ArcaneIcon.ellipsis,
              ),
            ],
          ),
          rowItem(
            'Block for ${m["role"]}',
            () => blockFor(
              <String, dynamic>{'block': ProceduralMaterial.block, ...m},
              (d, b) => d['materials'][i]['block'] = b,
            ),
            leading: blockIcon(blockWithState(m, usual: ProceduralMaterial.block), 40),
            height: 46,
            text: normalizeBlock(blockWithState(m, usual: ProceduralMaterial.block)),
          ),
          if (m['palette'] != null)
            rowItem(
              'Role palette ${m["role"]}',
              () => jump(['materials', i, 'palette']),
              text: 'Palette · ${summary(m["palette"])}',
            ),
          bar([
            tool(
              'Add rule',
              () => blockFor(
                <String, dynamic>{'block': 'minecraft:moss_block'},
                (d, b) {
                  final rules = d['materials'][i].putIfAbsent(
                    'rules',
                    () => <dynamic>[],
                  ) as List;
                  rules.add({'block': b, 'chance': .5, 'face': 'UP'});
                },
              ),
            ),
            if (m['rules'] is List)
              tool('Edit rules', () => jump(['materials', i, 'rules'])),
          ]),
          if (m['rules'] is List)
            for (final (j, rule) in (m['rules'] as List).indexed)
              if (rule is Json) ...[
                rowItem(
                  'Rule $i.$j',
                  () => jump(['materials', i, 'rules', j]),
                  leading: blockIcon(blockWithState(rule), 28),
                  text: summary(rule),
                ),
                _Fields(
                  this,
                  recipe.doc,
                  trail: ['materials', i, 'rules', j],
                ).options('face', 'ANY'),
                rowItem(
                  'Rule chance $i.$j',
                  () => curveEditor(
                    'chance',
                    rule['chance'] ?? plain(MaterialRule.chance),
                    (n) => mutate(
                      (d) => d['materials'][i]['rules'][j]['chance'] = n,
                    ),
                  ),
                  text: 'Chance',
                  trailing: label(
                    summary(rule['chance'] ?? plain(MaterialRule.chance)),
                  ),
                ),
              ],
        ],
      group('Decorations'),
      bar([
        action(
          'Add decoration',
          () => blockFor({'block': ProceduralDecoration.block}, (root, b) {
            final list =
                root.putIfAbsent('decorations', () => <dynamic>[]) as List;
            list.add({
              'block': b,
              'at': 'BOTTOM',
              'chance': .2,
              'length': [1, 3],
            });
          }),
        ),
      ]),
      if (decorations is List)
        for (final (i, item) in decorations.indexed)
          if (item is Json) ...[
            rowItem(
              'Decoration ${i + 1}',
              () => jump(['decorations', i]),
              text: summary(item),
              leading: blockIcon(blockWithState(item, usual: ProceduralDecoration.block), 28),
            ),
            _Fields(
              this,
              recipe.doc,
              trail: ['decorations', i],
            ).options('at', ProceduralDecoration.at),
            inspectorField(
              'Chance ${i + 1}',
              item['chance'] ?? ProceduralDecoration.chance,
              (v) => mutate((d) => d['decorations'][i]['chance'] = v),
              min: ProceduralDecoration.chanceRange.min,
              max: ProceduralDecoration.chanceRange.max,
              decimal: true,
            ),
          ],
    ], gap: 5);
  }

  Widget variationSettings(Recipe recipe) {
    final ui = designer;
    final doc = recipe.doc;
    final seed = doc['seed'] ?? ProceduralObject.seed;
    return stack([
      heading('Variations'),
      inspectorField(
        'Variants',
        doc['variants'] ?? ProceduralObject.variants,
        (n) => mutate((d) => d['variants'] = n),
        min: ProceduralObject.variantsRange.min,
        max: ProceduralObject.variantsRange.max,
      ),
      inspectorField(
        'Recipe seed',
        seed,
        (n) => mutate((d) {
          d['seed'] = n;
          ui.previewSeed = null;
        }),
      ),
      inspectorField(
        'Preview seed',
        ui.previewSeed ?? seed,
        (n) => setState(() => ui.previewSeed = n),
      ),
      if (ui.previewSeed != null)
        bar([
          tool(
            'Use seed',
            () => mutate((d) {
              d['seed'] = ui.previewSeed;
              ui.previewSeed = null;
            }),
          ),
          tool('Reset preview', () => setState(() => ui.previewSeed = null)),
        ]),
      group('Mutation locks'),
      hint(
        'Lock the parameters to keep. Mutation changes the other values by up to 20% and preserves the material roles.',
      ),
      bar([
        for (final key in Recipe.mutableKeys)
          tool(
            key,
            () => setState(() {
              if (!ui.locked.remove(key)) ui.locked.add(key);
            }),
            active: ui.locked.contains(key),
          ),
      ], gap: 3),
      bar([
        action(
          'Mutate',
          () => recipeEdit(
            (r) => r.vary(math.Random().nextInt(2147483647), ui.locked),
          ),
          primary: true,
        ),
        tool('Unlock all', () => setState(ui.locked.clear)),
      ]),
      rule(),
      _switch(
        label: 'Leaf decay',
        value: flagOr(doc['leafDecay'], ProceduralObject.leafDecay),
        onChanged: (v) => mutate((d) => d['leafDecay'] = v),
      ),
      _switch(
        label: 'Waterlogged',
        value: flagOr(doc['waterlogged'], ProceduralObject.waterlogged),
        onChanged: (v) => mutate((d) => d['waterlogged'] = v),
      ),
      inspectorField(
        'Root extension',
        doc['rootExtension'] ?? ProceduralObject.rootExtension,
        (n) => mutate((d) => d['rootExtension'] = n),
        min: ProceduralObject.rootExtensionRange.min,
        max: ProceduralObject.rootExtensionRange.max,
      ),
      inspectorField(
        'Sink',
        doc['sink'] ?? ProceduralObject.sink,
        (n) => mutate((d) => d['sink'] = n),
        min: ProceduralObject.sinkRange.min,
        max: ProceduralObject.sinkRange.max,
        decimal: true,
      ),
      for (final key in ['rootRole', 'canopyRole'])
        enumRow(
          key,
          doc[key] ?? 'Default',
          ['Default', ...recipe.roles],
          (v) => mutate((d) {
            if (v == 'Default') {
              d.remove(key);
            } else {
              d[key] = v;
            }
          }),
        ),
    ], gap: 7);
  }
}
