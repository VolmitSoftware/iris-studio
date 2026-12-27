part of 'resources.dart';

/// The links that image maps make. A dimension decides what the colors of a
/// map refer to.
class _ImageLinks {
  final List<String> errors = <String>[];
  final Map<String, List<Link>> links = <String, List<Link>>{};
  final Map<String, Set<(String, String)>> water =
      <String, Set<(String, String)>>{};

  _ImageLinks(Pack pack, PackPaths paths, Map<String, ResourceFacts> facts) {
    final Set<String> linked = <String>{};
    for (final String path in paths.byType['dimensions'] ?? const <String>[]) {
      if (facts[path]?._bindings case final MapBindings bindings) {
        try {
          _bind(pack, path, bindings, linked);
        } on FormatException {
          // The facts of the damaged map already report it.
        }
      }
    }
  }

  void _bind(
    Pack pack,
    String path,
    MapBindings bindings,
    Set<String> linked,
  ) {
    errors.addAll(
      bindings.errors(pack).map((String error) => '$path  /  $error'),
    );
    for (final Json item in bindings.items) {
      final String? type = switch (item['application']) {
        'REGION' => 'regions',
        'BIOME' => 'biomes',
        'SURFACE_BLOCK' => 'blocks',
        'TERRAIN_HEIGHT' || 'MASK' || 'CUSTOM' || _ => null,
      };
      if (type == null) continue;
      final String source = 'image-maps/${item['map']}.json';
      if (type != 'blocks') {
        (water[path] ??= <(String, String)>{}).add((source, type));
      }
      if (!pack.files.containsKey(source) || !linked.add('$source $type')) {
        continue;
      }
      final Json doc = pack.read(source);
      void track(dynamic value, List<dynamic> trail) {
        if (value is! String || value.isEmpty) return;
        final String? dest = targetPath(type, value);
        if (dest == null || type == 'blocks' && !pack.files.containsKey(dest)) {
          return;
        }
        (links[source] ??= <Link>[]).add(
          Link(source, dest, type, value, trail),
        );
      }

      if (doc['colors'] case final Json colors) {
        for (final MapEntry<String, dynamic> entry in colors.entries) {
          track(entry.value, <dynamic>['colors', entry.key]);
        }
      }
      track(doc['fallbackTarget'], <dynamic>['fallbackTarget']);
    }
  }
}

/// The settings that make Iris refuse [dimensions] because a region, or one in another layer, has land from elsewhere.
Map<String, SettingLocation> _landProblemsOf(Map<String, ResourceFacts> facts, Map<String, List<Link>> uses, Iterable<String> dimensions) {
  String? landIn(String dimension) => uses[dimension]
      ?.where((Link link) => link.type == 'regions' && link.trail.first == 'regions' && (facts[link.to]?.land ?? false))
      .firstOrNull
      ?.to;
  final Map<String, SettingLocation> problems = <String, SettingLocation>{};
  for (final String path in dimensions) {
    void report(List<dynamic> trail, String region) =>
        problems['$path  /  ${trailLabel(trail)}   does not go with the land of $region'] = (file: path, trail: trail);
    if (landIn(path) case final String region) {
      for (final String key in facts[path]?._withoutLand ?? const <String>[]) {
        report(<dynamic>[key], region);
      }
    }
    for (final Link link in uses[path] ?? const <Link>[]) {
      if (link.type != 'dimensions' || link.to == path || !refusedBesideLand.contains(link.trail.first)) continue;
      if (landIn(link.to) case final String region) report(link.trail, region);
    }
  }
  return problems;
}

/// The files that the dimensions use, directly or through other files.
class _Reach {
  final Set<String> files = <String>{};
  final Map<String, Link> broken = <String, Link>{};
  final List<String> errors = <String>[];
  final Map<String, SettingLocation> locations = <String, SettingLocation>{};

