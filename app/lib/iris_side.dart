part of 'studio.dart';

/// The side for what needs Iris to run, or a server to answer.
extension _IrisSide on _Studio {
  void showIris(String page) {
    leaveScreen();
    setState(() {
      irisPage = page;
      tab = 'Iris';
      drawer = '';
      dialog = null;
      mobileMenu = false;
      viewError = message = '';
    });
  }

  /// What answers at the moment.
  String get connected => <String>[
    if (host.hasEngine) 'Iris on this computer' else if (previewLink != null) 'Iris on Studio desktop',
    if (session case final DirectSession server?) 'Server ${server.key}',
  ].join('  ·  ');

  Widget irisSide(double h) => part((irisPage, connected, h), () => scroll(
    inset(
      stack(<Widget>[
        SizedBox(
          height: 34,
          child: inset(Row(spacing: 6, children: <Widget>[
            Expanded(child: label(connected.isEmpty ? 'Not connected' : connected, muted: connected.isEmpty, size: 12)),
            if (connected.isEmpty && irisPage != connectionPage) action('Connect', () => showIris(connectionPage)),
          ]), x: 8, y: 0),
        ),
        rule(),
        for (final (int i, IrisPage page) in irisPages.indexed) ...<Widget>[
          if (i == 0 || irisPages[i - 1].group != page.group) group(page.group),
          rowItem(
            page.name,
            () => showIris(page.name),
            leading: _pageIcon(page.name),
            trailing: page.key.isEmpty ? null : keycap(page.key),
            active: page.name == irisPage,
          ),
        ],
      ], gap: 0),
      x: 6,
      y: 4,
    ),
    h,
    id: 'iris',
    name: 'Iris',
  ));

  Widget _pageIcon(String page) => switch (page) {
    connectionPage => ArcaneIcon.link(size: IconSize.sm),
    changesPage => ArcaneIcon.gitCompare(size: IconSize.sm),
    monitorPage => ArcaneIcon.activity(size: IconSize.sm),
    _ => art(irisPages.firstWhere((IrisPage item) => item.name == page).icon),
  };

  Widget irisContent(double w, double h) => scroll(
    inset(switch (irisPage) {
      connectionPage => connectionContent(),
      changesPage => serverChanges(),
      monitorPage => session == null ? _noServer(monitorPage) : _ServerMonitor(this, session!, key: ValueKey<Object>(session!)),
      _ => generation(h, batch: irisPage == 'Pregeneration'),
    }, x: 16, y: 14),
    h,
    id: 'iris-$irisPage',
    name: irisPage,
  );

  Widget _noServer(String page) => stack(<Widget>[
    heading(page),
    hint('No server connected.'),
    bar(<Widget>[action('Connect to server', _connectServer, primary: true)]),
  ]);

  void _connectServer() {
    saveWorkspace();
    connect();
  }

  Widget connectionContent() {
    final DirectSession? server = session;
    final PreviewLink? link = previewLink;
    return stack(<Widget>[
      heading(connectionPage),
      group('Iris', flush: true),
      if (host.hasEngine) ...<Widget>[
        label('Iris $irisVersion on this computer'),
        ...shareControls(),
      ] else if (link == null)
        _PairPreview(this)
      else ...<Widget>[
        label('Studio desktop until ${_clock(link.expires)}'),
        bar(<Widget>[action('End preview link', disconnectPreview)]),
      ],
      rule(),
      group('Server', flush: true),
      if (server == null)
        bar(<Widget>[action('Connect to server', busy || dirty ? null : _connectServer)])
      else ...<Widget>[
        label('${server.key}   ·   ${server.address}', wrap: true),
        label('${server.access} until ${_clock(server.expires)}', wrap: true),
        bar(<Widget>[action('Disconnect', busy ? null : disconnectServer)]),
      ],
    ], gap: 10);
  }

  static String _clock(DateTime time) => time.toLocal().toString().substring(11, 16);

  void disconnectServer() => setState(() {
    session = null;
    serverCopy = null;
    serverReview = null;
    message = 'Disconnected. Your local draft is still open.';
  });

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
        label('Preview code for a browser on this computer until ${_clock(share.expires)}', wrap: true),
        label(share.code, mono: true, selectable: true, wrap: true),
      ],
      bar(<Widget>[action('Stop sharing', disconnectPreview)]),
    ];
  }

  void generateChunk({bool batch = false}) {
    if (invalid.isNotEmpty || history == null) return;
    final Pack source = pack;
    final int x = cx, z = cz, s = seed;
    final PreviewLink? link = previewLink;
    final int radius = batch ? batchRadius : 0;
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
              report(batch ? '$done / $count  ·  $text' : text, batch ? done / count : value);
            });
            if (i == 0 && j == 0) center = c;
            done++;
          }
        }
        return center!;
      },
      (Chunk result) {
        regionMode = false;
        chunk = result;
        if (batch) message = 'Generated ${counted(count, 'chunk')} in ${watch.elapsed.inSeconds}s.';
      },
    );
  }

  Widget generation(double height, {required bool batch}) {
    if (!host.hasEngine && (batch || previewLink == null)) {
      return stack(<Widget>[
        heading(irisPage),
        if (batch) ...<Widget>[
          hint('Pregeneration runs in Studio desktop.'),
          bar(<Widget>[action('Export dimension', () => navigate('Export dimension'))]),
        ] else
          _PairPreview(this),
      ]);
    }
    final Chunk? current = regionMode && !batch ? null : chunk;
    final (RegionStep, int)? area = regionMode && !batch ? generatedArea : null;
    return stack(<Widget>[
      heading(irisPage),
      bar(<Widget>[
        number('World seed', seed, (num v) => seed = v.toInt()),
        number('Chunk X', cx, (num v) => cx = v.toInt(), min: -1875000, max: 1875000),
        number('Chunk Z', cz, (num v) => cz = v.toInt(), min: -1875000, max: 1875000),
        if (batch) number('Radius in chunks', batchRadius, (num v) => batchRadius = v.toInt(), min: 0),
      ]),
      bar(<Widget>[
        if (generating)
          action('Cancel', () => setState(cancelGeneration))
        else
          action(
            batch
                ? 'Generate ${counted(math.pow(batchRadius * 2 + 1, 2).toInt(), 'chunk')}'
                : 'Generate chunk',
            invalid.isEmpty ? () => generateChunk(batch: batch) : null,
            primary: true,
          ),
        if ((host.hasEngine || previewLink?.supportsRegions == true) && !batch && !generating)
          action('Generate region 32 × 32', invalid.isEmpty ? generateArea : null),
        if (!batch && generatedArea != null && chunk != null)
          tool(regionMode ? 'Show chunk' : 'Show region', () => setState(() => regionMode = !regionMode)),
        if (generating) hint('$activity   ${watch.elapsed.inSeconds}s'),
      ]),
      if (viewError.isNotEmpty) problemLine(viewError, viewProblem),
      if (area != null) ...<Widget>[
        regionalView(area.$1.volume, math.max(250, height - 200), area.$2, pack.key),
        if (area.$1.complete < RegionStream.chunks && !generating) hint(area.$1.progress),
      ]
      else if (current != null) ...<Widget>[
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
            await PreviewLink.connect(_code, source, app.host.direct, download: app.host.regionDownload);
        if (!mounted || app.history?.current != source) {
          await link.close();
          return;
        }
        app
          ..previewLink = link
          ..previewExpiry = Timer(link.expires.difference(DateTime.now()), app.disconnectPreview)
          ..world = null;
        app.packPictures.unlink();
        app.viewPictures.unlink();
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
