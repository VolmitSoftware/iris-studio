part of 'studio.dart';

/// The pages for what needs Iris to run, or somebody outside of Studio.
extension _IrisPages on _Studio {
  void showIris(String page) {
    leaveScreen();
    setState(() {
      irisPage = page;
      servers.page = null;
      tab = 'Iris';
      drawer = '';
      dialog = null;
      mobileMenu = false;
      viewError = message = '';
    });
  }

  /// The server of the project, or else where Iris runs. The row of the tree has room for one of them.
  String get connected {
    if (servers.files?.online ?? false) return servers.nameOf(servers.follow!.id);
    return host.hasEngine ? 'This computer' : previewLink != null ? 'Studio desktop' : '';
  }

  Widget irisContent(double w, double h) {
    if (irisPage == speedPage) {
      final double body = math.max(1, h - _editorRow - 20);
      return stack(<Widget>[
        placeHeader(speedPage),
        rule(),
        inset(loadPart(_LaterPart.speed, body, () => speed_desk.drawSpeed(this, w - 32, body)), x: 16, y: 10),
      ], gap: 0);
    }
    return placePage(irisPage, switch (irisPage) {
      connectionPage => connectionContent(),
      changesPage => serverChanges(),
      monitorPage => switch (servers.follow) {
        final ServerFollow follow? => _ServerMonitor(this, follow, key: ValueKey<Object>(follow)),
        null => notConnected('server'),
      },
      agentPage => agentAccess(host.agent!),
      _ => generation(math.max(1, h - _editorRow)),
    }, h);
  }

  /// What a page shows that needs a [side] which is not there.
  Widget notConnected(String side) => stack(<Widget>[
    hint('No $side connected.'),
    bar(<Widget>[action('Connect', () => showIris(connectionPage), primary: true)]),
  ]);

  Widget connectionContent() {
    final String? server = servers.page ?? servers.follow?.id;
    final PreviewLink? link = previewLink;
    return stack(<Widget>[
      group('Iris', flush: true),
      if (host.hasEngine) ...<Widget>[
        label('Iris $irisVersion on this computer'),
        ...shareControls(),
      ] else if (link == null)
        _PairPreview(this)
      else ...<Widget>[
        label('Studio desktop until ${clockTime(link.expires)}'),
        bar(<Widget>[action('End preview link', disconnectPreview)]),
      ],
      rule(),
      group('Servers', flush: true),
      Container(
        constraints: const BoxConstraints(maxWidth: 460),
        child: stack(serverRows(shown: server), gap: 2),
      ),
      if (server != null && servers.hub.server(server) != null) ...<Widget>[
        rule(),
        serverPage(server),
      ],
    ], gap: 10);
  }

  void disconnectPreview() {
    final bool remote = previewLink != null;
    if (remote && generating) cancelGeneration();
    setState(stopSharing);
    if (onMap) _refreshMap();
  }

  void shareWorldPreview() => run(() async {
    final Pack source = pack;
    final PreviewShare share = await host.sharePreview(source, () {
      if (!mounted || history?.current != source) return;
      setState(() {
        if (previewShare?.connected != true && previewShare?.code == '') previewShare = null;
      });
    });
    if (!mounted || history?.current != source) {
      share.stop();
      return;
    }
    previewShare = share;
  });

  List<Widget> shareControls() {
    final PreviewShare? share = previewShare;
    if (share == null) {
      return <Widget>[
        bar(<Widget>[action('Share preview', busy ? null : shareWorldPreview)]),
      ];
    }
    return <Widget>[
      if (share.connected)
        label('Browser connected')
      else ...<Widget>[
        label('Preview code for a browser on this computer until ${clockTime(share.expires)}', wrap: true),
        label(share.code, mono: true, selectable: true, wrap: true),
      ],
      bar(<Widget>[action('Stop sharing', disconnectPreview)]),
    ];
  }

