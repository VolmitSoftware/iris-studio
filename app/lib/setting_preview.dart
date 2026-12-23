part of 'studio.dart';

/// A proposed value is local to the inspector. Neither the map nor the
/// generator preview writes a draft, changes the world seed or starts Iris.
class _SettingPreview extends StatefulWidget {
  final _Cursor cursor;
  final dynamic field;
  final SettingScale scale;
  final num value;
  final int seed;
  final Pack source;
  final double? expanded;
  final num? initial;
  const _SettingPreview(
    this.cursor,
    this.field,
    this.scale,
    this.value,
    this.seed,
    this.source, {
    this.expanded,
    this.initial,
    super.key,
  });

  @override
  State<_SettingPreview> createState() => _SettingPreviewState();
}

class _SettingPreviewState extends State<_SettingPreview> {
  num? updated;
  Raster? before, after;
  String? error;
  LatestSketch<Raster> _current = LatestSketch<Raster>(), _changed = LatestSketch<Raster>();

  String? get layer {
    final c = widget.cursor, key = widget.field;
    if (c.type == 'generators' &&
        const ['opacity', 'zoom', 'octaves', 'exponent'].contains(key)) {
      return 'NOISE';
    }
    if (c.trail.isEmpty) {
      if (c.type == 'dimensions') {
        return switch (key) {
          'continentZoom' || 'landChance' => 'CONTINENT',
          'biomeZoom' => 'BIOME_LAND',
          'regionZoom' => 'REGION',
          _ => null,
        };
      }
      if (c.type == 'regions') {
        return switch (key) {
          'landBiomeZoom' => 'BIOME_LAND',
          'seaBiomeZoom' => 'BIOME_SEA',
          'caveBiomeZoom' => 'CAVE_LAND',
          _ => null,
        };
      }
      if (c.type == 'biomes' && key == 'childShrinkFactor') {
        return c.app.inspector.index(widget.source).caveBiomes.contains(c.path) ? 'CAVE_LAND' : 'BIOME_LAND';
      }
    }
    if (c.type == 'dimensions' &&
        c.trail.length == 1 &&
        (c.trail.first == 'hydrology' && key == 'density' ||
            c.trail.first == 'hydrologyPolicy' &&
                ['pondDensity', 'rainfall'].contains(key))) {
      return 'RIVER';
    }
    return null;
  }

  int _revision = 0;

  SketchJob<Raster> draw(num v) {
    final c = widget.cursor;
    final sketches = c.app.sketches;
    _revision = c.app.noiseAtlas.revision;
    final size = widget.expanded == null ? 120 : 320;
    final doc = withSetting(c.document, [...c.trail, widget.field], v);
    if (layer == 'NOISE') {
      final SketchJob<NoiseGrid> job = sketches.noise(
          widget.source, widget.seed, NoiseRequest(c.path, size: size), override: doc);
      return SketchJob<Raster>(job.result.then((NoiseGrid grid) => grid.image()), job.cancel);
    }
    final String region = switch (c.type) {
      'regions' => loadKey(c.path),
      'biomes' => homeOf(c.app.inspector.index(widget.source), loadKey(c.path)).region,
      _ => '',
    };
    final SketchJob<WorldMap> job = sketches.map(
      widget.source,
      widget.seed,
      MapRequest(
        layer!,
        region: region.isEmpty ? null : region,
        size: size,
        scale: (layer == 'RIVER' ? 1080 : 1920) / size,
        borders: layer == 'REGION',
        water: layer == 'RIVER',
      ),
      overrides: {c.type == 'dimensions' ? widget.source.dimension : c.path: doc},
    );
    return SketchJob<Raster>(job.result.then((WorldMap map) => map.image), job.cancel);
  }

  void schedule() {
    if (layer == null) return;
    void fail(Object problem) => setState(() => error = problem is SketchStopped
        ? '$problem'
        : 'Sketch unavailable for this resource. Check the linked settings in Design.');
    if (before == null && !_current.busy) {
      _current.ask(() => draw(widget.value), (Raster image) => setState(() {
        before = image;
        error = null;
      }), fail);
    }
    final candidate = updated;
    if (candidate == null || candidate == widget.value) {
      after = null;
      return;
    }
    _changed.ask(() => draw(candidate), (Raster image) {
      if (updated == null || updated == widget.value) return;
      setState(() {
        after = image;
        error = null;
      });
    }, fail);
  }

  @override
  void initState() {
    super.initState();
    updated = widget.initial;
    schedule();
  }

