/// Which features and structures of mods a dimension lets through.
library;

import 'atlas.dart' show Json;
import 'mod_draft.dart';
import 'mod_json.dart';

/// Reads and changes `importedFeatures` or `importedStructures` of a dimension.
class ModControl {
  static const String features = 'importedFeatures', structures = 'importedStructures';
  static const String _exact = 'disabledExact', _families = 'disabled', _mods = 'mods', _enabled = 'enabled';
  final String setting;
  final Json _control;
  late final Set<String> _denied = <String>{for (final Object? each in asList(_control[_exact])) _plain('$each')};
  late final List<String> _groups = <String>[for (final Object? each in asList(_control[_families])) _plain('$each')];
  ModControl(this.setting, Json dimension) : _control = asJson(dimension[setting]) ?? const <String, dynamic>{};

  static String _plain(String id) => id.trim().toLowerCase();

  /// As IrisImportedStructureControl.matchesKey: an entry covers the names that go on after a border.
  static bool _covers(String entry, String key) =>
      entry.isNotEmpty &&
      key.startsWith(entry) &&
      (key.length == entry.length ||
          const <String>{':', '/', '_'}.contains(entry[entry.length - 1]) ||
          const <String>{'/', '_'}.contains(key[entry.length]));

  bool _grouped(String key) => _groups.any((String entry) => _covers(entry, key));
  bool names(String key) => _denied.contains(_plain(key));

  bool get _structures => setting == structures;
  bool get _allMods => _control[_mods] != false;

  /// Whether [key] is let through. [step] is the step of a feature of Minecraft where it is known.
  bool allows(String key, {String? step}) {
    final String id = _plain(key);
    if (_denied.contains(id) || _grouped(id)) return false;
    if (_structures) return true;
    if (!id.startsWith('minecraft:')) return _allMods;
    if (_control[_enabled] != true) return false;
    final List<String> only = _steps('steps'), never = _steps('disabledSteps');
    return step == null || (only.isEmpty || only.contains(step)) && !never.contains(step);
  }

  List<String> _steps(String name) => <String>[for (final Object? each in asList(_control[name])) '$each'.toLowerCase()];

  static Json _own(Json dimension, String setting) =>
      asJson(dimension[setting]) ?? (dimension[setting] = <String, dynamic>{});

  static void _tidy(Json dimension, String setting) {
    if (asJson(dimension[setting])?.isEmpty ?? false) dimension.remove(setting);
  }

  /// Keeps [key] from being placed by its mod, unless something does already.
  static void deny(Json dimension, String setting, String key, {String? step}) {
    if (ModControl(setting, dimension).allows(key, step: step)) listIn(_own(dimension, setting), _exact).add(key);
  }

  /// Keeps [key] from its mod because Iris places it. The entry comes on top of one that the pack has
  /// itself, so that [release] leaves that one.
  static void replace(Json dimension, String setting, String key) => listIn(_own(dimension, setting), _exact).add(key);

  /// Takes the entry of [replace] back.
  static void release(Json dimension, String setting, String key) {
    final Json? control = asJson(dimension[setting]);
    if (control == null) return;
    final int last = asList(control[_exact]).lastIndexWhere((Object? each) => _plain('$each') == _plain(key));
    if (last < 0) return;
    final List<Object?> exact = listIn(control, _exact)..removeAt(last);
    if (exact.isEmpty) control.remove(_exact);
    _tidy(dimension, setting);
  }

  static void forget(Json dimension, String setting, String key) {
    final Json? control = asJson(dimension[setting]);
    if (control == null) return;
    dropFrom(control, _exact, (Object? each) => _plain('$each') == _plain(key));
    _tidy(dimension, setting);
  }

  /// Lets [key] through again. Where a setting for many held it back, that goes and the rest of
  /// [others], by the step of those of Minecraft, stays denied by name.
  static void allow(Json dimension, String setting, String key, {required Map<String, String?> others}) {
    forget(dimension, setting, key);
    final String? step = others[key];
    if (ModControl(setting, dimension).allows(key, step: step)) return;
    final ModControl before = ModControl(setting, dimension);
    final List<String> held = <String>[
      for (final MapEntry<String, String?> other in others.entries)
        if (other.key != key && !before.allows(other.key, step: other.value) && !before.names(other.key)) other.key,
    ];
    final Json control = _own(dimension, setting);
    dropFrom(control, _families, (Object? each) => _covers(_plain('$each'), _plain(key)));
    if (setting == features) {
      if (!_plain(key).startsWith('minecraft:')) {
        if (control[_mods] == false) control[_mods] = true;
      } else {
        control[_enabled] = true;
        if (step != null) {
          dropFrom(control, 'disabledSteps', (Object? each) => '$each'.toLowerCase() == step);
          final List<Object?> only = asList(control['steps']);
          if (only.isNotEmpty && !only.any((Object? each) => '$each'.toLowerCase() == step)) listIn(control, 'steps').add(step.toUpperCase());
        }
      }
    }
    final ModControl now = ModControl(setting, dimension);
    final List<String> loose = held.where((String other) => now.allows(other, step: others[other])).toList();
    if (loose.isNotEmpty) listIn(control, _exact).addAll(loose);
    _tidy(dimension, setting);
  }
}
