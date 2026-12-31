part of 'studio.dart';

class _ObjectTrial extends StatefulWidget {
  final _Studio app;
  final String owner, object;
  final Model? model;

  /// The variant that is shown. Null where the object has only one.
  final int? variant;

  /// Whether only [variant] is placed at first.
  final bool single;
  final double width, height;
  const _ObjectTrial(
    this.app,
    this.owner,
    this.object,
    this.model,
    this.width,
    this.height, {
    this.variant,
    this.single = false,
    super.key,
  });
  @override
  State<_ObjectTrial> createState() => _ObjectTrialState();
}

class _ObjectTrialState extends State<_ObjectTrial> {
  _Studio get app => widget.app;
  String chance = '0.1',
      density = '${IrisObjectPlacement.density}',
      spacing = '${IrisObjectPlacement.separation}',
      shift = '${IrisObjectTranslate.y}',
      mode = IrisObjectPlacement.mode,
      mirror = IrisObjectPlacement.mirror;
  String tab = 'Placed';
  late bool single = widget.single;
  String get object => single ? '${widget.object}#${widget.variant}' : widget.object;
  late String anchor = app.index.caveBiomes.contains(widget.owner) ? 'In caves' : 'Ground';
  String stands = IrisObjectPlacement.caveAnchorMode, lowest = '${IrisHeadroom.min}', highest = '${IrisHeadroom.max}';
  bool get caves => anchor == 'In caves' || mode == 'CEILING_HANG';
  bool waterloggable = false;
  late final RegionGrid grid = app.regionGrid;
  late final int cx = grid.start(app.cx), cz = grid.start(app.cz);
  late final worldSeed = app.seed;
  late final source = app.pack;
  Pack? original;
  int? cut;
  ObjectPlacement? trial;
  String? issue;
  LiveRegion? before, after;
  RegionDifference? difference;
  int revision = 0, fit = 0;
  SliceCamera? camera;
  bool comparing = false, focusing = false;
  bool get stale => app.history?.current != source;

  @override
  void initState() {
    super.initState();
    update();
  }

  @override
  void dispose() {
    revision++;
    before?.dispose();
    after?.dispose();
    super.dispose();
  }

  LiveRegion worker() =>
      LiveRegion(app.host.createBiomeWorker(), refresh, app.sketches);

  void sampleOriginal() {
    (before ??= worker()).follow(original!, worldSeed, cx, cz);
    settle();
  }

  void refresh() {
    if (!mounted) return;
    setState(() {});
    settle();
  }

  /// Compares the regions once both are there. A region that was seen before arrives without a refresh.
  void settle() {
    if (!comparing &&
        difference == null &&
        before?.ready == true &&
        after?.ready == true &&
        trial != null) {
      compare();
    }
  }

  Future<void> compare() async {
    final id = revision;
    bool current() => mounted && revision == id;
    comparing = true;
    try {
      final result = await RegionDifference.compare(
        before!.area!,
        after!.area!,
        current,
      );
      if (!current()) return;
      setState(() => difference = result);
      if (focusing) focus();
    } on FormatException catch (error) {
      if (current()) setState(() => issue = error.message);
    } finally {
      if (current()) comparing = false;
    }
  }

  void update() {
    revision++;
    comparing = false;
    difference = null;
    issue = null;
    try {
      if (original == null) {
        final baseline = terrainSource(source, widget.owner);
        cut = app.host.hasEngine ? terrainRoofCut(baseline) : null;
        original = baseline;
      }
      final distance = int.tryParse(spacing) ?? -1;
      trial = ObjectPlacement(
        source,
        widget.owner,
        object,
        chance: double.tryParse(chance) ?? double.nan,
        density: distance > 0 ? 1 : int.tryParse(density) ?? 0,
        separation: distance,
        shift:
            int.tryParse(shift) ?? IrisObjectTranslate.yRange.max.toInt() + 1,
        mode: mode,
        underwater: mode != 'CEILING_HANG' && anchor == 'Underwater',
        onwater: mode != 'CEILING_HANG' && anchor == 'On water',
        waterloggable:
            mode != 'CEILING_HANG' && anchor != 'Underwater' && waterloggable,
        inCave: caves,
        caveAnchor: stands,
        headroomMin: int.tryParse(lowest) ?? 0,
        headroomMax: int.tryParse(highest) ?? 0,
        mirror: mirror,
      );
      (after ??= worker()).follow(trial!.preview, worldSeed, cx, cz);
      settle();
    } on FormatException catch (e) {
      trial = null;
      issue = e.message;
    }
  }

  void edit(void Function() write) => setState(() {
    focusing = false;
    write();
    tab = 'Placed';
    update();
  });

