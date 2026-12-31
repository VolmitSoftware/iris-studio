part of 'studio.dart';

/// The settings of an expression that no graph can show.
extension _ExpressionEditor on _Studio {
  Widget previewGridFields() {
    final ui = noiseUI;
    return stack([
      group('Preview'),
      Row(spacing: 4, children: <Widget>[
        Expanded(child: inspectorField('Preview seed', ui.seed, (v) => setState(() => ui.seed = v))),
        tool('Next sample', () => setState(() => ui.seed++), icon: ArcaneIcon.repeat),
      ]),
      inspectorField(
        'Center X',
        ui.x,
        (v) => setState(() => ui.x = v),
        min: -30000000,
        max: 30000000,
      ),
      inspectorField(
        'Center Z',
        ui.z,
        (v) => setState(() => ui.z = v),
        min: -30000000,
        max: 30000000,
      ),
      inspectorField(
        'Span in blocks',
        ui.span,
        (v) => setState(() => ui.span = v),
        decimal: true,
        min: 4,
        max: 65536,
      ),
      inspectorField(
        '3D height',
        ui.elevation,
        (v) => setState(() => ui.elevation = v),
        decimal: true,
        min: .01,
        max: 1.08,
      ),
    ], gap: 6);
  }

  Widget expressionInspector(Json doc) {
    void variable() {
      var name = '';
      panel('Add variable', (w, h) {
        final valid =
            RegExp(r'^[a-zA-Z][a-zA-Z0-9_]*$').hasMatch(name) &&
            !['x', 'y', 'z', 'pi', 'euler'].contains(name) &&
            !(doc['variables'] is List &&
                (doc['variables'] as List).any(
                  (v) => v is Map && v['name'] == name,
                ));
        return stack([
          TextInput(
            label: 'Variable name',
            value: name,
            onChanged: (v) => setState(() => name = v),
          ),
          if (!valid) hint('Use a unique name starting with a letter.'),
          bar([
            action(
              'Add constant',
              !valid
                  ? null
                  : () {
                      closePanel();
                      mutate(
                        (d) => d
                            .putIfAbsent('variables', () => <dynamic>[])
                            .add({'name': name, 'staticValue': 1}),
                      );
                    },
              primary: true,
            ),
          ]),
        ]);
      }, fits: true);
    }

    void remove(String field, int i) => mutate((d) {
      final list = d[field] as List;
      list.removeAt(i);
      if (list.isEmpty) d.remove(field);
    });
    return stack([
      group('Formula templates'),
      bar([
        for (final t in expressionTemplates.entries)
          tool(
            t.key,
            () => mutate((d) => d['expression'] = t.value),
            active: doc['expression'] == t.value,
          ),
      ]),
      for (final field in ['variables', 'functions']) ...[
        Row(
          children: [
            Expanded(child: group(words(field))),
            tool(
              'Add $field',
              field == 'variables'
                  ? variable
                  : () => chooseNoise(
                      '',
                      (style) => mutate((d) {
                        final list =
                            d.putIfAbsent(field, () => <dynamic>[]) as List;
                        var n = 1;
                        while (list.any(
                          (e) => e is Map && e['name'] == 'sample$n',
                        )) {
                          n++;
                        }
                        list.add({
                          'name': 'sample$n',
                          'styleValue': {'style': style},
                          'args': 2,
                        });
                      }),
                    ),
              icon: ArcaneIcon.plus,
            ),
          ],
        ),
        if (doc[field] is List)
          for (final (i, v) in (doc[field] as List).indexed) ...[
            Row(
              children: [
                Expanded(
                  child: rowItem(
                    'Open $field ${i + 1}',
                    () => jump([field, i]),
                    text: v is Json ? '${v["name"]}' : sharedName(v),
                  ),
                ),
                tool(
                  'Remove $field ${i + 1}',
                  () => remove(field, i),
                  icon: ArcaneIcon.x,
                ),
              ],
            ),
            if (v is Json && v.containsKey('staticValue'))
              inspectorField(
                'Constant ${v["name"]}',
                v['staticValue'],
                (n) => mutate((d) => d[field][i]['staticValue'] = n),
                title: 'Value',
                decimal: true,
              ),
          ],
      ],
      rule(),
      previewGridFields(),
    ], gap: 7);
  }
}
