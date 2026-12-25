import 'package:iris_studio/atlas.dart' show Json;

/// Checks documents against exported JSON schemas the way VSCode and Zed do:
/// what stands beside a reference counts too.
class SchemaValidator {
  final Map<String, Json> files;
  SchemaValidator(this.files);

  static const Set<String> _notes = <String>{r'$schema', 'title', 'description', 'default', 'definitions', 'errorMessage', 'patternErrorMessage'};

  /// The problems of [value] by their place, or none.
  List<String> check(String file, Object? value) => _check(files[file]!, file, value, '').toSet().toList();

  (Json, String) _resolve(String reference, String file) {
    final [String path, String pointer] = reference.split('#');
    final String target = path.isEmpty ? file : Uri.parse(file).resolve(path).path;
    Object? node = files[target] ?? (throw StateError('$file refers to $reference'));
    for (final String step in pointer.split('/').skip(1)) {
      node = switch (node) {
        final Json object => object[step],
        final List<dynamic> list => list[int.parse(step)],
        _ => null,
      };
    }
    if (node is! Json) throw StateError('$file refers to $reference');
    return (node, target);
  }

  static bool _is(String type, Object? value) => switch (type) {
    'object' => value is Json,
    'array' => value is List,
    'string' => value is String,
    'boolean' => value is bool,
    'integer' => value is int || value is double && value == value.truncateToDouble(),
    'number' => value is num,
    'null' => value == null,
    _ => throw StateError('Unknown type $type'),
  };

  static final Map<String, RegExp> _patterns = <String, RegExp>{};
  static RegExp _pattern(String text) =>
      _patterns[text] ??= RegExp(text.replaceFirst('(?i)', ''), caseSensitive: !text.startsWith('(?i)'));

  List<String> _check(Json schema, String file, Object? value, String at) {
    final List<String> found = <String>[];
    void fail(String problem) => found.add('$at   $problem');
    List<List<String>> each(Object? options) => <List<String>>[
      for (final Object? option in options! as List<dynamic>) _check(option! as Json, file, value, at),
    ];
    for (final MapEntry<String, dynamic>(:String key, value: Object? rule) in schema.entries) {
      switch (key) {
        case r'$ref':
          final (Json target, String where) = _resolve(rule! as String, file);
          found.addAll(_check(target, where, value, at));
        case 'type':
          final List<Object?> types = rule is List<dynamic> ? rule : <Object?>[rule];
          if (!types.any((Object? type) => _is(type! as String, value))) fail('${schema['errorMessage'] ?? 'is not $rule'}');
        case 'enum':
          if (!(rule! as List<dynamic>).contains(value)) fail('$value is not listed');
        case 'const':
          if (value != rule) fail('$value is not $rule');
        case 'pattern':
          if (value is String && !_pattern(rule! as String).hasMatch(value)) {
            fail('${schema['patternErrorMessage'] ?? '$value does not match'}');
          }
        case 'minimum':
          if (value is num && value < (rule! as num)) fail('$value is below $rule');
        case 'maximum':
          if (value is num && value > (rule! as num)) fail('$value is above $rule');
        case 'minLength':
          if (value is String && value.length < (rule! as int)) fail('is too short');
        case 'minItems':
          if (value is List && value.length < (rule! as int)) fail('has too few entries');
        case 'maxItems':
          if (value is List && value.length > (rule! as int)) fail('has too many entries');
        case 'items':
          if (value is List) {
            for (final (int i, Object? entry) in value.indexed) {
              found.addAll(_check(rule! as Json, file, entry, '$at/$i'));
            }
          }
        case 'required':
          if (value is Json) {
            for (final Object? name in rule! as List<dynamic>) {
              if (!value.containsKey(name)) fail('misses $name');
            }
          }
        case 'properties':
          if (value is Json) {
            for (final MapEntry<String, dynamic> property in (rule! as Json).entries) {
              if (value.containsKey(property.key)) {
                found.addAll(_check(property.value as Json, file, value[property.key], '$at/${property.key}'));
              }
            }
          }
        case 'additionalProperties':
          if (value is Json) {
            for (final String name in value.keys) {
              if ((schema['properties'] as Json? ?? const <String, dynamic>{}).containsKey(name)) continue;
              if (rule == false) {
                fail('does not know $name');
              } else if (rule is Json) {
                found.addAll(_check(rule, file, value[name], '$at/$name'));
              }
            }
          }
        case 'propertyNames':
          if (value is Json) {
            for (final String name in value.keys) {
              found.addAll(_check(rule! as Json, file, name, '$at/$name'));
            }
          }
        case 'allOf':
          each(rule).forEach(found.addAll);
        case 'anyOf' || 'oneOf':
          final List<List<String>> all = each(rule);
          found.addAll(all.firstWhere((List<String> option) => option.isEmpty, orElse: () => all.first));
        case 'if':
          if (_check(rule! as Json, file, value, at).isEmpty) {
            found.addAll(_check(schema['then'] as Json, file, value, at));
          }
        case 'then':
          break;
        default:
          if (!_notes.contains(key)) throw StateError('Unknown keyword $key in $file');
      }
    }
    return found;
  }
}

/// A glob of the settings of VSCode as its JSON support reads it.
RegExp _glob(String pattern) {
  final StringBuffer text = StringBuffer(r'^(?:.*/)?');
  for (int i = 0; i < pattern.length; i++) {
    if (pattern.startsWith('**/', i)) {
      text.write('(?:[^/]*/)*');
      i += 2;
      continue;
    }
    text.write(switch (pattern[i]) {
      '*' => '[^/]*',
      '{' => '(?:',
      '}' => ')',
      ',' => '|',
      '/' => '/',
      final String letter => RegExp.escape(letter),
    });
  }
  return RegExp('$text\$');
}

/// Whether the last of [patterns] that fits [path] takes it in.
bool matchesFile(List<String> patterns, String path) {
  bool match = false;
  for (final String pattern in patterns) {
    final bool out = pattern.startsWith('!');
    final String glob = pattern.substring(out ? 1 : 0);
    if (_glob(glob.startsWith('/') ? glob.substring(1) : glob).hasMatch(path)) match = !out;
  }
  return match;
}