  void apply() {
    final placement = trial;
    if (placement == null || stale) return;
    app.change(() => app.history!.edit(placement.draft));
    app.closePanel();
    app.openResource(widget.owner, trail: ['objects', placement.index]);
  }

  void focus() {
    if (difference == null) {
      setState(() {
        focusing = true;
        sampleOriginal();
      });
      return;
    }
    focusing = false;
    final point = difference?.nearest;
    final area = after?.area;
    if (point == null || area == null) return;
    final limits = area.limits;
    SliceRange around(int center, SliceRange limit, int low, int high) =>
        (math.max(limit.$1, center - low), math.min(limit.$2, center + high));
    final size = widget.model?.size;
    final radius = math.max(
      16,
      math.max(size?.width ?? 0, size?.depth ?? 0) + 4,
    );
    final box = (
      x: around(point.x, limits.x, radius, radius),
      y: around(point.y, limits.y, math.max(16, (size?.height ?? 0) + 5), 12),
      z: around(point.z, limits.z, radius, radius),
    );
    setState(() {
      camera = SliceCamera(
        yaw: camera?.yaw ?? math.pi * .25,
        pitch: camera?.pitch ?? .58,
        bounds: box,
        limits: limits,
        pivot: box,
        axis: 'Y',
        section: false,
        x: cx,
        z: cz,
      );
      tab = 'Placed';
      fit++;
    });
  }

  Widget field(
    String name,
    String text,
    void Function(String) write,
    String tip,
  ) => Row(
    children: [
      Expanded(
        child: Tooltip(message: tip, child: label(name, size: 12)),
      ),
      SizedBox(
        width: 106,
        child: _FieldFrame(
          TextInput(
            key: ValueKey(name),
            name: name,
            fullWidth: true,
            borderless: true,
            placeholder: name,
            value: text,
            size: ComponentSize.sm,
            onChanged: (value) => edit(() => write(value)),
          ),
        ),
      ),
    ],
  );

  /// A picker would close this panel and lose what was typed in it.
  List<Widget> values(String title, String value, List<String> names, void Function(String) write) => <Widget>[
    app.group(title),
    bar(<Widget>[
      for (final String name in names)
        tool(name, () => edit(() => write(name)), active: value == name, tab: true, padding: 5),
    ], gap: 2),
  ];

  Widget settings() {
    final separated = (int.tryParse(spacing) ?? 0) > 0;
    final Choices modes = app.choicesOf('biomes', <dynamic>[
      'objects',
      0,
      'mode',
    ]);
    return inset(
      stack([
        if (widget.variant case final int variant)
          ...values('Variants', single ? '#$variant' : 'All', <String>['All', '#$variant'], (String next) => single = next != 'All'),
        app.group('Distribution'),
        field(
          'Chance per chunk',
          chance,
          (v) => chance = v,
          '0 skips the chunk and 1 always attempts placement.',
        ),
        field(
          'Spacing',
          spacing,
          (v) => spacing = v,
          'Minimum distance in blocks between origins. Set 0 to use density.',
        ),
        if (!separated)
          field(
            'Density per chunk',
            density,
            (v) => density = v,
            'Attempts in each accepted chunk.',
          )
        else
          hint('Spacing allows one candidate per chunk.'),
        app.rule(),
        field(
          'Y offset',
          shift,
          (v) => shift = v,
          'Move the object up or down by up to ${IrisObjectTranslate.yRange.max} blocks.',
        ),
        app.rule(),
        ...values('Mirror', mirror, IrisEnums.ObjectMirror, (String next) => mirror = next),
        app.rule(),
        if (mode != 'CEILING_HANG') ...[
          ...values(
            'Surface',
            anchor,
            const <String>['Ground', 'On water', 'Underwater', 'In caves'],
            (String next) => anchor = next,
          ),
          if (anchor != 'Underwater')
            _switch(
              label: 'Fill emptied space with water',
              value: waterloggable,
              onChanged: (v) => edit(() => waterloggable = v),
            ),
        ],
        if (caves) ...[
          if (mode != 'CEILING_HANG')
            ...values('Stands on', stands, IrisEnums.IrisCaveAnchorMode, (String next) => stands = next),
          field('Lowest headroom', lowest, (String v) => lowest = v, 'Open height from the cave floor to its ceiling'),
          field('Highest headroom', highest, (String v) => highest = v, 'Open height from the cave floor to its ceiling'),
        ],
        if (shift != '0' && mode.endsWith('STILT'))
          hint('Stilts extend from the shifted base.'),
        if (issue != null) hint(issue!),
        if (stale)
          hint(
            'The draft changed. Reopen placement to use the latest version.',
          ),
        app.rule(),
        app.group('Placement mode'),
        for (final Choice choice in modes.items)
          app.rowItem(
            choice.key,
            () => edit(() => mode = choice.key),
            active: mode == choice.key,
            tip: choice.detail,
          ),
      ], gap: 5),
      x: 10,
      y: 6,
    );
  }

