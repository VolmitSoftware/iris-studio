import 'atlas.dart' show Json;

/// Where Iris takes the values of a setting from.
sealed class OptionSource {
  const OptionSource();

  factory OptionSource.read(Json json) => switch (json['kind']) {
    'values' => ValueSource(List<String>.from(json['values'] as List<dynamic>)),
    'registry' => RegistrySource(
      json['key'] as String,
      prefixes: json['prefixes'] as bool,
      namespaces: json['namespaces'] as bool,
      shortNames: json['shortNames'] as bool,
      tags: json['tags'] as bool,
    ),
    'resource' => ResourceSource(json['type'] as String),
    'local' => LocalSource(json['path'] as String),
    'provider' => ProviderSource(json['key'] as String),
    'block' => const BlockSource(),
    'color' => const ColorSource(),
    'noise' => const NoiseSource(),
    final Object? kind => throw FormatException('Unknown option source $kind.'),
  };
}

class ValueSource extends OptionSource {
  final List<String> values;
  const ValueSource(this.values);
}

/// Minecraft ids. The start of an id counts with [prefixes], and its namespace
/// with [namespaces]. An id without one is of Minecraft with [shortNames], and
/// with [tags] a value that starts with # names a tag of this registry.
class RegistrySource extends OptionSource {
  final String key;
  final bool prefixes, namespaces, shortNames, tags;
  const RegistrySource(
    this.key, {
    required this.prefixes,
    required this.namespaces,
    required this.shortNames,
    required this.tags,
  });
}

/// Files of one resource folder.
class ResourceSource extends OptionSource {
  final String type;
  const ResourceSource(this.type);
}

/// Names that the pack itself defines, such as materials[].role.
class LocalSource extends OptionSource {
  final String path;
  const LocalSource(this.path);
}

/// Ids that plugins on the server offer.
class ProviderSource extends OptionSource {
  final String key;
  const ProviderSource(this.key);
}

class BlockSource extends OptionSource {
  const BlockSource();
}

class ColorSource extends OptionSource {
  const ColorSource();
}

class NoiseSource extends OptionSource {
  const NoiseSource();
}

/// What a click on the setting opens.
enum OptionPicker { list, blocks, color, noise }

/// The x-options of a setting. An open one also takes values outside its list.
class SettingOptions {
  final bool open;
  final List<OptionSource> sources;
  const SettingOptions(this.sources, {this.open = false});

  static final Expando<SettingOptions> _read = Expando<SettingOptions>();

  static SettingOptions? of(Object? json) => json is! Json
      ? null
      : _read[json] ??= SettingOptions(<OptionSource>[
          for (final Object? source in json['sources'] as List<dynamic>) OptionSource.read(source! as Json),
        ], open: json['open'] as bool);

  /// The folder whose files the setting can name.
  String? get resource => sources.whereType<ResourceSource>().firstOrNull?.type;

  bool get blocks => sources.any((OptionSource source) => source is BlockSource);

  bool get items => sources.any((OptionSource source) => source is RegistrySource && source.key == 'item');

  OptionPicker get picker => switch (sources) {
    [ColorSource()] => OptionPicker.color,
    [NoiseSource()] => OptionPicker.noise,
    [BlockSource()] || [BlockSource(), ResourceSource(type: 'blocks')] => OptionPicker.blocks,
    _ => OptionPicker.list,
  };
}

/// One way to write a setting: a schema node with the facts that Iris adds.
extension type const Setting(Json _node) implements Json {
  SettingOptions? get options => SettingOptions.of(_node['x-options']);

  /// The values that the keys of a map can take.
  SettingOptions? get keyOptions => SettingOptions.of(_node['x-key-options']);

  String get doc => _node['x-doc'] as String? ?? _node['description'] as String? ?? '';
  String get label => _node['x-label'] as String;

  /// The Iris class of an object.
  String? get definition => _node['x-definition'] as String?;
  String? get resource => options?.resource;
  bool get snippet => resource?.startsWith('snippet/') ?? false;

  /// The properties of a block, whose names and values depend on the block.
  bool get states => _node['x-states'] == true;

  /// What stands in for the setting when it is left out and has no default: a
  /// number, a word for it or another setting, which [follows] names.
  Object? get unset => _node['x-unset'];
  String? get follows => unset is Json ? (unset! as Json)['setting'] as String : null;

  /// Whether an entry of the list can be a file with several of them.
  bool get takesLists => _node['x-snippet-lists'] == true;

  /// A value of any type.
  bool get free => _node['x-free'] == true;

  /// What each value of an enum does.
  Map<String, String> get details => _node['x-details'] as Map<String, String>? ?? const <String, String>{};
}
