import 'dart:convert';
import 'dart:typed_data';

import 'atlas.dart';
import 'navigation.dart' show settingTitle;
import 'object_doors.dart';
import 'pack.dart';
import 'pack_keys.dart';
import 'pack_paths.dart';
import 'resources.dart';
import 'schema.dart';

class TemplateField {
  final List<dynamic> trail;
  final Object value;
  final Json schema;
  TemplateField(this.trail, this.value, this.schema);
  String get id => jsonEncode(trail);
  String get label => settingTitle(trail);

  Object parse(String input) {
    if (value is String) return input;
    if (value is bool) return bool.parse(input);
    final num? parsed =
        schema['type'] == 'integer' ||
            (value is int && schema['type'] != 'number')
        ? int.tryParse(input)
        : num.tryParse(input);
    if (parsed == null ||
        !parsed.isFinite ||
        parsed < (schema['minimum'] ?? -double.infinity) ||
        parsed > (schema['maximum'] ?? double.infinity)) {
      throw FormatException('Check the value for $label.');
    }
    return parsed;
  }
}

/// The archive keeps library metadata outside the tree copied into Iris.
class StudioTemplate {
  final String name, root;
  final ResourceIndex index;
  final List<TemplateField> parameters;
  Pack get source => index.pack;
  String get type => Schemas.forPath(root);
  bool get project => type == 'dimensions';

  StudioTemplate._(this.name, this.root, this.index, this.parameters);

  static List<TemplateField> fields(Pack source, String file, Schemas schemas) {
    if (!file.endsWith('.json')) return [];
    final type = Schemas.forPath(file);
    final doc = source.read(file);
    final result = <TemplateField>[];
    final nested = <TemplateField>[];
    void visit(dynamic v, List<dynamic> trail, Json raw) {
      final schema = schemas.resolve(raw, v);
      if (v is Json) {
        for (final e in v.entries) {
          if (e.key != r'$schema') {
            visit(e.value, [...trail, e.key], schemas.property(schema, e.key));
          }
        }
      } else if (v is List) {
        for (final (i, item) in v.indexed) {
          visit(item, [...trail, i], schemas.property(schema, i));
        }
      } else if (v != null && schema.resource == null && !(schema.options?.blocks ?? false)) {
        final field = TemplateField(trail, v, schema);
        if (trail.length > 1) {
          nested.add(field);
        } else if (field.trail.single == 'name') {
          result.insert(0, field);
        } else {
          result.add(field);
        }
      }
    }

    visit(doc, [], schemas.root(type, doc));
    // Keep the resource's own settings in view even when the document
    // starts with hundreds of nested deposit or placement parameters.
    return result..addAll(nested);
  }

  factory StudioTemplate.capture(
    ResourceIndex index,
    String file,
    String name,
    Schemas schemas, {
    Set<String> editable = const {},
  }) {
    final source = index.pack;
    final project = Schemas.forPath(file) == 'dimensions';
    final paths = project ? source.files.keys : index.dependencies(file);
    final files = <String, Uint8List>{};
    for (final path in paths) {
      final bytes = source.files[path];
      if (bytes == null) throw FormatException('Missing dependency $path');
      files[path] = bytes;
    }
    return StudioTemplate._validate(
      name,
      file,
      Pack(project ? loadKey(file) : source.key, files),
      schemas,
      editable,
    );
  }

  factory StudioTemplate._validate(
    String name,
    String file,
    Pack pack,
    Schemas schemas,
    Set<String> editable,
  ) {
    final type = Schemas.forPath(file);
    if (name.trim().isEmpty ||
        !pack.files.containsKey(file) ||
        !file.startsWith('$type/') ||
        !file.endsWith('.${extensionFor(type)}') ||
        schemas.root(type).isEmpty && !['objects', 'images'].contains(type)) {
      throw const FormatException('Choose a named Iris resource.');
    }
    final index = PackInspector(schemas).index(pack);
    final expected = index.dependencies(file);
    if (type == 'dimensions') {
      if (file != pack.dimension) {
        throw const FormatException('Wrong starting dimension.');
      }
    } else if (pack.files.keys.any((p) => !expected.contains(p))) {
      throw const FormatException('Unlinked file in component template.');
    }
    for (final path in expected) {
      if (!pack.files.containsKey(path)) {
        throw FormatException('Missing dependency $path');
      }
    }
    final options = fields(
      pack,
      file,
      schemas,
    ).where((f) => editable.contains(f.id)).toList();
    if (options.length != editable.length) {
      throw const FormatException('Invalid starting parameter.');
    }
    return StudioTemplate._(name.trim(), file, index, options);
  }

