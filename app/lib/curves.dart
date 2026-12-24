part of 'studio.dart';

class _CurveGraph {
  final dynamic data;
  double min = 0, max = 1;
  late final Pixels pixels;
  _CurveGraph(this.data, bool dark, {_CurveGraph? bounds, int? active, Map<String, double> params = const <String, double>{}}) {
    const width = 576, height = 180;
    final canvas = opaqueCanvas(width, height, dark ? 0x1e1f22 : 0xf7f8fa);
    final int grid = dark ? 0x3a3c41 : 0xdcdfe2;
    final stroke = dark
        ? im.ColorRgb8(87, 143, 255)
        : im.ColorRgb8(49, 95, 189);
    for (var x = 0; x < width; x += 48) {
      fillOpaque(canvas, x, 0, x, height - 1, grid);
    }
    for (var y = 0; y < height; y += 30) {
      fillOpaque(canvas, 0, y, width - 1, y, grid);
    }
    // Draw straight segments through the actual keyframes. Sampling a
    // piecewise linear curve loses narrow peaks and re-sorts it per sample.
    final keys = <(double, double)>[
      if (data is List)
        for (final p in (data as List).whereType<List>())
          if (p.length == 2 &&
              p.first is num &&
              p.first.isFinite &&
              (p.last is Json || p.last is num && p.last.isFinite))
            ((p.first as num).toDouble(), recipeValue(p.last, 0, fallback: 0, params: params)),
    ]..sort((a, b) => a.$1.compareTo(b.$1));
    final samples = <(double, double)>[
      if (keys.isNotEmpty) ...[
        if (keys.first.$1 > 0) (0, keys.first.$2),
        ...keys,
        if (keys.last.$1 < 1) (1, keys.last.$2),
      ] else
        for (int i = 0; i <= 144; i++) (i / 144, recipeValue(data, i / 144, fallback: 0, params: params)),
    ];
    for (final (_, v) in samples) {
      min = math.min(min, v);
      max = math.max(max, v);
    }
    if (bounds != null) {
      min = bounds.min;
      max = bounds.max;
    }
    int y(double value) =>
        ((1 - (value - min) / (max - min)) * 164 + 8).round().clamp(0, 179);
    int x(double at) => (8 + 560 * at).round().clamp(0, 575);
    for (var i = 1; i < samples.length; i++) {
      final x1 = x(samples[i - 1].$1), y1 = y(samples[i - 1].$2);
      final x2 = x(samples[i].$1), y2 = y(samples[i].$2);
      final steep = (y2 - y1).abs() > (x2 - x1).abs();
      for (var offset = -1; offset <= 1; offset++) {
        final dx = steep ? offset : 0, dy = steep ? 0 : offset;
        im.drawLine(
          canvas,
          x1: x1 + dx,
          y1: y1 + dy,
          x2: x2 + dx,
          y2: y2 + dy,
          color: stroke,
          antialias: true,
        );
      }
    }
    for (final (i, p) in keys.indexed) {
      im.fillCircle(
        canvas,
        x: x(p.$1),
        y: y(p.$2),
        radius: i == active ? 8 : 6,
        color: stroke,
      );
      im.fillCircle(
        canvas,
        x: x(p.$1),
        y: y(p.$2),
        radius: 3,
        color: im.ColorRgb8(255, 255, 255),
      );
    }
    pixels = Pixels.of(canvas);
  }

  double position(double px, double w) =>
      ((px / w * 576 - 8) / 560).clamp(0.0, 1.0);
  double value(double py, double w) =>
      max - ((py / w * 576 - 8) / 164).clamp(0.0, 1.0) * (max - min);

  int? hit(double px, double py, double w) {
    int? nearest;
    double distance = 14 * 14;
    for (final (i, p) in (data as List).indexed) {
      if (p[1] is! num) continue;
      final dx = (8 + 560 * p[0]) * w / 576 - px;
      final dy = (8 + 164 * (max - p[1]) / (max - min)) * w / 576 - py;
      final d = dx * dx + dy * dy;
      if (d <= distance) {
        distance = d;
        nearest = i;
      }
    }
    return nearest;
  }
}