  @override
  void didUpdateWidget(_SettingPreview oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.expanded != widget.expanded ||
        oldWidget.source != widget.source ||
        oldWidget.seed != widget.seed ||
        oldWidget.value != widget.value ||
        layer == 'NOISE' && _revision != widget.cursor.app.noiseAtlas.revision) {
      updated = null;
      before = after = null;
      error = null;
      _current.close();
      _changed.close();
      _current = LatestSketch<Raster>();
      _changed = LatestSketch<Raster>();
      schedule();
    }
  }

  @override
  void dispose() {
    _current.close();
    _changed.close();
    super.dispose();
  }

  void stage(num? n) {
    setState(() => updated = n);
    schedule();
  }

  @override
  Widget build(BuildContext context) {
    final scale = widget.scale, current = widget.value;
    final c = widget.cursor;
    final v = updated ?? current;
    final out = v < scale.low || v > scale.high;
    final changed =
        updated != null && (updated != current || !c.has(widget.field));
    final caption = switch (layer) {
      'NOISE' => 'Noise',
      'RIVER' => 'Water',
      'BIOME_LAND' => 'Land biomes',
      'BIOME_SEA' => 'Sea biomes',
      'CAVE_LAND' => 'Cave biomes',
      'REGION' => 'Regions',
      _ => 'Land and water',
    };
    final side = widget.expanded ?? 102;
    Widget tile(String title, Raster? image) => Expanded(
      child: stack([
        label(title, size: 11, muted: true),
        Container(
          height: side,
          color: c.app.paint.inset,
          child: Center(
            child: image == null
                ? label('…', muted: true)
                : picture(
                    image,
                    width: side,
                    height: side,
                    alt: '$title $caption sketch',
                  ),
          ),
        ),
      ], gap: 4),
    );
    return stack([
      Row(
        children: [
          Expanded(
            child: label(
              scale.suggested ? 'Suggested range' : 'Range',
              bold: true,
              size: 12,
            ),
          ),
          label(
            scale.display(v),
            mono: true,
            size: 12,
            color: c.app.paint.link,
          ),
        ],
      ),
      if (out)
        hint(
          'The current value falls outside this range. Use the field for an exact value.',
        ),
      Slider(
        label: 'Adjust value',
        min: scale.low.toDouble(),
        max: scale.high.toDouble(),
        value: v.clamp(scale.low, scale.high).toDouble(),
        onChanged: (n) => stage(scale.fromSlider(n)),
      ),
      Row(
        children: [
          label(scale.display(scale.low), muted: true, size: 11, mono: true),
          const Spacer(),
          label(scale.display(scale.high), muted: true, size: 11, mono: true),
        ],
      ),
      if (scale.examples.isNotEmpty)
        bar([
          for (final e in scale.examples.entries)
            tool(
              e.key,
              () => stage(e.value),
              active: e.value == v,
              padding: 6,
              tip: '${e.key} · ${scale.display(e.value)}',
            ),
        ], gap: 3),
      if (layer != null) ...[
        c.app.rule(),
        if (error != null)
          hint(error!)
        else ...[
          Row(
            children: [
              Expanded(
                child: label(
                  '$caption sketch   ·   Seed ${widget.seed}',
                  muted: true,
                  size: 11,
                ),
              ),
              if (widget.expanded == null)
                tool(
                  'Expand comparison',
                  () {
                    final cursor = widget.cursor,
                        field = widget.field,
                        seed = widget.seed,
                        original = widget.source,
                        staged = updated;
                    cursor.app.panel(
                      'Compare ${words('$field').toLowerCase()}',
                      (w, h) => scroll(
                        _SettingPreview(
                          cursor,
                          field,
                          scale,
                          current,
                          seed,
                          original,
                          expanded: math.min(310.0, (w - 6) / 2),
                          initial: staged,
                        ),
                        h,
                      ),
                    );
                  },
                  icon: ArcaneIcon.maximize,
                  height: 22,
                  padding: 3,
                ),
            ],
          ),
          Row(
            spacing: 6,
            children: [tile('Current', before), tile('Preview', after ?? before)],
          ),
        ],
      ],
      if (changed) ...[
        label(
          '${c.has(widget.field) ? current : "Default $current"}  →  $v',
          mono: true,
          size: 12,
          wrap: true,
        ),
        bar([
          action('Apply value', () {
            c.app.closePanel();
            c.put(widget.field, v);
          }, primary: true),
          tool('Discard', () => stage(null)),
        ]),
      ] else if (!c.has(widget.field))
        bar([
          action('Add setting', () {
            c.app.closePanel();
            c.put(widget.field, current);
          }, primary: true),
        ]),
    ], gap: 6);
  }
}