  /// The files of the template ZIP.
  Map<String, Uint8List> get archive {
    final manifest = encodeDocument({
      'format': 'iris-template-1',
      'name': name,
      'root': root,
      'pack': source.key,
      'parameters': [for (final field in parameters) field.trail],
    });
    return <String, Uint8List>{
      'iris-template.json': manifest,
      for (final MapEntry<String, Uint8List> e in source.files.entries) 'files/${e.key}': e.value,
    };
  }

  factory StudioTemplate.open(Map<String, Uint8List> archive, Schemas schemas) {
    final Map<String, Uint8List> files = <String, Uint8List>{...archive};
    final meta = files.remove('iris-template.json');
    if (meta == null || files.keys.any((path) => !path.startsWith('files/'))) {
      throw const FormatException('Choose a Studio template ZIP.');
    }
    final doc = jsonDecode(utf8.decode(meta));
    if (doc is! Json ||
        doc['format'] != 'iris-template-1' ||
        doc['name'] is! String ||
        doc['root'] is! String ||
        doc['pack'] is! String ||
        doc['parameters'] is! List) {
      throw const FormatException('Invalid template manifest.');
    }
    return StudioTemplate._validate(
      doc['name'],
      doc['root'],
      Pack(doc['pack'], {
        for (final e in files.entries) e.key.substring(6): e.value,
      }),
      schemas,
      {for (final path in doc['parameters']) jsonEncode(path)},
    );
  }

  /// The files of a copy called [newName], by the files they are copied from. Without a
  /// [folder] below its type, a tree and a plant stay what they are.
  Map<String, String> destinations(Pack? into, String newName, {String? folder}) {
    final String dest = freeFile(
      PackPaths(project ? const <String>[] : into!.files.keys),
      type,
      newName,
      folder: folder ?? const <String>['trees', 'plants'].where((String own) => root.startsWith('$type/$own/')).firstOrNull ?? '',
    );
    final occupied = <String>{
      dest.toLowerCase(),
      for (final path in project ? source.files.keys : into!.files.keys)
        if (!project || path != root) path.toLowerCase(),
    };
    final result = {root: dest};
    final reserved = source.files.keys.map((p) => p.toLowerCase()).toSet();
    // Doors keep the key of their object, whatever that becomes.
    bool leads(String path) => path.startsWith('$doorType/') && source.files.containsKey(partnerOf(path));
    bool taken(String path) => <String?>[path, partnerOf(path)].any((String? each) => each != null && occupied.contains(each.toLowerCase()));
    for (final path in <String>[...source.files.keys.where((String path) => !leads(path)), ...source.files.keys.where(leads)]) {
      if (path == root) continue;
      if (leads(path)) {
        result[path] = partnerOf(result[partnerOf(path)]!)!;
        continue;
      }
      var next = path;
      if (!project && taken(path)) {
        final ext = path.lastIndexOf('.');
        var count = 2;
        do {
          next = '${path.substring(0, ext)}-${count++}${path.substring(ext)}';
        } while (reserved.contains(next.toLowerCase()) || taken(next));
      }
      result[path] = next;
      occupied.add(next.toLowerCase());
    }
    return result;
  }

  Pack instantiate(Pack? into, String newName, Map<String, String> inputs, {String? folder}) {
    final paths = destinations(into, newName, folder: folder);
    final Map<String, Uint8List> outputs = <String, Uint8List>{};
    for (final e in paths.entries) {
      Json? doc;
      if (e.key == root) {
        if (nameSettings[type] case final String setting) doc = source.read(root)..[setting] = newName.trim();
        for (final field in parameters) {
          final input = inputs[field.id];
          if (input == null || input == field.value.toString()) continue;
          dynamic parent = doc ??= source.read(root);
          for (final step in field.trail.take(field.trail.length - 1)) {
            parent = parent[step];
          }
          parent[field.trail.last] = field.parse(input);
        }
      }
      for (final link in index.uses[e.key] ?? const <Link>[]) {
        final next = paths[link.to];
        if (next != null && next != link.to && link.type != doorType) {
          link.retarget(doc ??= source.read(e.key), next);
        }
      }
      outputs[e.value] = doc == null
          ? source.files[e.key]!
          : encodeDocument(doc);
    }
    return project ? Pack(loadKey(paths[root]!), outputs) : into!.edit(outputs);
  }
}
