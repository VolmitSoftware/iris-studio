part of 'studio.dart';

Widget drawRecipe(State<Studio> studio, double w, double h) => (studio as _Studio).recipeDesign(w, h);

class _DesignerState {
  final parents = RecipeParents();
  final brushes = <int,_StencilMode>{};

  /// Whether twelve variants are under the picture instead of four.
  bool gallery = false;
  int checked = 0;
  final checks = <int,String>{};
  Object? run;
  Pack? checkSource;
  final fields = _RecipeFields();
  WarpSliderEdits sliders = WarpSliderEdits();
  bool graph = false, materialGraph = false;
  (int, int, int)? picked;
  int? painting;
  bool erase = false, highlight = false, handles = false;
  String handle = '';
  Growth? sketch;
  int? sketchIndex;
  String stage = '';
  final layout = _RecipeLayout();
  String resource = '', node = '', section = 'Part';
  final collapsed = <String>{}, locked = <String>{};
  bool isolated = false, exact = false, clipped = false;
  int? previewSeed, through;
  final values = <int,Map<String,double>>{};
  double? decay, checkDecay;
  int offset = 0;

  /// The digit of a hand whose own settings are open: 0 is the thumb, -1 none.
  int digit = -1;
  String? signature;
  final Map<(List<Model>, int), Pixels> icons = <(List<Model>, int), Pixels>{};

  /// Every kind of part, as it looks when it is added.
  final Map<(Atlas, String), Pixels> kinds = <(Atlas, String), Pixels>{};

  /// Lets go of the part that the mouse drags, if there is one.
  void Function()? letGo;

  /// The last reason why a part did not move.
  String refused = '';

  /// The move that made a version of the pack, for undo and redo. Only the history keeps versions alive.
  final Expando<({WeakReference<Pack> before, String file, PartMove move})> moves =
      Expando<({WeakReference<Pack> before, String file, PartMove move})>();

  /// Keeps the same parts chosen and folded when [move] changes their keys.
  void follow(PartMove move) {
    node = move.follow(node) ?? '';
    final List<String> folds = <String>[for (final String key in collapsed) ?move.follow(key)];
    collapsed
      ..clear()
      ..addAll(folds);
  }

  void followRevision(Pack before, Pack after) {
    for (final (Pack made, Pack old, bool undo) in <(Pack, Pack, bool)>[(before, after, true), (after, before, false)]) {
      if (moves[made] case (before: final WeakReference<Pack> from, :final String file, :final PartMove move)) {
        if (identical(from.target, old) && file == resource) return follow(undo ? move.back : move);
      }
    }
  }

  void reset(String file) {
    node = '';
    fields.clear();
    painting = null;
    picked = null;
    highlight = handles = erase = false;
    sketch = null;
    sketchIndex = null;
    handle = '';
    gallery = false;
    parents.saved.clear();
    brushes.clear();
    checks.clear();
    run = null;
    checkSource = null;
    sliders = WarpSliderEdits();
    graph = materialGraph = false;
    stage = '';
    layout.reset();
    resource = file;
    section = 'Part';
    collapsed.clear();
    locked.clear();
    isolated = exact = clipped = false;
    through = null;
    values.clear();
    previewSeed = decay = null;
    offset = 0;
    digit = -1;
    signature = null;
    icons.clear();
  }
}

extension _Designer on _Studio {
  void recipeEdit(void Function(Recipe) fn) {
    mutate((root) => fn(Recipe(root)));
  }

  /// The settings beside the picture. Without a part there is none to show.
  Widget _recipeSettings(Recipe recipe, RecipePart? selected, ObjectGraph? graph, {required bool narrow}) {
    final _DesignerState ui = designer;
    final List<String> sections = <String>[if (selected != null) 'Part', 'Materials', 'Params', 'Themes', 'Variants'];
    final String section = sections.contains(ui.section) ? ui.section : sections.first;
    return stack(<Widget>[
      if (previewDetached && graph == null && selected != null) bar(objectTools()),
      tabLine(<Widget>[
        for (final String name in sections)
          tool(
            name,
            () => setState(() {
              ui.section = name;
              objectUI.material = '';
            }),
            active: section == name,
            tab: true,
            padding: narrow ? 4 : 7,
            size: narrow ? 12 : 13,
          ),
      ]),
      if (ui.picked != null && !ui.exact && section == 'Part') ..._blockTrace(recipe),
      switch (section) {
        'Materials' => recipeMaterials(recipe),
        'Params' => recipeParams(recipe),
        'Themes' => recipeThemes(recipe),
        'Variants' => variationSettings(recipe),
        _ => graph != null ? _graphTools(graph, selected!) : partInspector(recipe, selected!),
      },
    ], gap: 7);
  }

  Widget recipeDesign(double w, double h) {
    if (comparing) return objectCompare(w, h);
    final _DesignerState ui = designer;
    final (Recipe recipe, RecipePart? selected) = openRecipe();
    final ObjectGraph? graph = ui.graph && selected != null
        ? ObjectGraph(recipe, materials: ui.materialGraph, drawn: ui.exact ? const {} : ui.values[modelIndex] ?? const {})
        : null;
    if (graph != null && !graph.nodes.containsKey(ui.stage)) ui.stage = '';
    final bool narrow = w < 890;
    if (ui.painting != null &&
        (ui.stage != 'warp${ui.painting}' || ui.painting! >= recipe.warps.length || recipe.warps[ui.painting!]['mask'] == null)) {
      ui.painting = null;
    }
    final Widget detail = _recipeSettings(recipe, selected, graph, narrow: narrow);
    if (selected == null) {
      return splitView(w, h, inset(partChoices(null), y: 10), detail, width: 396, keepScene: true, id: 'recipe-$path-empty');
    }
    if (graph != null) return _graphWorkspace(graph, selected, detail, w, h);
    final Widget tree = partList(recipe, selected, narrow ? null : h);
    final Widget scene = inset(recipeScene(recipe, math.max(205, h - 330)), x: 10);
    if (narrow) return splitView(w, h, scene, stack(<Widget>[tree, detail]), width: 360);
    final double treeWidth = paneWidth('Parts list', 210, 183, w - 660);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Container(width: treeWidth - 6, height: h, color: paint.inset, child: tree),
        paneDivider('Parts list', treeWidth, h, 183, w - 660, left: true),
        Expanded(
          child: splitView(
            w - treeWidth,
            h,
            scene,
            detail,
            width: 396,
            id: 'recipe-$path-${ui.node}-${ui.section}',
          ),
        ),
      ],
    );
  }
}
