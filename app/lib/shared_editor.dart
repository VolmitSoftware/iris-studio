part of 'studio.dart';

extension _SharedEditor on _Studio {
  Widget blockDesigner(double w, double h, Json doc) {
    final f = _Fields(this, doc);
    final raw = f.get('block', IrisBlockData.block).toString();
    final values = blockStates(raw, doc['data']);
    final model = appearance(raw, values);
    final options = widget.schemas.values.states(model.id);
    final links = index.usedBy[path] ?? [];
    final related = 'blocks/${raw.split("[").first}.json';
    final fallback = f.get('backup');
    void editBackup() => pickMaterialBlock(
      fallback is Json ? fallback : null,
      (d) => f.set('backup', d),
    );
    return splitView(
      w,
      h,
      inset(
        stack([
          bar([
            heading(nameOf(path).title),
            action(
              'Edit block and states',
              () => pickMaterialBlock(
                doc,
                (d) => f.update((current) {
                  current.remove('data');
                  current.addAll(d);
                }),
              ),
              primary: true,
            ),
          ]),
          Center(child: blockIcon(raw, math.min(232, w * .53), values)),
          label(blockWithState(doc), mono: true, wrap: true),
          if (related != path && pack.files.containsKey(related))
            rowItem(
              'Open ${nameOf(related).full}',
              () => openResource(related, section: 'Design'),
              leading: fileIcon(related),
            ),
          if (model.cyclic)
            const Text(
              'Circular reference. Choose a different base block.',
              color: TextColor.error,
            )
          else if (pack.files.containsKey(related))
            label('Resolved block   ${model.key}', wrap: true, muted: true),
          group('Block states'),
          if (options.isEmpty && values.isEmpty)
            hint('No states in the bundled block catalog.'),
          for (final name in {...options.keys, ...values.keys})
            choiceRow(
              'State $name',
              values[name],
              Choices.values({
                'Default',
                ...options[name] ?? {?values[name]},
              }, open: true),
              (s) {
                f.update((data) {
                  final props = <String, dynamic>{
                    ...inlineStates(raw),
                    if (data['data'] is Json) ...data['data'],
                  };
                  if (s == 'Default') {
                    props.remove(name);
                  } else {
                    props[name] = s;
                  }
                  data['block'] = raw.split('[').first;
                  if (props.isEmpty) {
                    data.remove('data');
                  } else {
                    data['data'] = props;
                  }
                });
              },
              title: words(name),
              placeholder: 'Default',
            ),
          rule(),
          group('Used by   ·   ${links.length}'),
          if (links.isEmpty)
            hint('Not used'),
          for (final Link link in links.take(12)) linkRow(link),
          if (links.length > 12)
            action(
              'All references',
              () => openResource(path, section: 'Uses'),
            ),
        ]),
      ),
      stack([
        heading('Reusable block'),
        f.block('block', IrisBlockData.block, data: true),
        f.number('weight', IrisBlockData.weight),
        f.toggle('debug', IrisBlockData.debug),
        group('Backup'),
        if (fallback is Json) ...[
          f
              .child('backup', prefix: 'Backup')
              .block('block', IrisBlockData.block, data: true),
          action('Clear backup', () => f.set('backup', null)),
        ] else if (fallback != null)
          rowItem('Open linked backup', () => f.open('backup'))
        else
          action('Choose backup', editBackup),
        if (doc['tileData'] is Json)
          action('Tile data', () => f.open('tileData'))
        else
          action('Add tile data', () => f.set('tileData', <String, dynamic>{})),
        bar([
          action('Save as template', () => saveTemplate(path)),
          action('New block', () => newResource(type: 'blocks')),
        ]),
      ]),
      id: 'block-$path',
    );
  }
}
