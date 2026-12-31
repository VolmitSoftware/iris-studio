part of 'studio.dart';

extension _GeographyEditor on _Studio {
  void geographyFile(String file) => openResource(file, section: 'Design', part: 'Geography');

  Widget buildLimits(_Fields f) {
    final world = WorldHeight.read(f.doc, pack);
    final raw = f.get('dimensionHeight');
    final file = raw is String ? snippetFile('snippet/range', raw) : null;
    return stack([
      rowItem(
        'Edit build limits',
        () => editBuildLimits(f.file),
        text: 'Build limits',
        trailing: label(
          'Y ${world.floor} … ${world.ceiling - 1}',
          mono: true,
          size: 12,
          color: paint.link,
        ),
      ),
      hint('Sea Y ${world.sea}   ·   Logical height ${world.logical}'),
      if (file != null && pack.files.containsKey(file))
        rowItem('Linked height range', () => openResource(file), text: nameOf(file).full),
      if (world.issue case final issue?) hint(issue),
    ], gap: 4);
  }

  void editBuildLimits(String file) {
    final doc = pack.read(file);
    final original = WorldHeight.read(doc, pack);
    final linked = doc['dimensionHeight'] is String;
    var floor = original.floor, ceiling = original.ceiling;
    var logical = original.logical, sea = original.sea;
    var full = logical == original.span;
    var override = !linked;
    void resize(int bottom, int top) => setState(() {
      floor = bottom;
      ceiling = top;
      if (full && top > bottom) logical = top - bottom;
    });
    panel('Build limits', (w, h) {
      final value = WorldHeight(floor, ceiling, logical, sea);
      final span = value.span;
      final boundsChanged =
          original.boundsIssue != null ||
          original.floor != floor ||
          original.ceiling != ceiling;
      final issue = linked && boundsChanged && !override
          ? 'Choose a local range to replace the linked limits.'
          : value.issue;
      final canSetSea = value.minSea <= value.maxSea;
      final outside = sea < value.minSea || sea > value.maxSea;
      final needsSea =
          outside && (sea != original.sea || boundsChanged && canSetSea);
      final changed =
          boundsChanged ||
          original.logicalError != null ||
          original.logical != logical ||
          original.sea != sea;
      Widget endpoint(String title, int y, void Function(int) change) => Row(
        spacing: 4,
        children: [
          Expanded(
            child: inspectorField(
              title,
              y,
              (n) => change(n.toInt()),
              width: 78,
              live: true,
            ),
          ),
          tool(
            'Lower $title',
            () => change(((y - 1) / IrisDimensionType.HEIGHT_STEP).floor() * IrisDimensionType.HEIGHT_STEP),
            icon: ArcaneIcon.chevronDown,
          ),
          tool(
            'Raise $title',
            () => change(((y + 1) / IrisDimensionType.HEIGHT_STEP).ceil() * IrisDimensionType.HEIGHT_STEP),
            icon: ArcaneIcon.chevronUp,
          ),
        ],
      );
      return scroll(
        stack([
          label(nameOf(file).full, size: 12, muted: true),
          if (linked) ...[
            if (snippetFile('snippet/range', '${doc["dimensionHeight"]}') case final String range)
              label(nameOf(range).full, wrap: true, size: 12),
            _switch(
              label: 'Use a local height range',
              value: override,
              onChanged: (v) {
                setState(() => override = v);
                if (!v) resize(original.floor, original.ceiling);
              },
            ),
          ],
          if (override) ...[
            bar([
              for (final (name, low, high) in const [
                ('Standard', PackLimits.DEFAULT_MIN_Y, PackLimits.DEFAULT_MAX_Y),
                ('Classic', 0, 256),
                ('Deep', -256, 320),
                ('Tall', -64, 512),
              ])
                tool(
                  name,
                  () => resize(low, high),
                  active: floor == low && ceiling == high,
                ),
            ]),
            endpoint('Floor', floor, (v) => resize(v, ceiling)),
            endpoint('Ceiling', ceiling, (v) => resize(floor, v)),
          ],
          if (value.boundsIssue == null) ...[
            label(
              'Y $floor … ${ceiling - 1}   ·   $span blocks',
              mono: true,
              size: 12,
            ),
            hint('Steps of ${IrisDimensionType.HEIGHT_STEP} blocks'),
            rule(),
            inspectorField(
              'Sea level',
              sea,
              (v) => setState(() => sea = v.toInt()),
              width: 100,
              live: true,
            ),
            if (canSetSea && value.minSea < value.maxSea)
              Slider(
                label: 'Sea level Y',
                min: value.minSea.toDouble(),
                max: value.maxSea.toDouble(),
                value: sea.clamp(value.minSea, value.maxSea).toDouble(),
                onChanged: (v) => setState(() => sea = v.round()),
              ),
            if (outside) ...[
              hint(
                canSetSea
                    ? 'Sea level Y ${value.minSea} to ${value.maxSea}'
                    : 'Outside Y ${IrisDimension.fluidHeightRange.min} to ${IrisDimension.fluidHeightRange.max}',
              ),
              if (canSetSea)
                bar([
                  tool(
                    'Fit sea level',
                    () => setState(
                      () => sea = sea.clamp(value.minSea, value.maxSea),
                    ),
                  ),
                ]),
            ] else
              hint(
                'Water surface at Y $sea   ·   ${counted(ceiling - sea - 1, 'block')} above',
              ),
            rule(),
            _switch(
              label: 'Use full height for teleportation',
              value: full && logical == span,
              onChanged: (v) => setState(() {
                full = v;
                if (v) logical = span;
              }),
            ),
            inspectorField(
              'Logical height',
              logical,
              (v) => setState(() {
                full = false;
                logical = v.toInt();
              }),
              width: 110,
              live: true,
            ),
            hint('0 to $span blocks above the floor'),
          ],
          if (issue != null) Text(issue, color: TextColor.error),
          bar([
            action(
              'Apply limits',
              issue != null || !changed || needsSea
                  ? null
                  : () {
                      closePanel();
                      mutate(
                        (latest) => value.apply(latest, original),
                        resource: file,
                      );
                    },
              primary: true,
            ),
            action('Cancel', closePanel, quiet: true),
          ]),
        ], gap: 8),
        h,
      );
    });
  }
}
