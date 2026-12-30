part of 'studio.dart';

extension _VariantTools on _Studio {
  Future<void> _inspectSeeds(Recipe recipe) async {
    final ui = designer;
    final source = pack;
    final file = path;
    final decay = ui.decay;
    final base = ui.previewSeed ?? recipe.seed;
    final token = Object();
    setState(() {
      ui.checks.clear();
      ui.checkSource = source;
      ui.checkDecay = decay;
      ui.run = token;
      ui.checked = 0;
    });
    for (int i = 0; i < 100; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 1));
      if (!mounted || !identical(token, ui.run)) return;
      if (!identical(source, pack) || path != file || ui.decay != decay) {
        setState(() => ui.run = null);
        return;
      }
      final seed = base + i;
      try {
        final growth = Growth(source, recipe, seed, 0, decay: decay);
        final count = growth.clipped ? 0 : componentCount(growth.model());
        if (growth.clipped || count != 1) {
          ui.checks[seed] = growth.clipped
              ? 'Clipped'
              : count == 0
              ? 'Empty'
              : counted(count, 'piece');
        }
      } catch (e) {
        ui.checks[seed] = problemText(e);
      }
      ui.checked++;
      if (ui.checked % 5 == 0) setState(() {});
    }
    if (identical(token, ui.run)) setState(() => ui.run = null);
  }

  Widget _variantTools(Recipe recipe) {
    final ui = designer, parents = ui.parents;
    final key = (ui.previewSeed ?? recipe.seed, modelIndex);
    final values = ui.values[modelIndex];
    final available = !ui.exact && values != null && values.isNotEmpty;
    final saved = parents.saved.containsKey(key);
    final total = models.length;
    final first = (modelIndex ~/ 12) * 12;
    final last = math.min(total, first + 12);
    final group = models;
    void select(int i) => setState(() {
      variation(recipe, group, i);
      modelIndex = i;
      ui.offset = (i ~/ 4) * 4;
    });

    Widget thumb(int i) {
      final id = (group, i);
      return _thumbnail(
        'Inspect variant $i',
        '#$i',
        _Drawn(
          (id, widget.atlas),
          ui.icons[id],
          () => ui.icons[id] = variation(recipe, group, i).render(widget.atlas, pixels: 144),
          alt: 'Variant $i',
          height: 72,
          keep: true,
        ),
        () => select(i),
        active: i == modelIndex,
      );
    }

    return stack([
      if (recipe.issues.isEmpty && total > 0) ...[
        bar([
          tool(
            ui.showGallery ? 'Hide gallery' : 'Variant gallery',
            () => setState(() => ui.showGallery = !ui.showGallery),
            active: ui.showGallery,
          ),
          if (recipe.params.where(parents.eligible).length >= 2)
            tool(
              saved ? 'Unfavorite' : 'Favorite',
              available ? () => setState(() => parents.toggle(key, values)) : null,
              active: saved,
            ),
          if (parents.saved.length == 2)
            action('Breed copy', () {
              try {
                newResource(type: 'procedural', initial: parents.cross(recipe));
              } on StateError catch (e) {
                setState(() => message = e.message);
              }
            }),
        ]),
        if (parents.saved.isNotEmpty)
          hint('Favorite sketches · ${parents.saved.keys.map((k) => "seed ${k.$1} #${k.$2}").join(" and ")}'),
        if (ui.showGallery) ...[
          for (int row = first; row < last; row += 3)
            Row(
              spacing: 3,
              children: [
                for (int i = row; i < row + 3; i++)
                  if (i < last) thumb(i) else const Expanded(child: SizedBox.shrink()),
              ],
            ),
          if (total > 12)
            bar([
              tool('Previous page', first > 0 ? () => select(first - 1) : null),
              tool('Next page', last < total ? () => select(last) : null),
            ]),
        ],
      ],
      bar([
        if (ui.run == null)
          action('Check 100 seeds', recipe.issues.isEmpty ? () => _inspectSeeds(recipe) : null)
        else
          tool('Stop checks', () => setState(() => ui.run = null)),
        if (identical(pack, ui.checkSource) && ui.decay == ui.checkDecay)
          label('${ui.checked} checked · ${ui.checks.length} flagged', size: 12),
      ]),
      hint(
        'Checks sketch #0 for empty, clipped or disconnected shapes. Noise is approximate. Separate pieces can be intentional.',
      ),
      if (identical(pack, ui.checkSource) && ui.decay == ui.checkDecay)
        for (final e in ui.checks.entries)
          rowItem(
            'Inspect seed ${e.key}',
            () => setState(() {
              ui.previewSeed = e.key;
              ui.through = null;
              ui.isolated = false;
              modelIndex = 0;
            }),
            text: '${e.key} · ${e.value}',
          ),
    ], gap: 5);
  }
}