  void generateChunk() {
    if (invalid.isNotEmpty || history == null) return;
    final Pack source = pack;
    final int x = cx, z = cz, s = seed;
    final PreviewLink? link = previewLink;
    final int radius = host.hasEngine ? batchRadius : 0;
    final int count = (2 * radius + 1) * (2 * radius + 1);
    generateView<Chunk>(
      (Report report) async {
        if (link != null) {
          report('Generating on desktop');
          return link.generate(source, s, x, z);
        }
        int done = 0;
        Chunk? center;
        for (int i = -radius; i <= radius; i++) {
          for (int j = -radius; j <= radius; j++) {
            final Chunk c = await host.generate(source, s, x + i, z + j, report: (String text, [double? value]) {
              report(radius > 0 ? '$done / $count  ·  $text' : text, radius > 0 ? done / count : value);
            });
            if (i == 0 && j == 0) center = c;
            done++;
          }
        }
        return center!;
      },
      (Chunk result) {
        chunk = result;
        if (radius > 0) message = 'Generated ${counted(count, 'chunk')} in ${watch.elapsed.inSeconds}s.';
      },
    );
  }

  Widget generation(double height) {
    if (!host.hasEngine && previewLink == null) return notConnected('Iris');
    return stack(<Widget>[
      bar(<Widget>[
        number('World seed', seed, (num v) => seed = v.toInt()),
        number('Chunk X', cx, (num v) => cx = v.toInt(), min: -1875000, max: 1875000),
        number('Chunk Z', cz, (num v) => cz = v.toInt(), min: -1875000, max: 1875000),
        if (host.hasEngine) number('Radius in chunks', batchRadius, (num v) => batchRadius = v.toInt(), min: 0),
      ]),
      bar(<Widget>[
        action(
          host.hasEngine && batchRadius > 0
              ? 'Generate ${counted(math.pow(batchRadius * 2 + 1, 2).toInt(), 'chunk')}'
              : 'Generate chunk',
          invalid.isEmpty && !generating ? generateChunk : null,
          primary: true,
        ),
        if (generating) hint('$activity   ${watch.elapsed.inSeconds}s'),
      ]),
      if (viewError.isNotEmpty) problemLine(viewError, viewProblem),
      if (chunk case final Chunk current?) ...<Widget>[
        chunkView(current, math.max(250, height - 260), pack.key),
        heading(
          'Chunk ${current.x}, ${current.z}  ·  Seed ${current.seed}  ·  ${current.height} levels  ·  ${counted(current.palette.length, 'block')}',
        ),
        bar(<Widget>[
          for (final String key in current.palette)
            _Press(
              key,
              () => inspectBlock(key),
              height: 32,
              child: Row(mainAxisSize: MainAxisSize.min, spacing: 6, children: <Widget>[
                blockIcon(key, 26),
                label(key.split('[').first.replaceFirst('minecraft:', ''), size: 12),
              ]),
            ),
        ]),
      ],
    ]);
  }
}

/// Takes the code that Studio desktop shows for the same project.
class _PairPreview extends StatefulWidget {
  final _Studio app;
  const _PairPreview(this.app);
  @override
  State<_PairPreview> createState() => _PairPreviewState();
}

class _PairPreviewState extends State<_PairPreview> {
  String _code = '', _problem = '';

  void _connect() {
    final _Studio app = widget.app;
    final Pack source = app.pack;
    unawaited(app.run(() async {
      try {
        final PreviewLink link =
            await PreviewLink.connect(_code, source, app.host.askDesktop, download: app.host.regionDownload);
        if (!mounted || app.history?.current != source) {
          await link.close();
          return;
        }
        app
          ..previewLink = link
          ..previewExpiry = Timer(link.expires.difference(DateTime.now()), app.disconnectPreview)
          ..world = null;
        app.pictures.unlink();
      } on FormatException catch (error) {
        if (mounted) setState(() => _problem = error.message);
      }
    }));
  }

  @override
  Widget build(BuildContext context) => Container(constraints: const BoxConstraints(maxWidth: 460), child: stack(<Widget>[
    hint('Open this project in Studio desktop and choose Share preview there.'),
    TextInput(
      label: 'Preview code',
      value: _code,
      type: TextInputType.password,
      disabled: widget.app.busy,
      onChanged: (String text) => setState(() {
        _code = text;
        _problem = '';
      }),
      error: _problem.isEmpty ? null : _problem,
    ),
    bar(<Widget>[
      action('Connect preview', widget.app.busy || _code.trim().isEmpty ? null : _connect, primary: true),
    ]),
  ], gap: 10));
}
