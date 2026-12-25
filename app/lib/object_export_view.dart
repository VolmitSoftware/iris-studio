part of 'studio.dart';

extension _ObjectExport on _Studio {
  static const String _exportTitle = 'Export objects';

  /// Saves the selected objects: one as a file, several as a ZIP with their folders.
  void exportObjects() {
    final List<WallObject> objects = <WallObject>[
      for (final WallObject object in wallUI.wall(index).objects)
        if (wallUI.selected.contains(object.key)) object,
    ];
    final Pack source = pack;
    BlockFormat format = BlockFormat.schematic;
    SketchJob<ObjectFiles>? job;
    int done = 0;
    Map<String, String> failed = const <String, String>{};
    final bool sampled = canSampleTools && objects.any((WallObject object) => object.variant != null);

    void stop() {
      job?.cancel();
      if (job != null && sampled) host.cancelPreview();
      job = null;
    }

    Future<void> save() async {
      final SketchJob<ObjectFiles> writing = writeObjects(
        sketches,
        wallUI.pictures,
        source,
        objects,
        format,
        sample: sampled ? (String recipe) => sampleModels(recipe, (String text, [double? value]) {}) : null,
        report: (int count) {
          done = count;
          if (dialogName == _exportTitle) setPanel(() {});
        },
      );
      setPanel(() {
        job = writing;
        done = 0;
        failed = const <String, String>{};
      });
      try {
        final ObjectFiles out = await writing.result;
        final Map<String, Uint8List> files = out.files;
        final bool one = objects.length == 1;
        final Uint8List? file = files.isEmpty ? null : one ? files.values.single : await host.writeArchive(files);
        if (!mounted || job != writing) return;
        final bool saved =
            file != null && await host.save(one ? files.keys.single.split('/').last : '${source.key}-objects.zip', file);
        if (!mounted || job != writing) return;
        if (saved && out.failed.isEmpty) return closePanel();
        setPanel(() => failed = out.failed);
      } on SketchCancelled {
        // The panel says that nothing runs.
      } catch (error) {
        if (mounted && job == writing) setState(() => message = problemText(error));
      } finally {
        if (mounted && job == writing) setPanel(() => job = null);
      }
    }

    panel(_exportTitle, (double w, double h) => stack(<Widget>[
      Row(spacing: 4, children: <Widget>[
        Expanded(child: label('Format')),
        for (final (BlockFormat each, String name) in const <(BlockFormat, String)>[
          (BlockFormat.schematic, 'Schematic'),
          (BlockFormat.object, 'Iris object'),
        ])
          tool(name, job != null ? null : () => setPanel(() => format = each), active: format == each),
      ]),
      if (job != null)
        Row(spacing: 10, children: <Widget>[
          Expanded(child: ProgressBar(value: done / objects.length)),
          label('$done of ${objects.length}', size: 12, muted: true),
        ]),
      if (failed.isNotEmpty)
        _notes('Not exported', <(String, String)>[
          for (final MapEntry<String, String> each in failed.entries) (each.key, readable(each.value)),
        ]),
      bar(<Widget>[
        action(
          objects.length == 1 ? 'Save file' : 'Save ZIP with ${objects.length} objects',
          job != null ? null : () => unawaited(save()),
          primary: true,
        ),
        action('Cancel', () {
          if (job == null) return closePanel();
          setPanel(stop);
        }, quiet: true),
      ]),
    ], gap: 10), fits: true);
    dismiss = () {
      stop();
      closePanel();
    };
  }
}
