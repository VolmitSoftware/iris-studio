part of '../studio.dart';

/// Watching works without opening a pack or changing the draft being edited.
extension _WatchPregen on _Studio {
  void watchPregen(String link) {
    final target = PregenLink.parse(link);
    servers.watching = target;
    panel(
      'Watch pregeneration',
      (width, _) => inset(
        stack([
          if (target == null)
            label(
              'Invalid watch link. Run /iris pregen status for a fresh link.',
              wrap: true,
            )
          else ...[
            ..._watchStatus(target, width),
            if (host.openDesktop case final open?)
              bar([action('Open in desktop', () => open(link), quiet: true)]),
          ],
        ], gap: 10),
        x: 0,
        y: 6,
      ),
      fits: true,
    );
    servers.watchView = dialog;
  }

  List<Widget> _watchStatus(PregenLink target, double width) {
    final hub = servers.hub;
    final id = target.server;
    final server = hub.server(id);
    final state = server == null ? ServerState.ended : hub.state(id);
    final monitor = hub.monitor(id);
    final task = monitor?.pregen;
    if (server == null ||
        state == ServerState.ended ||
        !hub.allows(id, 'monitor')) {
      final command = pairCommand(scopes: const ['read', 'monitor']);
      return [
        label(
          server == null
              ? 'Pair this device to watch the job'
              : 'Pair ${server.name} with monitor access',
          bold: true,
          wrap: true,
        ),
        label(
          'Run this command on the Minecraft server. Open the private pairing link here, then confirm the pairing.',
          wrap: true,
        ),
        _CopyLine(command, host.copy),
        bar([
          action('Paste pairing link', () => openPairing(command: command)),
        ]),
      ];
    }
    return [
      label(server.name, bold: true, wrap: true),
      if (state != ServerState.online)
        label(state.word)
      else if (monitor == null)
        label('Waiting for the first update…')
      else if (task == null || task.watch != target.watch) ...[
        label('This job is no longer running.', wrap: true),
        hint('Run /iris pregen status to check the current job.'),
      ] else
        ..._watchNumbers(task, width),
    ];
  }

  List<Widget> _watchNumbers(PregenStatus task, double width) {
    String time(int ms) =>
        Duration(milliseconds: ms).toString().split('.').first;
    final state = task.stopping
        ? 'Cancelling'
        : task.paused
        ? 'Paused'
        : 'Running';
    final rates = [
      ('10 seconds', task.rate),
      ('30 seconds', task.rate30),
      ('60 seconds', task.rate60),
      ('Overall', task.overallRate),
    ];
    final perRow = width < 470 ? 2 : 4;
    return [
      label(
        '$state   ·   ${(task.fraction * 100).toStringAsFixed(1)}%   ·   ${grouped(task.generated)} of ${grouped(task.total)} chunks',
        wrap: true,
      ),
      ProgressBar(value: task.fraction, label: 'Chunks generated'),
      label(
        '${grouped(task.pending)} in flight   ·   ${grouped(task.failed)} failed',
        wrap: true,
      ),
      rule(),
      label('Chunks per second', bold: true),
      for (var start = 0; start < rates.length; start += perRow)
        Row(
          children: [
            for (final (window, rate) in rates.skip(start).take(perRow))
              Expanded(
                child: stack([
                  label(window, muted: true, size: 12),
                  label(rate?.toStringAsFixed(1) ?? '—', bold: true, size: 16),
                ], gap: 2),
              ),
          ],
        ),
      rule(),
      label(
        [
          'Elapsed   ${time(task.elapsed)}',
          if (!task.stopping && !task.paused)
            'Remaining   ${task.eta > 0 ? time(task.eta) : "Estimating…"}',
        ].join('   ·   '),
        wrap: true,
      ),
    ];
  }
}