String _curveKind(dynamic v) => v is List
    ? v.firstOrNull is num || v.firstOrNull is Json
          ? 'Range'
          : 'Keyframes'
    : v is Json
    ? v.containsKey('param')
          ? 'Param'
          : v.containsKey('shape')
          ? 'Curve'
          : 'Min and max'
    : 'Constant';

/// A number, or how it is written, in a few words.
String valueText(dynamic value) => switch (value) {
  final num number => '${plain(number)}',
  {'param': final String param} => <String>[
    param,
    if (value['times'] case final Object times when times != 1) '× ${valueText(times)}',
    if (value['plus'] case final num plus when plus < 0) '− ${plain(-plus)}'
    else if (value['plus'] case final Object plus when plus != 0) '+ ${valueText(plus)}',
    if ((value['min'] ?? value['max']) != null) _bounds(value['min'], value['max']),
  ].join(' '),
  {'min': final Object min, 'max': final Object max} => '${valueText(min)} to ${valueText(max)}',
  [final Object min, final Object max] when min is! List => '${valueText(min)} to ${valueText(max)}',
  _ => _curveKind(value),
};

String _bounds(Object? min, Object? max) => min == null
    ? 'up to $max'
    : max == null
    ? 'from $min'
    : '$min to $max';

const List<String> _valueForms = <String>['Constant', 'Range', 'Min and max', 'Keyframes', 'Param', 'Curve'];

extension _Curves on _Studio {
  /// The params that numbers of the open file can follow, or null where Iris has none.
  List<Json>? get params => widget.schemas.property(widget.schemas.root(fileType), 'params').isEmpty
      ? null
      : Recipe(document.value as Json).params;

