part of 'studio.dart';

class _Comparison {
  /// Whether a second model stands beside the open one.
  bool on = false;
  String left = '', right = '';
  final index = [0, 0];
  final samples = <String, Model>{};
  final exact = <String, List<Model>>{};
  Pack? source;
  (String, String)? requested;
  late final stats =
      Expando<({String dimensions, Map<String, int> materials})>();

  void invalidate() {
    requested = null;
    samples.clear();
    exact.clear();
    source = null;
  }

  int count(Pack pack, String file) {
    if (file.endsWith('.iob')) return 1;
    if (exact[file] case final models?) return models.length;
    return Recipe.variantsOf(pack.read(file));
  }
}

extension _Compare on _Studio {
  Model modelSample(String file, int variant) {
    if (file.endsWith('.iob')) return objectUI.fixed(pack.files[file]!).model;
    final doc = pack.read(file), recipe = Recipe(doc);
    if (recipe.issues.isNotEmpty) {
      throw FormatException('$file · ${recipe.issues.first}');
    }
    return Growth(pack, recipe, recipe.seed, variant).model();
  }

  void loadComparison(_Comparison c) {
    final pair = (c.left, c.right);
    if (!canSampleTools || c.requested == pair) return;
    c.requested = pair;
    final missing = {c.left, c.right}
        .where(
          (file) =>
              file.startsWith('procedural/') && !c.exact.containsKey(file),
        )
        .toList();
    if (missing.isEmpty) return;
    final source = pack;
    bool current() =>
        mounted &&
        tab == 'Resources' &&
        comparison == c &&
        c.on &&
        c.requested == pair &&
        history?.current == source;
    // Paint the sketch first. Only procedural models need the engine.
    Timer.run(() {
      if (!current() || !canSampleTools) return;
      generateView<Map<String, List<Model>>>(
        (report) async {
          final id = _requestId;
          final result = <String, List<Model>>{};
          for (final file in missing) {
            final models = await sampleModels(file, report);
            if (id != _requestId || !current()) throw const PreviewCancelled();
            if (models.isEmpty) throw FormatException('No variants in $file');
            result[file] = models;
          }
          return result;
        },
        (data) {
          if (current()) c.exact.addAll(data);
        },
      );
    });
  }

  List<String> get _comparable => <String>[...?index.byType['objects'], ...?index.byType['procedural']];

  /// Whether a second model stands beside the open one. Another file ends that.
  bool get comparing {
    if (comparison.left != path) comparison.on = false;
    return comparison.on;
  }

  /// The model beside the open one is the last that was compared, or another variant, or another object.
  void _startComparing() {
    final _Comparison c = comparison
      ..on = true
      ..requested = null
      ..left = path;
    c.index[0] = modelIndex;
    if (!_comparable.contains(c.right)) {
      c.right = models.length > 1 ? path : _comparable.firstWhere((String file) => file != path, orElse: () => path);
      c.index[1] = 0;
    }
    if (c.right == path && c.index[1] == modelIndex) c.index[1] = modelIndex == 0 ? 1 : 0;
  }

  void _stopComparing() {
    comparison.on = false;
    if (fileType == 'procedural') showVariant(path, comparison.index.first);
  }

  Widget compareSwitch() =>
      tool('Compare', () => setState(comparing ? _stopComparing : _startComparing), active: comparing);

