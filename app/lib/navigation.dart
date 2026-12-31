import 'dart:collection';

import 'atlas.dart';
import 'pack_kinds.dart' show settingWords;
import 'schema.dart';
import 'setting_options.dart';
import 'site_ground.dart' show hasNoEffect;

/// The setting at [steps] in words, such as "Layers 1 › Palette 2 › Block".
String settingTitle(Iterable<Object?> steps) {
  final List<String> parts = <String>[];
  for (final Object? step in steps) {
    if (step is! int) {
      parts.add(settingWords('$step'));
    } else if (parts.isEmpty) {
      parts.add('Item ${step + 1}');
    } else {
      parts.last = '${parts.last} ${step + 1}';
    }
  }
  return parts.join(' › ');
}

/// The place of a setting as a person reads it, where lists start at one.
String trailLabel(Iterable<Object?> steps) =>
    steps.map((Object? step) => step is int ? '#${step + 1}' : '$step').join(' › ');

/// One line of the settings list: a setting of the branch at [trail] or,
/// without a key, the line over the [unset] ones it could still have.
typedef SettingRow = ({List<dynamic> trail, dynamic key, int unset});

/// The lines of the branch at [from] and of every open one inside it. Each
/// has its own settings first and then the ones that it could still have.
/// [shown] narrows down the settings of the first branch only.
List<SettingRow> settingRows(
  Object? document, {
  List<dynamic> from = const <dynamic>[],
  required bool Function(List<dynamic> trail) open,
  required List<String> Function(List<dynamic> trail) unset,
  bool Function(dynamic key)? shown,
}) {
  final List<SettingRow> rows = <SettingRow>[];
  void add(List<dynamic> trail, Object? value) {
    final bool first = trail.length == from.length;
    final Iterable<dynamic> keys = value is Map ? value.keys : Iterable<int>.generate((value as List).length);
    for (final dynamic key in keys) {
      if (first && shown != null && !shown(key)) continue;
      rows.add((trail: trail, key: key, unset: 0));
      final Object? inner = value is Map ? value[key] : (value as List)[key as int];
      if (inner is! Map && inner is! List) continue;
      final List<dynamic> next = <dynamic>[...trail, key];
      if (open(next)) add(next, inner);
    }
    final List<String> missing = unset(trail);
    if (missing.isNotEmpty) {
      rows.add((trail: trail, key: null, unset: missing.length));
      rows.addAll(missing.map((String key) => (trail: trail, key: key, unset: 0)));
    } else if (keys.isEmpty && trail.isNotEmpty) {
      rows.add((trail: trail, key: null, unset: 0));
    }
  }

  add(from, from.fold<Object?>(document, (Object? value, dynamic step) => (value as dynamic)[step]));
  return rows;
}

/// A literal path through the current JSON document. An absent list uses
/// its first slot. Existing lists keep every actual slot, including repeats.
class SettingPath {
  final List<dynamic> steps;
  final Setting schema;
  final bool exists;
  final int firstMissing;
  final dynamic value;

  /// The last step and all steps as [_flat] text, compared on every key press.
  final String _name, _place;
  SettingPath._(
    this.steps,
    this.schema,
    this.exists,
    this.firstMissing,
    this.value,
    this._name,
    this._place,
  );
  late final String _doc = schema.doc.toLowerCase();
  late final String _text = exists && value is! Map && value is! List
      ? '$value'.toLowerCase()
      : '';

  String get key => '${steps.last}';

  /// The keys as the rows show them.
  String get label => steps.map((dynamic step) => step is int ? 'Item ${step + 1}' : '$step').join(' › ');
  bool get buildsParents => firstMissing < steps.length - 1;

  /// Whether it is somewhere inside the setting at [trail].
  bool isIn(List<dynamic> trail) =>
      steps.length > trail.length && Iterable<int>.generate(trail.length).every((int i) => steps[i] == trail[i]);
  static final RegExp _between = RegExp(r'[\s._/\-›]+');
  static String _flat(String query) =>
      query.toLowerCase().replaceAll(_between, '');

  /// [flat] is [text] without what separates words, [text] is in lower case.
  int _score(String flat, String text) {
    if (_name == flat) return 0;
    if (_name.startsWith(flat)) return 1;
    if (_name.contains(flat)) return 2;
    if (_place.contains(flat)) return 3;
    if (_text.contains(text)) return 4;
    return _doc.contains(text) ? 5 : -1;
  }

