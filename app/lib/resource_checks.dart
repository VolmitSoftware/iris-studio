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

bool _sameWater(ResourceFacts? a, ResourceFacts? b) =>
    a == null || b == null
    ? identical(a, b)
    : jsonEncode(a.waterPolicy) == jsonEncode(b.waterPolicy) &&
          '${a.fillingFluids}' == '${b.fillingFluids}' &&
          jsonEncode(_underground(a)) == jsonEncode(_underground(b)) &&
          '${a._disabled}' == '${b._disabled}';

/// The cave pools that policies fall back on, and the biomes of the water caves.
Json _underground(ResourceFacts facts) => objectOrEmpty(facts._water?['underground']);

/// Whether a dimension names a biome for its grottos or sinking rivers.
bool _waterCave(Link link) => link.trail.first == 'hydrology' && link.trail.last == 'biome';

bool _carved(ResourceFacts facts, Object? caves) => flagOr(
  objectOrEmpty(_underground(facts)[caves])['enabled'],
  caves == 'grottos' ? IrisGrottos.enabled : IrisSinkingRivers.enabled,
);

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
          'biomes' when _waterCave(link) => _carved(facts[path]!, link.trail[2]),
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