  void curveEditor(
    String name,
    dynamic original,
    void Function(dynamic) commit, {
    List<Json>? params,
    List<String> forms = _valueForms,
    void Function()? back,
  }) {
    var draft = Schemas.copy(original);
    final List<Json> usable = params ?? this.params ?? const <Json>[];
    final List<String> names = <String>[for (final Json param in usable) '${param['name']}'];
    final Map<String, double> usual = Recipe(<String, dynamic>{'params': usable}).usualParams;
    int? moving;
    _CurveGraph? bounds;
    late List before;
    late void Function() show;
    void update(dynamic v) => setPanel(() {
      moving = null;
      bounds = null;
      draft = v;
    });
    void switchMode(String mode) {
      final v = recipeValue(draft, 0, fallback: 0, params: usual),
          end = recipeValue(draft, 1, fallback: 0, params: usual);
      if (mode == _curveKind(draft)) return;
      update(switch (mode) {
        'Keyframes' => <dynamic>[
          <dynamic>[0, v],
          <dynamic>[1, end],
        ],
        'Range' => <dynamic>[math.min(v, end), math.max(v, end)],
        'Min and max' => <String, dynamic>{
          'min': math.min(v, end),
          'max': math.max(v, end),
        },
        'Param' => <String, dynamic>{'param': names.first},
        'Curve' => <String, dynamic>{'shape': 'smooth', 'from': v, 'to': end},
        _ => v,
      });
    }

    /// A number inside the value, which can follow a param as well.
    Widget part(String title, dynamic value, void Function(dynamic) write, {
      bool inline = true,
      List<String> forms = const <String>['Constant', 'Param'],
    }) {
      void open(dynamic from) => curveEditor(
        title,
        from,
        (dynamic next) {
          write(next);
          show();
        },
        params: usable,
        forms: forms,
        back: show,
      );
      final bool follow = value is num && forms.contains('Param');
      final Object? next = !follow
          ? value
          : names.isEmpty
          ? null
          : <String, dynamic>{'param': names.first};
      return Row(
        spacing: 3,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: value is num
                ? inspectorField(title, value, write, decimal: true, inline: inline, live: true)
                : rowItem('Edit value of $title', () => open(value), text: title,
                    trailing: label(valueText(value), size: 12, color: paint.link)),
          ),
          if (next != null)
            tool(
              follow ? 'Use a param for $title' : 'Edit $title',
              () => open(next),
              icon: follow ? ArcaneIcon.variable : ArcaneIcon.pencil,
              padding: 4,
            ),
          if (value is! num)
            tool('Use a number for $title', () => write(recipeValue(value, 0, fallback: 0, params: usual)),
                icon: ArcaneIcon.x, padding: 4),
        ],
      );
    }

    show = () {
      panel(back == null ? 'Edit $name' : name, (w, h) {
        final mode = _curveKind(draft);
        final points = mode == 'Keyframes' && draft is List
            ? draft as List
            : null;
        final graph = _CurveGraph(draft, dark, bounds: bounds, active: moving, params: usual);
        final range = mode == 'Range' || mode == 'Min and max';
        final bool settled =
            recipeValue(draft, 0, fallback: 0, params: usual) == recipeValue(draft, 1, fallback: 0, params: usual) &&
            recipeValue(draft, .5, fallback: 0, params: usual) == recipeValue(draft, 1, fallback: 0, params: usual);
        final minKey = mode == 'Range' ? 0 : 'min',
            maxKey = mode == 'Range' ? 1 : 'max';
        final brokenRange = mode == 'Range' && draft.length != 2;
        final invalidRange =
            range &&
            (brokenRange ||
                draft[minKey] == null ||
                draft[maxKey] == null ||
                draft[minKey] is num && draft[maxKey] is num && draft[minKey] > draft[maxKey]);
        final invalidKeys =
            points != null &&
            (points.isEmpty ||
                points.indexed.any((entry) {
                  final (i, p) = entry;
                  return p is! List ||
                      p.length != 2 ||
                      p.first is! num ||
                      p.last is! num && p.last is! Json ||
                      p.first < 0 ||
                      p.first > 1 ||
                      i > 0 && points[i - 1].first >= p.first;
                }));
        final interactive = points != null && !invalidKeys;
        void move(double px, double py) {
          final i = moving;
          if (i == null || bounds == null || points == null) return;
          final t = double.parse(bounds!.position(px, w).toStringAsFixed(3));
          final v = double.parse(bounds!.value(py, w).toStringAsFixed(3));
          final low = i == 0 ? 0.0 : points[i - 1][0] + .001;
          final high = i == points.length - 1 ? 1.0 : points[i + 1][0] - .001;
          // Keep imported, closely spaced points reachable at their original precision.
          final next = low > high ? before[0] : t.clamp(low, high);
          if (points[i][0] == next && points[i][1] == v) return;
          setPanel(() => points[i] = <dynamic>[next, v]);
        }

        void pointAt(double x, double value) {
          final t = double.parse(x.clamp(0.0, 1.0).toStringAsFixed(3));
          final v = double.parse(value.toStringAsFixed(3));
          final existing = points!.indexWhere((p) => (p.first - t).abs() < .01);
          setPanel(() {
            if (existing < 0) {
              points.add(<dynamic>[t, v]);
            } else {
              points[existing][1] = v;
            }
            points.sort((a, b) => (a.first as num).compareTo(b.first));
          });
        }

        return scroll(
          stack([
            bar([
              for (final String form in forms)
                if (form != 'Param' || names.isNotEmpty || mode == form)
                  tool(form, () => switchMode(form), active: form == mode),
            ]),
            if (!range && mode != 'Constant' && (mode != 'Param' || !settled)) ...[
              SizedBox(
                width: w,
                height: w * 180 / 576,
                child: Surface(
                  graph.pixels,
                  w,
                  w * 180 / 576,
                  '$name curve',
                  pick: !interactive
                      ? null
                      : (px, py) =>
                            pointAt(graph.position(px, w), graph.value(py, w)),
                  dragStart: !interactive
                      ? null
                      : (px, py) {
                          final i = graph.hit(px, py, w);
                          if (i == null) return;
                          moving = i;
                          before = points[i];
                          bounds = graph;
                        },
                  dragUpdate: !interactive ? null : move,
                  dragEnd: !interactive
                      ? null
                      : (cancelled) {
                          final i = moving;
                          if (i == null) return;
                          setPanel(() {
                            if (cancelled) points[i] = before;
                            moving = null;
                            bounds = null;
                          });
                        },
                ).widget(),
              ),
              hint(
                'Start 0   ·   End 1   ·   Vertical range ${graph.min.toStringAsFixed(2)} to ${graph.max.toStringAsFixed(2)}',
              ),
            ],
            if (mode == 'Constant')
              inspectorField('Constant value', draft, update, decimal: true, live: true),
            if (brokenRange) ...[
              hint('A range needs two values.'),
              tool('Reset range', () => update(<dynamic>[0, 1])),
            ] else if (range) ...[
              part('Minimum value', draft[minKey] ?? 0, (n) => setPanel(() => draft[minKey] = n)),
              part('Maximum value', draft[maxKey] ?? 1, (n) => setPanel(() => draft[maxKey] = n)),
              if (invalidRange) hint('The maximum must be at least the minimum.'),
            ],
            if (points != null) ...[
              if (!invalidKeys)
                for (final (i, p) in points.indexed)
                  Row(
                    spacing: 6,
                    children: [
                      Expanded(
                        child: inspectorField(
                          'Position ${i + 1}',
                          p[0],
                          (v) => setPanel(() {
                            p[0] = v;
                            points.sort(
                              (a, b) => (a.first as num).compareTo(b.first),
                            );
                          }),
                          min: 0,
                          max: 1,
                          decimal: true,
                          inline: false,
                        ),
                      ),
                      Expanded(
                        child: part('Value ${i + 1}', p[1], (v) => setPanel(() => p[1] = v), inline: false),
                      ),
                      tool(
                        'Remove point ${i + 1}',
                        points.length <= 2
                            ? null
                            : () => setPanel(() => points.removeAt(i)),
                        icon: ArcaneIcon.x,
                      ),
                    ],
                  ),
              if (invalidKeys)
                hint(
                  'Each keyframe needs a unique position from 0 to 1 and a number.',
                ),
              bar([
                tool(
                  'Reset points',
                  () => update(
                    Schemas.copy([
                      [0, 1],
                      [1, 0],
                    ]),
                  ),
                ),
                if (!invalidKeys)
                  tool('Add midpoint', () {
                    double gap = 0, t = .5;
                    for (int i = 1; i < points.length; i++) {
                      final diff = (points[i][0] - points[i - 1][0]).toDouble();
                      if (diff > gap) {
                        gap = diff;
                        t = points[i - 1][0] + diff / 2;
                      }
                    }
                    pointAt(t, recipeValue(points, t, fallback: 0, params: usual));
                  }),
              ]),
            ],
            if (mode == 'Curve') ...[
              bar([
                for (final CurveShape shape in curveShapes)
                  tool(
                    shape.id,
                    () => setPanel(() => draft['shape'] = shape.id),
                    active: shape.id == '${draft["shape"]}'.toLowerCase(),
                  ),
              ]),
              for (final entry in <String, num>{
                'from': CurveValue.from,
                'to': CurveValue.to,
                for (final CurveShape shape in curveShapes)
                  if (shape.id == '${draft["shape"]}'.toLowerCase()) ...shape.parameters,
              }.entries)
                part(entry.key, draft[entry.key] ?? entry.value, (v) => setPanel(() => draft[entry.key] = v)),
            ],
            if (mode == 'Param') ...[
              bar([
                for (final String param in <String>{...names, '${draft['param']}'})
                  tool(param, () => setPanel(() => draft['param'] = param), active: param == draft['param']),
              ]),
              for (final (String key, String title, num usual) in const <(String, String, num)>[
                ('times', 'Times', 1),
                ('plus', 'Plus', 0),
              ])
                part(
                  title,
                  draft[key] ?? usual,
                  (v) => setPanel(() => v == usual ? draft.remove(key) : draft[key] = v),
                  forms: const <String>['Constant', 'Range', 'Min and max', 'Keyframes', 'Curve'],
                ),
            ],
            bar([
              action(
                'Apply $name',
                invalidRange || invalidKeys
                    ? null
                    : () {
                        closePanel();
                        commit(draft);
                      },
                primary: true,
              ),
              action('Cancel', dismissPanel, quiet: true),
            ]),
          ], gap: 7),
          h,
        );
      });
      dismiss = back;
    };
    show();
  }
}
