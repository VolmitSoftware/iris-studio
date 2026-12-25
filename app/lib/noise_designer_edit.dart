part of 'noise_designer.dart';

/// Every edit returns another graph and leaves this one alone.
extension DesignEdits on Design {
  Design _with({Map<int, DesignNode>? nodes, Feed? result, int? next}) =>
      Design._(nodes ?? this.nodes, result ?? this.result, next ?? this.next, rest);

  Design _replace(DesignNode node) => _with(nodes: <int, DesignNode>{...nodes, node.id: node});

  /// Adds a node with the numbers its ports begin with.
  (Design, int) add(NodeKind kind, {Map<int, Feed> feeds = const <int, Feed>{}, String name = '', Json data = const <String, dynamic>{}}) {
    final bool named = Sources.named.contains(kind);
    final String title = named ? freeName(name.isEmpty ? kind.id : name) : '';
    final Json entry = named ? <String, dynamic>{'name': title, ...data} : data;
    final DesignNode node = DesignNode(
      next,
      kind,
      feeds: <Feed>[for (final (int i, Port port) in kind.ports.indexed) feeds[i] ?? Level(port.initial)],
      name: title,
      entry: named ? entry : null,
      data: entry,
    );
    return (_with(nodes: <int, DesignNode>{...nodes, next: node}, next: next + 1), next);
  }

  /// A noise of [style] under a name made from it.
  (Design, int) addNoise(String style, {double? zoom, int? seed, String? name}) => add(
    Sources.noise,
    name: name ?? styleName(style),
    data: <String, dynamic>{
      'styleValue': <String, dynamic>{
        'style': style,
        if (zoom != null && zoom != IrisGeneratorStyle.zoom) 'zoom': zoom,
        'seed': ?seed,
      },
    },
  );

  /// Two noises of one style are the same noise until their seeds differ.
  int get freeSeed {
    int seed = 1;
    for (final DesignNode node in nodes.values) {
      if (node.style case {'seed': final int taken} when taken >= seed) seed = taken + 1;
    }
    return seed;
  }

  String freeName(String wanted) {
    final Set<String> taken = <String>{for (final DesignNode node in nodes.values) node.name};
    String name = wanted;
    for (int i = 2; reserved(name) || taken.contains(name); i++) {
      name = '$wanted$i';
    }
    return name;
  }

  Port portOf(int node, int port) =>
      node == Design.output ? const Port('', 'Noise', 0) : this[node].kind.ports[port];

  /// Null when the output of [from] fits into [port] of [to].
  String? refusal(int from, int to, int port) {
    if (to != Design.output && behind(from).contains(to)) return 'This would run in a circle.';
    if (portOf(to, port) case PatternPort(:final int coordinates) when this[from].coordinates != coordinates) {
      return 'Only a noise can be sampled at another place.';
    }
    return null;
  }

  Design set(int node, int port, Feed feed) {
    if (node == Design.output) return _with(result: feed);
    return _replace(this[node].copy(feeds: <Feed>[
      for (final (int i, Feed old) in this[node].feeds.indexed) i == port ? feed : old,
    ]));
  }

  Design connect(int from, int to, int port) {
    if (refusal(from, to, port) case final String reason) throw FormatException(reason);
    return set(to, port, Wire(from));
  }

  Design disconnect(int node, int port) => set(node, port, Level(portOf(node, port).initial));

  /// The port that [from] goes into when only the node [to] was named.
  int? freePort(int from, int to) {
    final List<Feed> feeds = feedsOf(to);
    final List<int> fitting = <int>[
      for (int i = 0; i < feeds.length; i++)
        if (refusal(from, to, i) == null) i,
    ];
    return fitting.where((int i) => feeds[i] is Level).firstOrNull ?? fitting.firstOrNull;
  }

  /// Puts a new node between [port] of [to] and what is connected to it.
  (Design, int) insert(NodeKind kind, int to, int port) {
    final Feed source = feedsOf(to)[port];
    final int into = kind.pattern == null || source is! Wire ? 0 : freePortOf(kind, source.from) ?? 0;
    final (Design design, int id) = add(kind, feeds: <int, Feed>{into: source});
    return (design.set(to, port, Wire(id)), id);
  }

  /// Adds a node that works on [id] and takes its place. What samples [id]
  /// somewhere else still needs the noise itself.
  (Design, int) after(NodeKind kind, int id) {
    final (Design made, int added) = add(kind, feeds: <int, Feed>{?freePortOf(kind, id): Wire(id)});
    Design design = made;
    for (final (int node, int port) in usesOf(id)) {
      if (portOf(node, port) is! PatternPort) design = design.set(node, port, Wire(added));
    }
    return (design, added);
  }

  /// Ports that say how much. A new noise does not go there by itself.
  static const Set<String> _amounts = <String>{'t', 's'};

  /// Connects a new noise or number so that the result shows it: to the next
  /// free port of the [selected] operation, or blended with what is there.
  Design mixIn(int source, int? selected) {
    if (result is! Wire) return set(Design.output, 0, Wire(source));
    final int at = selected ?? Design.output;
    if (at != Design.output && (this[at].kind.group == KindGroup.mix || this[at].kind.pattern != null)) {
      final int free = this[at].feeds.indexed
          .where(((int, Feed) feed) => feed.$2 is Level && !_amounts.contains(portOf(at, feed.$1).key) && refusal(source, at, feed.$1) == null)
          .map(((int, Feed) feed) => feed.$1)
          .firstWhere((int port) => true, orElse: () => -1);
      if (free >= 0) return set(at, free, Wire(source));
    }
    final (Design design, int blend) = after(kinds['blend']!, at == Design.output ? (result as Wire).from : at);
    return design.set(blend, 1, Wire(source));
  }

