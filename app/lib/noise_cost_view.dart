part of 'studio.dart';

/// The costs of the noises on the wall. Nothing is measured before somebody asks for it.
class _CostState {
  final NoiseCosts kept = NoiseCosts();
  SketchJob<bool>? job;
  double done = 0;
  bool sorted = false;

  /// The order stays the same while costs arrive.
  int _changes = 0;
  Object? _ordered;
  late List<WallPicture> _order;

  /// Whether the pictures have a line for their cost.
  bool get shown => job != null || !kept.isEmpty;

  List<WallPicture> order(List<WallPicture> found, Pack pack) {
    if (!sorted) return found;
    final Object ordered = (found, pack, _changes);
    if (_ordered != ordered) {
      _ordered = ordered;
      _order = kept.highestFirst(found, pack);
    }
    return _order;
  }

  void stop() {
    job?.cancel();
    job = null;
    _changes++;
  }
}

extension _NoiseCostView on _Studio {
  static const String _panel = 'Terrain cost by biome';

  /// The tools beside the others of the wall, or below them.
  List<Widget> costTools(NoiseWall wall, List<WallPicture> found) {
    final _CostState costs = atlasUI.costs;
    return <Widget>[
      if (costs.job == null)
        tool('Measure cost', found.isEmpty ? null : () => unawaited(_measureCosts(wall, found)))
      else ...<Widget>[
        SizedBox(width: 60, child: ProgressBar(value: costs.done)),
        tool('Cancel', () => setState(costs.stop)),
      ],
      if (!costs.kept.isEmpty) ...<Widget>[
        tool(
          'Sort by cost',
          () => setState(() {
            costs.sorted = !costs.sorted;
            atlasUI.top = 0;
          }),
          active: costs.sorted,
        ),
        tool('Biomes', () => panel(_panel, _biomeCosts)),
      ],
    ];
  }

  /// Starts with the pictures that are listed. When every cost is known, all are measured again.
  Future<void> _measureCosts(NoiseWall wall, List<WallPicture> found) async {
    final _AtlasState atlas = atlasUI;
    final _CostState costs = atlas.costs;
    final ResourceIndex files = index;
    final List<String> all = <String>{
      for (final WallPicture picture in found.followedBy(wall.pictures)) picture.key,
    }.toList();
    final List<String> missing = <String>[
      for (final String source in all)
        if (!costs.kept.has(source, files.pack)) source,
    ];
    final Stopwatch since = Stopwatch()..start();
    late final SketchJob<bool> job;
    job = sketches.costs(files.pack, (wanted: missing.isEmpty ? all : missing, all: all), (String source, double? cost, double done) {
      if (!mounted || !identical(viewPictures.atlas, atlas)) return job.cancel();
      if (costs.job != job) return;
      costs
        ..kept.keep(source, wall[source]!.file == null ? null : files, cost)
        ..done = done;
      if (since.elapsedMilliseconds < 200) return;
      since.reset();
      setState(() {});
    });
    setState(() => costs
      ..job = job
      ..done = 0);
    String problem = '';
    try {
      await job.result;
    } on SketchCancelled {
      // The costs that arrived stay.
    } catch (error) {
      problem = problemText(error);
    }
    if (!mounted || costs.job != job) return;
    setState(() {
      costs.stop();
      if (problem.isNotEmpty) message = problem;
    });
  }

  String? _costOf(WallPicture picture) => switch (atlasUI.costs.kept.of(picture.key, pack)) {
    final double cost => '${costText(cost)} simplex',
    null => null,
  };

  Widget _biomeCosts(double w, double h) {
    final List<BiomeCost> biomes = atlasUI.costs.kept.ofBiomes(index);
    if (biomes.isEmpty) return inset(hint('None in this pack.'));
    return ListView.builder(
      height: h,
      itemCount: biomes.length,
      itemExtent: _thingRow,
      itemBuilder: (_, int i) {
        final BiomeCost biome = biomes[i];
        final String name = nameOf(biome.biome).full;
        return part((index.names, biome), () => _Press(
          name,
          () {
            closePanel();
            locate(biome.biome, const <dynamic>['generators', 0]);
          },
          fill: true,
          height: _thingRow,
          padding: 8,
          child: Row(spacing: 8, children: <Widget>[
            filePicture(biome.biome, _thingPicture),
            Expanded(child: stack(<Widget>[
              label(name),
              label(counted(biome.shapes, 'terrain shape'), size: 11, muted: true),
            ], gap: 1)),
            if (biome.cost case final double cost) label('${costText(cost)} simplex', size: 12),
          ]),
        ));
      },
    );
  }
}
