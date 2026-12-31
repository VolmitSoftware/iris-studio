part of 'studio.dart';

extension _MarkerEditor on _Studio {
  (Widget, Widget) markerEditor(_Fields f) {
    void bind() {
      final entries = <String, ({String owner, int i})>{};
      final List<Choice> choices = <Choice>[];
      for (final type in ['biomes', 'regions']) {
        for (final path in index.targets(type)) {
          try {
            final objects = pack.read(path)['objects'];
            if (objects is List) {
              for (final (i, value) in objects.indexed) {
                if (value is Json) {
                  entries['$path $i'] = (owner: path, i: i);
                  choices.add(Choice('$path $i', describe(path, <dynamic>['objects', i, 'place'], value['place']), path, '${called(path)}   #${i + 1}'));
                }
              }
            }
          } on FormatException {
            continue;
          }
        }
      }
      if (entries.isEmpty) {
        setState(
          () => message = 'Add an object placement to a biome or region first.',
        );
        return;
      }
      final marker = loadKey(path);
      pickChoice(
        'Object placement',
        '',
        Choices.of(choices),
        (s) {
          final dest = entries[s]!;
          final placement = pack.read(dest.owner)['objects'][dest.i];
          final models = placement['place'];
          final materials = <String, int>{};
          final previews = <String, Uint8List>{};
          if (models is List) {
            for (final model in models.whereType<String>()) {
              final file = targetPath('objects', model);
              if (file == null || !file.endsWith('.iob')) continue;
              final bytes = pack.files[file];
              if (bytes == null) continue;
              try {
                for (final entry
                    in objectUI.fixed(bytes).model.materials.entries) {
                  final id = entry.key.split('[').first;
                  if (!isAir(id)) {
                    materials[id] = (materials[id] ?? 0) + entry.value;
                  }
                }
                if (previews.length < 4) previews[file] = bytes;
              } on FormatException {
                continue;
              }
            }
          }
          void tag(Json block) {
            try {
              final next = pack.tagPlacement(dest.owner, dest.i, marker, block);
              closePanel();
              change(() => history!.edit(next));
            } catch (e) {
              setState(() => message = problemText(e));
            }
          }

          if (materials.isEmpty) {
            pickMaterialBlock(null, tag);
            return;
          }
          final rows = materials.entries.toList()
            ..sort((a, b) => b.value.compareTo(a.value));
          panel(
            'Blocks in this placement',
            (w, h) => stack([
              label('${called(dest.owner)}   #${dest.i + 1}', wrap: true, bold: true),
              bar([
                for (final e in previews.entries)
                  objectThumb(e.value, e.key, width: 110, height: 110),
              ]),
              ListView.builder(
                itemCount: rows.length,
                itemExtent: 42,
                height: math.min(294, 42.0 * rows.length),
                itemBuilder: (_, i) {
                  final e = rows[i];
                  return rowItem(
                    'Mark ${e.key}',
                    () => tag({'block': e.key}),
                    text: e.key,
                    leading: blockIcon(e.key, 38),
                    height: 40,
                    trailing: hint('${e.value}'),
                  );
                },
              ),
              bar([
                action(
                  'Browse other blocks',
                  () => pickMaterialBlock(null, tag),
                ),
                action('Cancel', closePanel),
              ]),
            ]),
            fits: true,
          );
        },
      );
    }

    return (
      stack([
        f.references('spawners', 'spawners', title: 'Spawn groups', single: 'spawn group'),
        Row(children: <Widget>[
          Expanded(child: bar(<Widget>[action('Tag placement block', bind, primary: true)])),
          saveRules(f.doc),
        ]),
        ...linkedRules('spawners', f.get('spawners')),
      ]),
      stack([
        heading('Marker'),
        f.toggle('emptyAbove', IrisMarker.emptyAbove),
        f.toggle('removeOnChange', IrisMarker.removeOnChange),
        f.number('exhaustionChance', IrisMarker.exhaustionChance, min: 0, max: 1),
      ]),
    );
  }
}
