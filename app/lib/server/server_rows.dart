part of '../studio.dart';

extension _ServerRows on _Studio {
  /// The paired servers with their packs, and the way to another one.
  List<Widget> serverRows() => <Widget>[
    for (final ServerProfile server in servers.hub.servers) ...<Widget>[
      _serverRow(server),
      for (final ServerPack pack in servers.hub.packs(server.id))
        _packRow(server, pack.pack, indent: 14),
    ],
    rowItem(
      'Pair a server',
      openPairing,
      leading: ArcaneIcon.plus(size: IconSize.sm),
    ),
  ];

  Widget _serverRow(ServerProfile server) {
    final ServerState state = servers.hub.state(server.id);
    void page() => showServer(server.id);
    return Row(
      children: <Widget>[
        Expanded(
          child: rowItem(
            server.name,
            state == ServerState.ended ? () => pairAgain(server.id) : page,
            leading: ArcaneIcon.server(size: IconSize.sm),
            trailing: label(state.word, size: 11, muted: true),
            active: servers.page == server.id,
          ),
        ),
        tool('Connection of ${server.name}', page, icon: ArcaneIcon.ellipsis),
      ],
    );
  }

  Widget _packRow(ServerProfile server, String pack, {double indent = 0}) {
    final ServerFollow? follow = servers.follow;
    return rowItem(
      'Open $pack of ${server.name}',
      busy ? null : () => servers.open(server.id, pack),
      text: pack,
      leading: ArcaneIcon.package(size: IconSize.sm),
      indent: indent,
      active: follow?.id == server.id && follow!.draft.pack == pack,
      trailing: switch (_packState(server, pack)) {
        '' => null,
        final String state => label(state, size: 11, muted: true),
      },
    );
  }

  /// How far the first reading of a pack is, or whether the draft has something of its own.
  String _packState(ServerProfile server, String pack) {
    if (servers.opening case final ServerOpening now?
        when now.id == server.id && now.pack == pack) {
      return switch (now.progress) {
        (final int done, final int of) => '${grouped(done)} of ${grouped(of)}',
        null => 'Opening',
      };
    }
    return servers.drafts[servers.draftOf(server, pack)]?.changed ?? false
        ? 'Draft'
        : '';
  }

  /// Everything about one server.
  Widget serverPage(String id) {
    final ServerHub hub = servers.hub;
    final ServerProfile server = hub.server(id)!;
    final ServerState state = hub.state(id);
    final ConnectionStatus status = hub.status(id);
    final ServerToken? token = hub.token(id);
    final List<ServerPack> packs = hub.packs(id);
    return Container(
      constraints: const BoxConstraints(maxWidth: 620),
      child: stack(<Widget>[
        heading(server.name),
        stack(<Widget>[
          label(state.word),
          if (state != ServerState.online && state != ServerState.ended)
            if (status.message case final String why when why != state.word)
              label(why, muted: true, wrap: true),
        ], gap: 3),
        if (servers.problems[id] case final String problem)
          label(readable(problem), wrap: true, selectable: true),
        if (state == ServerState.unreachable || state == ServerState.refused)
          bar(<Widget>[
            action('Try now', () => hub.connection(id).retryNow()),
            if (state == ServerState.refused)
              action('Pair again', () => pairAgain(id)),
          ]),
        if (state == ServerState.ended)
          bar(<Widget>[
            action('Pair again', () => pairAgain(id), primary: true),
          ]),
        if (packs.isNotEmpty)
          stack(<Widget>[
            group('Packs', flush: true),
            for (final ServerPack pack in packs) _packRow(server, pack.pack),
          ], gap: 0),
        rule(),
        stack(<Widget>[
          if (server.scopes.isNotEmpty)
            fact('Allows', scopeLines(server.scopes).join('\n')),
          if (server.reach case final List<String> reach)
            fact('Packs', reach.join('\n')),
          if (token != null)
            fact('Pairing ends', '${calendarDay(token.expiresAt)} unless used'),
        ], gap: 8),
        Row(
          children: <Widget>[
            _listButton(
              'Details',
              'Details',
              servers.details,
              () => setState(() => servers.details = !servers.details),
            ),
          ],
        ),
        if (servers.details)
          stack(<Widget>[
            if (status.path case final ConnectionPath path)
              fact(
                path == ConnectionPath.direct ? 'Direct' : 'Relay',
                (path == ConnectionPath.direct
                        ? server.directUrl
                        : server.relayUrl) ??
                    '',
                mono: true,
              ),
            if (status.hello?['iris'] case final String version)
              fact('Iris', version),
            fact('Fingerprint', server.fingerprint, mono: true),
            if (token != null) fact('Pairing', token.tokenId, mono: true),
            if (server.client case final String client)
              fact('Browser name', client),
          ], gap: 8),
        bar(<Widget>[action('Forget server', () => servers.forget(id))]),
      ]),
    );
  }
}