  /// Makes another operation of [id]. Its ports keep what is connected.
  Design turn(int id, NodeKind kind) {
    final List<Feed> before = this[id].feeds;
    Feed feed(int port) {
      if (port < before.length) {
        if (before[port] case final Wire wire when kind.ports[port] is! PatternPort || this[wire.from].coordinates == (kind.ports[port] as PatternPort).coordinates) {
          return wire;
        }
      }
      return Level(kind.ports[port].initial);
    }

    return _replace(DesignNode(id, kind, feeds: <Feed>[for (int port = 0; port < kind.ports.length; port++) feed(port)]));
  }

  /// The port of a new node of [kind] that takes [from].
  int? freePortOf(NodeKind kind, int from) {
    for (final (int i, Port port) in kind.ports.indexed) {
      if (port is! PatternPort || this[from].coordinates == port.coordinates) return i;
    }
    return null;
  }

  /// Removes nodes. What an operation worked on takes its place.
  Design remove(Set<int> ids) {
    Feed heir(Feed feed, Port port) {
      Feed at = feed;
      while (at is Wire && ids.contains(at.from)) {
        at = this[at.from].feeds.whereType<Wire>().firstOrNull ?? Level(port.initial);
      }
      // Only a noise can go where a noise is sampled.
      if (at is Wire && port is PatternPort && this[at.from].coordinates != port.coordinates) return Level(port.initial);
      return at;
    }

    return _with(
      nodes: <int, DesignNode>{
        for (final DesignNode node in nodes.values)
          if (!ids.contains(node.id))
            node.id: node.copy(feeds: <Feed>[
              for (final (int i, Feed feed) in node.feeds.indexed) heir(feed, node.kind.ports[i]),
            ]),
      },
      result: heir(result, portOf(Design.output, 0)),
    );
  }

  (Design, int) duplicate(int id) {
    final DesignNode node = this[id];
    final DesignNode copy = node.name.isEmpty
        ? node.copy(id: next)
        : node.copy(id: next, name: freeName(node.name.replaceFirst(RegExp(r'\d+$'), '')));
    return (_with(nodes: <int, DesignNode>{...nodes, next: copy}, next: next + 1), next);
  }

  Design rename(int id, String name) {
    if (!isNodeName(name)) throw FormatException('$name is not a name that a formula can use.');
    if (nodes.values.any((DesignNode node) => node.id != id && node.name == name)) {
      throw FormatException('Another node is called $name.');
    }
    return _replace(this[id].copy(name: name));
  }

  /// Edits the entry of a noise, a number or an engine value.
  Design edit(int id, void Function(Json data) write) {
    final Json data = Schemas.copy(this[id].data) as Json;
    write(data);
    return _replace(this[id].copy(data: data));
  }

  /// Makes the range from [low] to [high] fill 0 to 1.
  (Design, int) fit(double low, double high) {
    if (result case Wire(:final int from) when this[from].kind.id == 'fit') {
      if (this[from].feeds case <Feed>[_, Level(value: final double start), Level(value: final double end)]) {
        double at(double value) => start + value * (end - start);
        return (set(from, 1, Level(at(low))).set(from, 2, Level(at(high))), from);
      }
    }
    final (Design design, int id) = insert(kinds['fit']!, Design.output, 0);
    return (design.set(id, 1, Level(low)).set(id, 2, Level(high)), id);
  }

  /// Warps every noise that [port] of [to] gets, by [x] and [z].
  Design warpInto(int to, int port, Feed x, Feed z, double strength) {
    final Feed source = feedsOf(to)[port];
    if (source is! Wire) return this;
    final Set<int> kept = <int>{
      for (final Feed feed in <Feed>[x, z])
        if (feed is Wire) ...behind(feed.from),
    };
    final Set<int> area = behind(source.from).difference(kept);
    Design design = this;
    for (final int noise in area.where((int id) => this[id].kind == Sources.noise && this[id].coordinates == 2)) {
      final List<(int, int)> uses = usesOf(noise)
          .where(((int, int) use) => use == (to, port) || area.contains(use.$1) && portOf(use.$1, use.$2) is! PatternPort)
          .toList();
      if (uses.isEmpty) continue;
      final (Design added, int warp) = design.add(kinds['warp']!, feeds: <int, Feed>{0: Wire(noise), 1: x, 2: z, 3: Level(strength)});
      design = added;
      for (final (int node, int port) in uses) {
        design = design.set(node, port, Wire(warp));
      }
    }
    return design;
  }
}

/// `CELLULAR_HEIGHT` as `cellularHeight`.
String styleName(String style) {
  final List<String> words = style.toLowerCase().split(RegExp('[^a-z0-9]+')).where((String word) => word.isNotEmpty).toList();
  final String name = <String>[
    for (final (int i, String word) in words.indexed) i == 0 ? word : '${word[0].toUpperCase()}${word.substring(1)}',
  ].join();
  return isNodeName(name) ? name : 'noise';
}

/// [low] and [high] as short numbers with both of them inside.
(double, double) roundRange(double low, double high) {
  double step = 1;
  while (step * 100 > high - low) {
    step /= 10;
  }
  final int digits = step < 1 ? (math.log(1 / step) / math.ln10).round() : 0;
  double round(int steps) => double.parse((steps * step).toStringAsFixed(digits));
  return (round((low / step + 1e-6).floor()), round((high / step - 1e-6).ceil()));
}
