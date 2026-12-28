part of 'studio.dart';

/// The dimensions that a region can take its land from, as the server or the project has them.
class _LandList {
  /// What the server has, or the mods of the project without one.
  Object? source;
  bool ready = false;
  List<LandChoice> lands = const <LandChoice>[];
  String problem = '';
}

Widget drawRegionLand(State<Studio> studio) => (studio as _Studio)._regionLand();

Future<Uint8List?> readLand(State<Studio> studio, String dimension) => (studio as _Studio)._readLand(dimension);

extension _LandEditor on _Studio {
  /// The files of [dimension] as previews read them, from the server or from the project.
  Future<Uint8List?> _readLand(String dimension) async {
    await mods.opened;
    Object? problem;
    if (servers.files case final ServerFiles server?) {
      try {
        if (CapturedLand.dimensionsIn(await server.land()).contains(dimension)) {
          return serverLand(dimension, await server.landFiles(dimension));
        }
      } on Object catch (error) {
        problem = error;
      }
    }
    final List<ModJar> jars = <ModJar>[for (final ProjectMod mod in mods.all) mod.jar];
    for (final ModJar jar in jars) {
      if (jar.server?.archives[dimension] case final Uint8List archive?) return serverLand(dimension, archive);
    }
    final Uint8List? land = projectLand(dimension, await host.vanillaLand(), jars);
    return land == null && problem != null ? throw problem : land;
  }

  void _meetLands() {
    final _LandList list = mods.lands;
    final Object source = servers.files ?? mods.all;
    if (identical(list.source, source)) return;
    list
      ..source = source
      ..ready = false
      ..problem = '';
    unawaited(_askLands(list, source));
  }

  Future<void> _askLands(_LandList list, Object source) async {
    List<LandChoice>? lands;
    String problem = '';
    if (source case final ServerFiles server) {
      try {
        lands = landsOn(await server.land());
      } on Object catch (error) {
        problem = problemText(error);
      }
    }
    try {
      lands ??= landsIn(await host.vanillaLand(), mods.all.map((ProjectMod mod) => mod.jar));
    } on Object catch (error) {
      if (problem.isEmpty) problem = problemText(error);
    }
    if (!mounted || !identical(list.source, source)) return;
    setState(() => list
      ..ready = true
      ..lands = lands ?? const <LandChoice>[]
      ..problem = problem);
  }

  Widget _regionLand() {
    _meetLands();
    final _LandList list = mods.lands;
    final String file = path;
    final Json region = pack.read(file);
    final Object? land = region['land'];
    final Object? dimension = land is Json ? land['dimension'] : null;
    final String id = dimension is String ? dimension : '';
    final Choices choices = landChoices(list.lands);
    final _Fields fields = _Fields(this, region, file: file).child('land', prefix: 'land');
    return stack(<Widget>[
      choiceButton(
        'land',
        land == null
            ? choices.find(packLand)!.name
            : id.isEmpty
            ? 'Choose'
            : landTitle(id),
        () => pickChoice('Land', land == null ? packLand : id, choices, (String next) => _useLand(file, next)),
        title: 'Land',
        unknown: id.isNotEmpty && list.ready && list.problem.isEmpty && !choices.has(id),
      ),
      if (list.problem.isNotEmpty)
        Row(spacing: 6, children: <Widget>[
          Expanded(child: hint(list.problem)),
          tool('Retry', () => setState(() => list.source = null)),
        ]),
      if (land is Json) ...<Widget>[
        _LandBend(this, fields, id.isEmpty ? 'Land' : landTitle(id), key: ValueKey<String>('$file bend')),
        Tooltip(
          message: fields.schema('border').doc,
          child: Row(spacing: 6, children: <Widget>[
            Expanded(child: fields.number('border', IrisRegionLand.border, title: 'Border', width: 56)),
            label('blocks', size: 12, muted: true),
          ]),
        ),
      ],
    ], gap: 5);
  }

  /// Settings that land from elsewhere ends leave in the same step, so that one undo brings them back.
  void _useLand(String file, String next) {
    List<String> gone = const <String>[];
    mutate((Json region) {
      if (next != packLand) {
        gone = takeLand(region, next);
      } else if (region.containsKey('land')) {
        leaveLand(region, regionBefore(history!, file));
      }
    }, resource: file);
    if (gone.isNotEmpty) setState(() => message = 'Removed ${gone.map((String key) => words(key).toLowerCase()).join(', ')}.');
  }
}

/// How the height difference at the border is shared. It is written once the slider rests.
class _LandBend extends StatefulWidget {
  final _Studio app;
  final _Fields fields;
  final String land;
  const _LandBend(this.app, this.fields, this.land, {super.key});
  @override
  State<_LandBend> createState() => _LandBendState();
}

class _LandBendState extends State<_LandBend> {
  static const Duration _rest = Duration(milliseconds: 250);
  static const ({num min, num max}) _range = IrisRegionLand.bendRange;
  double? _moving;
  Timer? _write;

  void _move(double next) {
    setState(() => _moving = (next * 20).round() / 20);
    _write?.cancel();
    _write = Timer(_rest, _commit);
  }

  void _commit() {
    final double? next = _moving;
    _moving = null;
    if (next != null) _save(widget.fields, next);
  }

  /// A step back can have taken the land away since the slider moved.
  static void _save(_Fields fields, double bend) {
    final _Studio app = fields.app;
    if (!app.mounted || app.history == null || !hasLand(app.pack, fields.file)) return;
    fields.set('bend', bend == IrisRegionLand.bend ? null : bend);
  }

  @override
  void dispose() {
    _write?.cancel();
    if (_moving case final double next) {
      final _Fields fields = widget.fields;
      scheduleMicrotask(() => _save(fields, next));
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final Object? written = widget.fields.get('bend', IrisRegionLand.bend);
    final double value = _moving ?? (written is num ? written.toDouble() : IrisRegionLand.bend);
    Widget end(String text) => label(text, size: 11, muted: true);
    return Tooltip(
      message: widget.fields.schema('bend').doc,
      child: Row(spacing: 6, crossAxisAlignment: CrossAxisAlignment.start, children: <Widget>[
        SizedBox(width: 56, child: label('Bend', size: 12, muted: true)),
        Expanded(
          child: stack(<Widget>[
            Slider(
              label: 'Bend',
              min: _range.min.toDouble(),
              max: _range.max.toDouble(),
              value: value.clamp(_range.min, _range.max).toDouble(),
              onChanged: _move,
            ),
            Row(children: <Widget>[end('Iris'), const Spacer(), end(widget.land)]),
          ], gap: 0),
        ),
        SizedBox(width: 34, child: label(valueText(value), size: 12, mono: true)),
      ]),
    );
  }
}