  Widget viewport(double height) {
    final instance = tab == 'Original' ? before : after;
    final area = instance?.area;
    final error = instance?.error;
    final model = tab == 'Object' ? widget.model : null;
    if (model == null && instance == null && issue != null) {
      return _RegionLoader(issue!, height, failed: true);
    }
    if (model == null && error != null) {
      return scroll(inset(app.problemLine(error, instance!.problem)), height);
    }
    if (model == null && area == null) {
      return _RegionLoader(instance?.status ?? 'Loading terrain', height);
    }
    return _TerrainView(
      key: ValueKey((fit, model != null)),
      model: model,
      area: model == null ? area : null,
      live: model == null ? instance : null,
      initial: model == null ? cut : null,
      savedCamera: model == null ? camera : null,
      saveCamera: model == null ? (value) => camera = value : null,
      atlas: app.widget.atlas,
      height: height,
      caption: 'Placement preview',
      example: false,
      minimal: true,
      save: app.saveAs('placement'),
    );
  }

  Widget scene(double height) {
    final session = tab == 'Original' ? before : after;
    final result = difference;
    final point = result?.nearest;
    final detail = tab == 'Object'
        ? 'Selected model'
        : (tab == 'Placed' && issue != null)
        ? 'Last valid preview'
        : session?.status ?? '';
    final note = issue != null
        ? 'Check placement settings'
        : result != null
        ? result.blocks == 0
              ? 'No blocks changed in this region'
              : '${counted(result.blocks, 'changed block')}  ·  ${counted(result.columns, 'column')}'
        : comparing
        ? 'Comparing blocks…'
        : before == null
        ? 'Not compared with the original'
        : before!.error == null
        ? 'Waiting for both regions…'
        : 'Original not available';
    return stack([
      Row(
        children: [
          for (final name in [
            'Placed',
            if (original != null) 'Original',
            if (widget.model != null) 'Object',
          ])
            tool(
              name,
              () => setState(() {
                tab = name;
                if (name == 'Original') sampleOriginal();
              }),
              tab: true,
              active: tab == name,
              padding: 6,
            ),
          const Expanded(child: SizedBox()),
          if (session?.error != null && session?.input != null)
            tool(
              'Retry placement preview',
              () => setState(() {
                session!.follow(
                  session.input!.pack,
                  worldSeed,
                  cx,
                  cz,
                  force: true,
                );
              }),
              icon: ArcaneIcon.refreshCw,
            ),
          tool(
            'Focus changed blocks',
            original == null || issue != null || result != null && point == null
                ? null
                : focus,
            icon: ArcaneIcon.focus,
            active: focusing,
            tip: point == null
                ? null
                : 'Changed blocks at X ${point.x}   Y ${point.y}   Z ${point.z}',
          ),
          tool(
            'Fit region',
            () => setState(() {
              camera = null;
              before?.terrainSlice = null;
              after?.terrainSlice = null;
              fit++;
            }),
            icon: ArcaneIcon.maximize,
          ),
        ],
      ),
      app.rule(),
      Container(color: app.paint.editor, child: viewport(height - 96)),
      inset(
        stack([
          label(detail, size: 11, muted: true),
          Tooltip(
            message: 'Differences include effects on other generated features.',
            child: label(note, size: 12),
          ),
        ], gap: 5),
        x: 8,
        y: 5,
      ),
    ], gap: 3);
  }

  @override
  Widget build(BuildContext context) {
    final h = widget.height;
    final wide = widget.width >= 760 && h >= 420;
    final body = math.max(120.0, h - 86);
    final header = Row(
      children: [
        Expanded(
          child: label(
            '$object   →   ${widget.owner}',
            mono: true,
            size: 12,
          ),
        ),
        if (widget.width >= 525)
          label(
            '${grid.name(grid.at(cx * 16), grid.at(cz * 16))}   ·   Seed $worldSeed',
            size: 11,
            muted: true,
          ),
      ],
    );
    final actions = Row(
      children: [
        const Expanded(child: SizedBox()),
        action('Cancel', app.closePanel, quiet: true),
        action(
          'Add placement',
          trial == null || stale ? null : apply,
          primary: true,
        ),
      ],
    );
    if (!wide) {
      return scroll(
        stack([header, scene(392), settings(), actions], gap: 6),
        h,
      );
    }
    return stack([
      header,
      app.rule(),
      Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(child: scene(body)),
          Container(width: 1, height: body, color: app.paint.divider),
          SizedBox(
            width: 300,
            child: scroll(settings(), body, id: 'placement-controls'),
          ),
        ],
      ),
      app.rule(),
      actions,
    ], gap: 5);
  }
}