  _Reach(Pack pack, PackPaths paths, Map<String, List<Link>> uses) {
    final Set<String> visiting = <String>{};
    void visit(String path) {
      if (!files.add(path)) return;
      visiting.add(path);
      for (final Link link in uses[path] ?? const <Link>[]) {
        if (link.type == 'blocks' && visiting.contains(link.to)) {
          final String detail =
              '$path  /  ${trailLabel(link.trail)} creates a circular block reference to ${link.to}';
          errors.add(detail);
          locations[detail] = (file: path, trail: link.trail);
        } else if (!pack.files.containsKey(link.to)) {
          final String message =
              '$path  /  ${trailLabel(link.trail)} needs ${link.to}';
          broken[message] = link;
          errors.add(message);
        } else {
          visit(link.to);
        }
      }
      visiting.remove(path);
    }

    (paths.byType['dimensions'] ?? const <String>[]).forEach(visit);
  }
}

/// What one file says about the layout of a structure: the pieces that name no
/// object, the ones that may follow the ground nowhere, the settings of a site, a
/// compound or an assembly and how many entries a list has.
typedef _LayoutFacts = ({
  List<List<dynamic>> nameless,
  List<(List<dynamic>, Object)> level,
  Json? site,
  Json? compound,
  Json? assembly,
  int entries, //
});

final Expando<_LayoutFacts> _layoutFacts = Expando<_LayoutFacts>();

_LayoutFacts _layoutOf(Pack pack, String path) {
  final Uint8List file = pack.files[path]!;
  if (_layoutFacts[file] case final _LayoutFacts known) return known;
  Object? doc;
  try {
    doc = jsonDecode(utf8.decode(file));
  } on FormatException {
    // The facts of the damaged file already report it.
  }
  final List<List<dynamic>> nameless = <List<dynamic>>[];
  final List<(List<dynamic>, Object)> level = <(List<dynamic>, Object)>[];
  void scan(Object? value, List<dynamic> trail) {
    if (value is List<dynamic>) {
      for (final (int i, Object? item) in value.indexed) {
        scan(item, <dynamic>[...trail, i]);
      }
    } else if (value is String) {
      if (value.startsWith('snippet/') && !mayFollowGround(trail)) level.add((trail, value));
    } else if (value is Json) {
      if (value.containsKey('followGround') && !mayFollowGround(trail)) level.add((trail, value));
      value.forEach((String key, Object? item) {
        final List<dynamic> at = <dynamic>[...trail, key];
        if (key == 'place' && item is List<dynamic>) {
          if (item.isEmpty || item.any((Object? name) => name is String && name.trim().isEmpty)) nameless.add(at);
        } else {
          scan(item, at);
        }
      });
    }
  }

  final Object? layout = doc is Json ? doc['layout'] : null;
  path.startsWith('structures/') ? scan(layout, const <dynamic>['layout']) : scan(doc, const <dynamic>[]);
  return _layoutFacts[file] = (
    nameless: nameless,
    level: level,
    site: layout is Json && layout['site'] is Json ? layout['site'] as Json : null,
    compound: layout is Json && layout['compound'] is Json ? layout['compound'] as Json : null,
    assembly: layout is Json && layout['assembly'] is Json ? layout['assembly'] as Json : null,
    entries: doc is List<dynamic> ? doc.length : 1,
  );
}

