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
    return stack([
      if (recipe.issues.isEmpty && models.isNotEmpty) ...[
        bar([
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
