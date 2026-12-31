part of 'studio.dart';

extension _SharedEditor on _Studio {
  Widget blockDesigner(double w, double h, Json doc) {
    final _Fields f = _Fields(this, doc);
    final String raw = '${f.get('block', IrisBlockData.block)}';
    final Map<String, String> values = blockStates(raw, doc['data']);
    final Map<String, Set<String>> options = widget.schemas.values.states(appearance(raw, values).id);
    final String related = 'blocks/${raw.split('[').first}.json';
    final Object? fallback = f.get('backup');
    void choose(String name, String value) => f.update((Json data) {
      final Json states = <String, dynamic>{
        ...inlineStates(raw),
        if (data['data'] case final Json written) ...written,
      };
      if (value == 'Default') {
        states.remove(name);
      } else {
        states[name] = value;
      }
      data['block'] = raw.split('[').first;
      if (states.isEmpty) {
        data.remove('data');
      } else {
        data['data'] = states;
      }
    });

    return splitView(
      w,
      h,
      resourcePreview(w < 622 ? math.min(h, w) : h),
      stack(<Widget>[
        f.block('block', IrisBlockData.block, data: true),
        if (related != path && pack.files.containsKey(related))
          rowItem(
            'Open ${nameOf(related).full}',
            () => openResource(related, section: 'Design'),
            leading: fileIcon(related),
          ),
        for (final String name in <String>{...options.keys, ...values.keys})
          choiceRow(
            'State $name',
            values[name],
            Choices.values(<String>{'Default', ...options[name] ?? <String>[?values[name]]}, open: true),
            (String value) => choose(name, value),
            title: words(name),
            placeholder: 'Default',
          ),
        f.number('weight', IrisBlockData.weight),
        f.toggle('debug', IrisBlockData.debug),
        group('Backup'),
        if (fallback is Json) ...<Widget>[
          f.child('backup', prefix: 'Backup').block('block', IrisBlockData.block, data: true),
          action('Clear backup', () => f.set('backup', null)),
        ] else if (fallback != null)
          rowItem('Open linked backup', () => f.open('backup'))
        else
          action('Choose backup', () => pickMaterialBlock(null, (Json block) => f.set('backup', block))),
        if (doc['tileData'] is Json)
          action('Tile data', () => f.open('tileData'))
        else
          action('Add tile data', () => f.set('tileData', <String, dynamic>{})),
        if (!index.reachable.contains(path)) hint('Not used'),
      ]),
      id: 'block-$path',
    );
  }
}