/// The layouts of [structures] that make Iris refuse the whole pack: a site with
/// nothing on it, pieces without an object, and unknown values in their snippets.
Map<String, SettingLocation> _layoutProblems(Pack pack, Map<String, ResourceFacts> facts, Map<String, List<Link>> uses, Iterable<String> structures) {
  final Map<String, SettingLocation> problems = <String, SettingLocation>{};
  void report(String path, List<dynamic> trail, String text) =>
      problems['$path  /  ${trailLabel(trail)}   $text'] = (file: path, trail: trail);

  final Set<String> seen = <String>{};
  void pieces(String path) {
    if (!seen.add(path) || !pack.files.containsKey(path)) return;
    for (final List<dynamic> trail in _layoutOf(pack, path).nameless) {
      report(path, trail, 'needs an object');
    }
    for (final String issue in facts[path]?.unplanned ?? const <String>[]) {
      problems[issue] = facts[path]!.locations[issue]!;
    }
    for (final Link link in uses[path] ?? const <Link>[]) {
      if (link.type.startsWith('snippet/')) pieces(link.to);
    }
  }

  void keep(String path, Json site) {
    for (final String key in laidOnLand) {
      if (site[key] != null) report(path, <dynamic>['layout', 'site', key], 'does not go with ground $keptGround');
    }
    for (final String list in const <String>['center', 'objects']) {
      for (final _PlacedPiece piece in _placedIn(pack, facts, site, list)) {
        if (piece.doors.isEmpty) continue;
        report(path, <dynamic>['layout', 'site', list, piece.entry, 'place', piece.place], '${piece.key} has doors, which do not go with ground $keptGround');
      }
    }
  }

  bool holds(Object? list) =>
      list is List<dynamic> &&
      list.any((Object? entry) {
        final String? file = entry is String ? targetPath('snippet/layout-piece', entry) : null;
        // A missing file is reported by its link.
        return file == null || !pack.files.containsKey(file) || _layoutOf(pack, file).entries > 0;
      });

  for (final String path in structures) {
    pieces(path);
    final _LayoutFacts layout = _layoutOf(pack, path);
    if (layout.site case final Json site) {
      if (!holds(site['objects']) && !holds(site['center'])) report(path, const <dynamic>['layout', 'site'], 'needs objects or a center');
      if (keepsLand(site)) keep(path, site);
    }
    if (layout.compound case final Json compound when keepsLand(compound)) {
      report(path, const <dynamic>['layout', 'compound', 'ground'], '$keptGround only goes with a site');
    }
    for (final (List<dynamic> trail, Object piece) in layout.level) {
      if (snippetEntries(pack, 'snippet/layout-piece', piece).any((Json each) => flagOr(each['followGround'], IrisLayoutPiece.followGround))) {
        report(path, <dynamic>[...trail, 'followGround'], 'works only in an assembly and for the buildings of a town');
      }
    }
    if (layout.assembly case final Json assembly) {
      _AssemblyCheck(pack, facts, assembly, (List<dynamic> trail, String text) {
        report(path, <dynamic>['layout', 'assembly', ...trail], text);
      });
    }
  }
  return problems;
}

bool _sameWater(ResourceFacts? a, ResourceFacts? b) =>
    a == null || b == null
    ? identical(a, b)
    : jsonEncode(a.waterPolicy) == jsonEncode(b.waterPolicy) &&
          '${a.fillingFluids}' == '${b.fillingFluids}' &&
          jsonEncode(_underground(a)) == jsonEncode(_underground(b)) &&
          '${a._disabled}' == '${b._disabled}';

/// The cave pools that policies fall back on, and the biomes of the water caves.
Json _underground(ResourceFacts facts) => objectOrEmpty(facts._water?['underground']);

/// Whether a dimension names a biome for its grottos.
bool _waterCave(Link link) => link.trail.first == 'hydrology' && link.trail.last == 'biome';

bool _grottos(ResourceFacts facts) => flagOr(objectOrEmpty(_underground(facts)['grottos'])['enabled'], IrisGrottos.enabled);

/// Which water policies the dimensions with hydrology reach, and whether the
/// fluids they name exist there.
class _WaterUse {
  final Map<String, Set<String>> _fluids = <String, Set<String>>{};
  final Map<String, Set<String>> _owners = <String, Set<String>>{};
  final List<String> errors = <String>[];
  final Map<String, SettingLocation> locations = <String, SettingLocation>{};

  _WaterUse(
    Pack pack,
    PackPaths paths,
    Map<String, ResourceFacts> facts,
    Map<String, List<Link>> uses,
    _ImageLinks images,
  ) {
    for (final String path in paths.byType['dimensions'] ?? const <String>[]) {
      if (facts[path]?.fillingFluids case final Set<String> names) {
        _fluids[path] = names;
      }
    }
    for (final String dimension in _fluids.keys) {
      _walk(pack, dimension, facts, uses, images);
    }
    for (final String path in _owners.keys.toList()..sort()) {
      final Json? policy = facts[path]?.waterPolicy;
      if (policy == null) continue;
      final Set<String> names = fluids(path)!;
      for (final String owner in _owners[path]!) {
        for (final WaterProblem issue in waterPolicyProblems(
          policy,
          names,
          dimension: facts[owner]!.waterPolicy ?? const <String, dynamic>{},
          hydrology: facts[owner]!._water!,
        )) {
          final Object? fluid = issue.trail
              .skip(1)
              .fold<Object?>(policy, (Object? value, Object? key) => value is Json ? value[key] : null);
          final Iterable<String> missing = issue.trail.last == 'fluid'
              ? _owners[path]!.where((String o) => !_fluids[o]!.contains(fluid)).map(loadKey)
              : const <String>[];
          final String context = missing.isEmpty ? '' : ' Check ${missing.join(", ")}.';
          final String detail =
              '$path  /  ${trailLabel(issue.trail)}   ${issue.message}$context';
          if (locations.containsKey(detail)) continue;
          errors.add(detail);
          locations[detail] = (file: path, trail: issue.trail);
        }
      }
    }
  }

