part of '../studio.dart';

/// A pairing link on its way to a server. Its code stays in memory.
class _Pairing {
  _Pairing({required this.command, required this.name});

  /// What to run on the server.
  final String command;

  /// What the server calls this editor.
  String name;
  PregenLink? returnTo;
  String link = '';
  PairingPayload? payload;
  PairProblem? problem;
  bool remember = true, details = false, busy = false;

  /// What the open panel draws, to know whether it is still this one.
  Widget Function(double, double)? view;

  /// Runs while the server makes this editor wait.
  Timer? wait;

  bool get needsLink => payload == null || (problem?.newLink ?? false);

  /// Takes a pasted link. One that is not a link is told at once.
  void read(String text) {
    close();
    link = text.trim();
    payload = null;
    problem = null;
    if (link.isEmpty) return;
    try {
      payload = decodePairingCode(extractPairingCode(link));
    } on PairingCodeError {
      problem = notALink;
    }
  }

  void close() {
    wait?.cancel();
    wait = null;
  }
}

/// A command with a button that copies it.
class _CopyLine extends StatefulWidget {
  final String text;
  final Future<void> Function(String text) copy;
  const _CopyLine(this.text, this.copy);
  @override
  State<_CopyLine> createState() => _CopyLineState();
}

class _CopyLineState extends State<_CopyLine> {
  bool _copied = false;
  Timer? _over;

  @override
  void dispose() {
    _over?.cancel();
    super.dispose();
  }

  Future<void> _copy() async {
    try {
      await widget.copy(widget.text);
    } on Object {
      // The text can be selected.
      return;
    }
    if (!mounted) return;
    _over?.cancel();
    setState(() => _copied = true);
    _over = Timer(const Duration(seconds: 2), () {
      if (mounted) setState(() => _copied = false);
    });
  }

  @override
  Widget build(BuildContext context) => Row(
    spacing: 8,
    children: <Widget>[
      Expanded(
        child: label(
          widget.text,
          mono: true,
          size: 12,
          wrap: true,
          selectable: true,
        ),
      ),
      action(_copied ? 'Copied' : 'Copy', () => unawaited(_copy())),
    ],
  );
}

extension _PairPage on _Studio {
  /// Opens the page for a link, or for a server that is not paired yet.
  void openPairing({String link = '', String? command}) {
    final PregenLink? watch = dialog != null && identical(dialog, servers.watchView) ? servers.watching : null;
    if (dialog != null) closePanel();
    servers.pairing?.close();
    final _Pairing pairing = servers.pairing = _Pairing(
      command: command ?? pairCommand(),
      name: host.editorName,
    );
    pairing.returnTo = watch;
    pairing.read(link);
    _showPairing(pairing);
  }

  /// A server whose pairing ended gets another one like it.
  void pairAgain(String id) {
    final ServerProfile server = servers.hub.server(id)!;
    openPairing(
      command: pairCommand(
        scopes: server.scopes,
        packs: server.reach,
        pack: servers.follow?.id == id ? servers.follow!.draft.pack : null,
      ),
    );
  }

  void _showPairing(_Pairing pairing) {
    final PairingPayload? payload = pairing.needsLink ? null : pairing.payload;
    final String name = payload == null
        ? 'a server'
        : payload.serverName ?? payload.label ?? 'a server';
    panel('Pair $name', (double w, double _) => _pairing(pairing), fits: true);
    pairing.view = dialog;
  }

  bool _pairs(_Pairing pairing) =>
      mounted && dialog != null && identical(dialog, pairing.view);

  Widget _pairing(_Pairing pairing) {
    final PairingPayload? payload = pairing.needsLink ? null : pairing.payload;
    final void Function()? pair = pairing.busy || pairing.wait != null
        ? null
        : () => unawaited(_pair(pairing));
    return inset(
      stack(<Widget>[
        if (pairing.problem case final PairProblem problem)
          stack(<Widget>[
            label(problem.title, bold: true, wrap: true),
            if (problem.next.isNotEmpty) label(problem.next, wrap: true),
          ], gap: 3),
        if (payload == null) ...<Widget>[
          stack(<Widget>[
            label('Run on the server', bold: true),
            _CopyLine(pairing.command, host.copy),
          ], gap: 4),
          TextInput(
            key: ValueKey<int>(identityHashCode(pairing.payload)),
            label: 'Pairing link',
            autofocus: true,
            value: pairing.payload == null ? pairing.link : '',
            onChanged: (String text) {
              setPanel(() => pairing.read(text));
              if (!pairing.needsLink) _showPairing(pairing);
            },
          ),
        ] else
          ..._pairingFacts(pairing, payload, pair),
        bar(<Widget>[
          if (payload != null) ...<Widget>[
            startControl(
              action(pairing.busy ? 'Pairing' : 'Pair', pair, primary: true),
            ),
            if (host.openDesktop case final void Function(String link) open?)
              action(
                'Open Studio desktop',
                pairing.busy
                    ? null
                    : () {
                        open(pairing.link);
                        closePanel();
                      },
              ),
          ],
          action('Cancel', closePanel, quiet: true),
        ]),
      ]),
      x: 0,
      y: 6,
    );
  }