  static List<SettingPath> search(
    List<SettingPath> all,
    String query, {
    bool setOnly = false,
  }) {
    final buckets = List.generate(6, (i) => <SettingPath>[]);
    final String flat = _flat(query), text = query.toLowerCase();
    for (final path in all) {
      if (setOnly && !path.exists) continue;
      final i = query.isEmpty ? 0 : path._score(flat, text);
      if (i >= 0) buckets[i].add(path);
    }
    return buckets.expand((b) => b).toList();
  }

  /// Browse existing values without a depth limit. For omitted branches, a
  /// shared (or recursive) definition needs only one shortest route in each
  /// top-level group. Opening a subobject makes that object the search root.
  static List<SettingPath> discover(
    Schemas schemas,
    String type,
    dynamic document, {
    List<dynamic> from = const [],
  }) {
    final queue =
        Queue<({List<dynamic> path, String place, Json raw, dynamic value, int missing})>();
    final paths = <SettingPath>[];
    final definitions = <String>{};
    final Map<Object?, String> names = <Object?, String>{};
    String flat(Object? step) =>
        names[step] ??= _flat(step is int ? '#${step + 1}' : '$step');
    dynamic start = document;
    for (final step in from) {
      start = start[step];
    }
    queue.add((
      path: from,
      place: from.map(flat).join(),
      raw: schemas.at(type, document, from),
      value: start,
      missing: -1,
    ));
    while (queue.isNotEmpty) {
      final node = queue.removeFirst();
      final schema = node.missing < 0
          ? schemas.resolve(node.raw, node.value)
          : schemas.resolve(node.raw);
      final String? label = schema.definition;
      if (node.missing >= 0 &&
          label != null &&
          !definitions.add('${node.path[from.length]}/$label')) {
        continue;
      }
      final available = schema['properties'] as Json? ?? {};
      final v = node.value;
      final list = v is List || node.missing >= 0 && schema['type'] == 'array';
      final children = <dynamic>[
        if (list && v is List)
          for (int i = 0; i < v.length; i++) i,
        if (list && (v is! List || v.isEmpty) && schema['items'] != null) 0,
        if (!list && v is Map) ...v.keys,
        if (!list)
          for (final key in available.keys)
            if ((v is! Map || !v.containsKey(key)) && !hasNoEffect(type, document, node.path, key)) key,
      ];
      for (final step in children) {
        final path = [...node.path, step];
        final String place = '${node.place}${flat(step)}';
        final child = schemas.property(schema, step);
        final has =
            v is Map && v.containsKey(step) ||
            v is List && step is int && step < v.length;
        final first = node.missing >= 0
            ? node.missing
            : has
            ? -1
            : node.path.length;
        final value = has ? v[step] : null;
        final resolved = has
            ? schemas.resolve(child, value)
            : schemas.resolve(child);
        if (step is String || has && value is! Map && value is! List) {
          paths.add(
            SettingPath._(
              path,
              resolved,
              has,
              first < 0 ? path.length : first,
              value,
              step is int ? '$step' : flat(step),
              place,
            ),
          );
        }
        if (value is Map ||
            value is List ||
            !has &&
                (resolved['type'] == 'object' || resolved['type'] == 'array')) {
          queue.add((path: path, place: place, raw: child, value: value, missing: first));
        }
      }
    }
    return paths;
  }

  /// Create the necessary ancestors without converting an existing reference
  /// or replacing a sibling. Each missing container uses the Iris schema.
  dynamic create(
    Schemas schemas,
    String type,
    dynamic document,
    String? Function(String) reference,
  ) {
    final root = Schemas.copy(document);
    dynamic owner = root;
    Json raw = schemas.root(type, document);
    for (final step in steps) {
      final parent = schemas.resolve(raw, owner);
      raw = schemas.property(parent, step);
      if (owner is List && step is int && step == owner.length) {
        owner.add(schemas.initial(raw, reference: reference));
      } else if (owner is Json && !owner.containsKey(step)) {
        owner[step] = schemas.initial(raw, reference: reference);
      } else if (owner is! Json && owner is! List) {
        throw const FormatException(
          'This path crosses a value or reference. Open that value first.',
        );
      }
      owner = owner[step];
    }
    return root;
  }
}

/// Resolve a UI trail after undo, a move or a change of value format.
List<dynamic> validTrail(dynamic document, Iterable<dynamic> trail) {
  final valid = <dynamic>[];
  dynamic current = document;
  for (final key in trail) {
    if (!(current is Map && current.containsKey(key) ||
        current is List && key is int && key >= 0 && key < current.length)) {
      break;
    }
    current = current[key];
    if (current is! Map && current is! List) break;
    valid.add(key);
  }
  return valid;
}