  /// The files whose water policy a dimension with water reads.
  Iterable<String> get users => <String>{..._fluids.keys, ..._owners.keys}.toList()..sort();

  /// Only offer fluid names that work in every enabled dimension using
  /// this policy. A disconnected draft can still use its primary dimension.
  Set<String>? fluids(String path) {
    final Set<String>? owners = _owners[path];
    if (owners == null) return null;
    final Set<String> allowed = <String>{..._fluids[owners.first]!};
    for (final String dimension in owners.skip(1)) {
      allowed.retainAll(_fluids[dimension]!);
    }
    return allowed;
  }

  void _walk(
    Pack pack,
    String dimension,
    Map<String, ResourceFacts> facts,
    Map<String, List<Link>> uses,
    _ImageLinks images,
  ) {
    final Set<(String, int)> disabled = facts[dimension]!._disabled;
    // A positive width and a biome list can come from different levels.
    // Only follow an inherited list when a surface biome can place it.
    final List<(String, bool, String?)> pending = <(String, bool, String?)>[(dimension, false, null)];
    final Set<(String, bool, String?)> seen = <(String, bool, String?)>{};
    final Json? base = facts[dimension]!.waterPolicy;
    for (final (String source, String type)
        in images.water[dimension] ?? const <(String, String)>{}) {
      for (final Link link in uses[source] ?? const <Link>[]) {
        if (link.type == type) {
          pending.add((
            link.to,
            numberOr(base?['shoreBiomeWidth'], 0) > 0,
            base?['shoreBiomes'] is List ? dimension : null,
          ));
        }
      }
    }
    while (pending.isNotEmpty) {
      final (String, bool, String?) state = pending.removeLast();
      final (String path, bool inheritedWidth, String? inheritedList) = state;
      if (!seen.add(state) || !pack.files.containsKey(path)) continue;
      final bool biome = path.startsWith('biomes/');
      if (biome || path.startsWith('regions/')) {
        (_owners[path] ??= <String>{}).add(dimension);
      }
      final Json? policy = facts[path]?.waterPolicy;
      final Object? width = policy?['shoreBiomeWidth'];
      final bool wide = width is num ? width > 0 : inheritedWidth;
      final String? source = policy?['shoreBiomes'] is List
          ? path
          : inheritedList;
      if (biome && wide && source != null) {
        for (final Link link in uses[source] ?? const <Link>[]) {
          if (link.type == 'biomes' && link.trail.first == 'hydrologyPolicy') {
            pending.add((link.to, false, null));
          }
        }
      }
      for (final Link link in uses[path] ?? const <Link>[]) {
        final Object? key = link.trail.first;
        final bool follows = switch (link.type) {
          'regions' => key == 'regions' || key == 'focusRegion',
          // Water caves take the shape of their passages, not their biomes.
          'caves' => key != 'hydrology',
          'biomes' when _waterCave(link) => _grottos(facts[path]!),
          'biomes' =>
            path.startsWith('caves/') ||
                const <String>{
                  'focus', 'landBiomes', 'seaBiomes', 'shoreBiomes',
                  'caveBiomes', 'children', 'floatingChildBiomes',
                  'carvingBiome', 'carving', 'subterrainFeatures', 'caves', //
                }.contains(key),
          _ => false,
        };
        if (!follows) continue;
        if (path == dimension &&
            link.trail.length > 1 &&
            link.trail[1] is int &&
            disabled.contains((key, link.trail[1]))) {
          continue;
        }
        final bool surface =
            link.type == 'regions' ||
            const <String>{
              'focus', 'landBiomes', 'seaBiomes', 'children', //
            }.contains(key);
        pending.add((link.to, surface && wide, surface ? source : null));
      }
    }
  }
}