  List<Widget> _pairingFacts(
    _Pairing pairing,
    PairingPayload payload,
    void Function()? pair,
  ) => <Widget>[
    stack(<Widget>[
      fact('Link', 'Works until ${clockTime(payload.expiresAt)}, once'),
      if (payload.scopes.isNotEmpty)
        fact('Allows', scopeLines(payload.scopes).join('\n')),
      if (payload.packs case final List<String> packs)
        fact('Packs', packs.join('\n')),
    ], gap: 8),
    if (host.hasTabs)
      Tooltip(
        message:
            'Off on a shared computer: the pairing then ends with this tab.',
        child: Row(
          children: <Widget>[
            Expanded(child: label('Remember this browser')),
            _switch(
              label: 'Remember this browser',
              inline: true,
              value: pairing.remember,
              onChanged: (bool value) {
                if (!pairing.busy) setPanel(() => pairing.remember = value);
              },
            ),
          ],
        ),
      ),
    Row(
      children: <Widget>[
        _listButton(
          'Details',
          'Details',
          pairing.details,
          () => setPanel(() => pairing.details = !pairing.details),
        ),
      ],
    ),
    if (pairing.details)
      stack(<Widget>[
        fact('Fingerprint', payload.fingerprint, mono: true),
        if (payload.directUrl case final String direct)
          fact('Direct', direct, mono: true),
        if (payload.relayUrl case final String relay)
          fact('Relay', relay, mono: true),
        if (payload.label case final String name) fact('Link name', name),
        TextInput(
          label: 'Browser name',
          value: pairing.name,
          disabled: pairing.busy,
          onChanged: (String text) => pairing.name = text,
          onSubmitted: (String _) => pair?.call(),
        ),
      ], gap: 8),
  ];

  Future<void> _pair(_Pairing pairing) async {
    if (pairing.busy || pairing.wait != null || pairing.payload == null) return;
    setPanel(
      () => pairing
        ..busy = true
        ..problem = null,
    );
    final String link = pairing.link;
    PairProblem problem;
    try {
      final String name = pairing.name.trim();
      final String id = await servers.hub.pair(
        link,
        remember: pairing.remember || !host.hasTabs,
        client: name.isEmpty
            ? null
            : name.substring(0, math.min(name.length, 128)),
      );
      if (!mounted) return;
      if (!_pairs(pairing)) return refresh();
      closePanel();
      final watch = pairing.returnTo;
      if (watch != null && watch.server == id && pairingPack(link) == null) {
        return watchPregen(watch.desktop);
      }
      return servers.paired(id, pairingPack(link));
    } on PairingRefused catch (refused) {
      problem = pairProblem(
        refused,
        pageOrigin: servers.hub.pageOrigin,
        directUrl: pairing.payload?.directUrl,
      );
    } on PairingCodeError {
      problem = notALink;
    }
    if (!_pairs(pairing)) return;
    pairing.busy = false;
    _refusePairing(pairing, problem);
    // The title has no name without a link that works.
    _showPairing(pairing);
  }

  /// Shows [problem]. One with a wait keeps Pair off, counts down and goes.
  void _refusePairing(_Pairing pairing, PairProblem problem) {
    pairing
      ..close()
      ..problem = problem;
    final Duration? wait = problem.wait;
    if (wait == null) return;
    final Stopwatch waited = Stopwatch()..start();
    pairing.wait = Timer.periodic(const Duration(seconds: 1), (Timer _) {
      if (!_pairs(pairing)) return pairing.close();
      final Duration left = wait - waited.elapsed;
      setPanel(() {
        if (left > Duration.zero) {
          pairing.problem = pairingLimit(left);
          return;
        }
        pairing
          ..close()
          ..problem = null;
      });
    });
  }

  /// One thing about a pairing or a server, with its name before it. [value] can have several lines.
  Widget fact(String name, String value, {bool mono = false}) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    spacing: 10,
    children: <Widget>[
      SizedBox(width: 92, child: label(name, muted: true)),
      Expanded(
        child: stack(<Widget>[
          for (final String line in value.split('\n'))
            label(
              line,
              mono: mono,
              size: mono ? 12 : 13,
              wrap: true,
              selectable: true,
            ),
        ], gap: 3),
      ),
    ],
  );
}

/// The time of day at this computer.
String clockTime(DateTime time) => time.toLocal().toString().substring(11, 16);

const List<String> _months = <String>[
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];

/// The day as `3 Jan`.
String calendarDay(DateTime time) {
  final DateTime day = time.toLocal();
  return '${day.day} ${_months[day.month - 1]}';
}
