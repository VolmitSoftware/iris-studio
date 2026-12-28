part of '../studio.dart';

extension _ServerLine on _Studio {
  /// What the server of the open project needs a look for, in a few words, with the page that has more. Null when
  /// all is well.
  (String, String)? get serverLine {
    if (servers.opening case final ServerOpening now?) {
      return (
        now.progress == null
            ? 'Opening ${now.pack}'
            : '${now.pack} ${grouped(now.progress!.$1)} of ${grouped(now.progress!.$2)}',
        connectionPage,
      );
    }
    final ServerFollow? follow = servers.follow;
    if (follow == null) return null;
    final String name = servers.nameOf(follow.id), pack = follow.draft.pack;
    if (follow.applying) return ('Applying to $name', changesPage);
    if (follow.applied case final ServerApply last?
        when last.problem.isNotEmpty && !last.seen) {
      return ('Not applied to $name', changesPage);
    }
    if (follow.plan.conflicts.length case final int count when count > 0) {
      return ('${counted(count, 'conflict')} with $name', changesPage);
    }
    if (follow.fetching case (final int done, final int of) when of > 1) {
      return ('$pack ${grouped(done)} of ${grouped(of)}', changesPage);
    }
    final ServerState state = servers.hub.server(follow.id) == null
        ? ServerState.ended
        : servers.hub.state(follow.id);
    return switch (state) {
      ServerState.ended => ('$name pairing ended', connectionPage),
      ServerState.unreachable ||
      ServerState.refused => ('$name not reachable', connectionPage),
      _ when follow.gone?.code == 'folder-denied' => (
        '$pack not in this pairing',
        connectionPage,
      ),
      _ when follow.gone != null || follow.plan.paused => (
        '$pack not on $name',
        changesPage,
      ),
      _ when follow.problem.isNotEmpty => ('$name not read', changesPage),
      _ => null,
    };
  }

  Widget serverButton((String, String) line) => Container(
    constraints: BoxConstraints(maxWidth: math.max(120, winWidth * .5)),
    child: tool(line.$1, () => showIris(line.$2), height: 22),
  );
}