  Widget objectCompare(double w, double space) {
    final double h = space - _editorRow;
    final c = comparison;
    if (c.source != pack) {
      c.invalidate();
      c.source = pack;
    }
    final List<String> candidates = _comparable;
    if (!candidates.contains(c.right)) c.right = path;
    loadComparison(c);
    final matched = <String, List<int>>{};
    final available = math.max(2.0, w - 6);
    final minWidth = math.min(262.0, available / 2);
    final left = paneWidth(
      'Comparison sides',
      available / 2,
      minWidth,
      available - minWidth,
    );
    final rows = math.max(2.0, h - 6);
    final minHeight = math.min(210.0, rows * .65);
    final maxHeight = math.max(minHeight, rows - 100);
    final top = paneWidth(
      'Comparison previews',
      rows / 2,
      minHeight,
      maxHeight,
    );
    final height = math.max(1.0, top - 72);
    final double trouble = viewError.isEmpty ? 0 : problemHeight(viewError, viewProblem, rows - top) + 16;

    /// Opens the left model, and the comparison goes on there.
    void open(String file, int variant) {
      c
        ..left = file
        ..index[0] = variant;
      openResource(file, section: 'Design');
    }

    void swap() {
      final (String file, int variant) = (c.right, c.index[1]);
      c
        ..right = c.left
        ..index[1] = c.index[0];
      open(file, variant);
    }

    Widget side(int i, String file, double width) {
      final name = i == 0 ? 'Left' : 'Right';
      final isProc = file.startsWith('procedural/');
      final header = Container(
        height: 38,
        color: paint.panel,
        padding: const EdgeInsets.symmetric(horizontal: 5),
        child: Row(
          children: [
            Expanded(
              child: rowItem(
                '$name model',
                () => selectAsset('$name model', candidates, file, (f) {
                  if (file == f) return;
                  if (i == 0) {
                    open(f, 0);
                  } else {
                    if (generating) cancelGeneration();
                    setState(() {
                      viewError = '';
                      c.right = f;
                      c.index[1] = 0;
                    });
                  }
                }),
                text: nameOf(file).full,
                leading: width > 218 ? fileIcon(file) : null,
                trailing: ArcaneIcon.chevronDown(size: IconSize.xs),
              ),
            ),
            if (i == 0)
              tool('Swap sides', swap, icon: ArcaneIcon.arrowLeftRight)
            else if (file != path)
              tool('Open Right model', () => openObject(file, isProc ? c.index[1] : null), icon: ArcaneIcon.externalLink),
          ],
        ),
      );
      Widget body, footer;
      try {
        final count = c.count(pack, file);
        final no = c.index[i] = c.index[i].clamp(0, count - 1);
        final model =
            c.exact[file]?.elementAtOrNull(no) ??
            c.samples.putIfAbsent('$file#$no', () => modelSample(file, no));
        final info = c.stats[model] ??= (() {
          final box = model.size;
          return (
            dimensions: '${box.width} × ${box.height} × ${box.depth}',
            materials: model.materials,
          );
        })();
        for (final e in info.materials.entries) {
          matched.putIfAbsent(e.key, () => [0, 0])[i] = e.value;
        }
        body = objectViewport(
          model,
          height,
          '$name comparison',
          file,
          variant: no,
        );
        final kind = !isProc
            ? 'IOB'
            : c.exact.containsKey(file)
            ? 'Iris'
            : 'Sketch';
        final summary =
            '${info.dimensions}   ·   ${counted(model.voxels.length, 'block')}';
        footer = Row(
          spacing: 4,
          children: [
            if (isProc) ...[
              tool(
                '$name previous',
                no == 0 ? null : () => setState(() => c.index[i]--),
                icon: ArcaneIcon.chevronLeft,
                padding: 3,
              ),
              label('#$no', size: 12, mono: true),
              tool(
                '$name next',
                no + 1 >= count ? null : () => setState(() => c.index[i]++),
                icon: ArcaneIcon.chevronRight,
                padding: 3,
              ),
            ],
            Expanded(
              child: Tooltip(
                message: summary,
                child: label(
                  width < (isProc ? 310 : 220)
                      ? counted(model.voxels.length, 'block')
                      : summary,
                  size: 12,
                  muted: true,
                ),
              ),
            ),
            label(kind, size: 11, muted: true),
          ],
        );
      } on FormatException catch (error) {
        body = Center(child: inset(hint(readable(error.message))));
        footer = hint('Unavailable');
      }
      return SizedBox(
        width: width,
        height: top,
        child: stack([
          header,
          rule(),
          SizedBox(height: height, child: body),
          rule(),
          Container(
            height: 32,
            color: paint.panel,
            padding: const EdgeInsets.symmetric(horizontal: 9),
            child: footer,
          ),
        ], gap: 0),
      );
    }

    final previews = Row(
      children: [
        side(0, c.left, left),
        paneDivider(
          'Comparison sides',
          left,
          top,
          minWidth,
          available - minWidth,
          left: true,
        ),
        side(1, c.right, available - left),
      ],
    );
    final blocks = matched.entries.toList()
      ..sort(
        (a, b) => (b.value.first + b.value.last).compareTo(
          a.value.first + a.value.last,
        ),
      );
    final column = (w * .115).clamp(64.0, 108.0);
    Widget cell(String text, {bool title = false, bool muted = false}) =>
        Container(
          width: column,
          alignment: Alignment.centerRight,
          padding: const EdgeInsets.only(right: 12),
          child: label(text, size: 12, bold: title, mono: !title, muted: muted),
        );
    return stack([
      Container(
        height: _editorHeader,
        padding: const EdgeInsets.symmetric(horizontal: 8),
        child: Row(children: <Widget>[compareSwitch()]),
      ),
      rule(),
      previews,
      rowDivider('Comparison previews', top, minHeight, maxHeight),
      if (viewError.isNotEmpty) inset(problemLine(viewError, viewProblem, room: trouble - 16)),
      Container(
        height: 32,
        color: paint.panel,
        child: Row(
          children: [
            const SizedBox(width: 10),
            Expanded(
              child: label(
                counted(blocks.length, 'block state'),
                bold: true,
                size: 12,
              ),
            ),
            for (final title in ['Left', 'Right', 'Change'])
              cell(title, title: true),
          ],
        ),
      ),
      rule(),
      ListView.builder(
        key: ValueKey((c.left, c.right, c.index.first, c.index.last)),
        height: math.max(1, rows - top - 33 - trouble),
        itemExtent: 32,
        itemCount: blocks.length,
        itemBuilder: (_, i) {
          final entry = blocks[i];
          final delta = entry.value[1] - entry.value[0];
          return Container(
            color: i.isOdd ? paint.stripe : paint.editor,
            child: Row(
              children: [
                Expanded(
                  child: rowItem(
                    entry.key,
                    () => inspectBlock(entry.key),
                    leading: blockIcon(entry.key, 24),
                    tip: entry.key,
                    height: 32,
                  ),
                ),
                for (final n in entry.value) cell('$n'),
                cell('${delta > 0 ? "+" : ""}$delta', muted: delta == 0),
              ],
            ),
          );
        },
      ),
    ], gap: 0);
  }
}
