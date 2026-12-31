/// What the files of a pack are to the person who makes it, and how they are called.
library;

import 'schema.dart';

final RegExp _count = RegExp(r'([a-z])(\d+D)(?![a-z])'),
    _capitals = RegExp(r'([a-z]|\d(?!D(?![a-z])))([A-Z]+)(?![a-z])'),
    _hump = RegExp(r'([a-zA-Z0-9])([A-Z])(?=[a-z])'),
    _joint = RegExp('[_-]'),
    _dimensions = RegExp(r'\b\d+d\b'),
    // A copy that a tool left has two endings, such as .iob.bak.
    _ending = RegExp(r'(\.(json|iob|png))?\.[^.]*$'),
    _number = RegExp(r'([a-zA-Z])(\d+)$');

/// "Terrain 3D" for terrain3D and terrain-3d, "World Y range" for worldYRange.
String words(String key) {
  final String spaced = key
      .replaceAllMapped(_count, (Match m) => '${m[1]} ${m[2]}')
      .replaceAllMapped(_capitals, (Match m) => '${m[1]} ${m[2]}')
      .replaceAllMapped(_hump, (Match m) => '${m[1]} ${m[2]!.toLowerCase()}')
      .replaceAll(_joint, ' ')
      .replaceAllMapped(_dimensions, (Match m) => m[0]!.toUpperCase())
      .trim();
  return capital(spaced);
}

/// The caption of the setting [key] of a [definition]. One whose key says too little gets a longer one.
String settingCaption(String key, String? definition) =>
    switch (key) {
      'apart' when (definition ?? '').endsWith('structurelayout') => 'Blocks to next site',
      'generator' when (definition ?? '').endsWith('biomegeneratorlink') => 'Terrain shape',
      _ => settingWords(key),
    };

/// The setting [key] in words. Placements of procedural objects and terrain shapes have other names in the files.
String settingWords(String key) => switch (key) {
  'recipes' => 'Placements',
  'generators' => 'Terrain shapes',
  _ => words(key),
};

/// [text] with a capital at its start.
String capital(String text) => text.isEmpty ? text : '${text[0].toUpperCase()}${text.substring(1)}';

/// The things of a pack, in the order of the sidebar.
enum PackKind {
  dimension('World', 'Dimension', 'dimension', 'world-3d'),
  regions('World', 'Regions', 'region', 'regions'),
  biomes('World', 'Biomes', 'biome', 'biomes'),
  terrain('Land', 'Terrain shapes', 'terrain shape', 'height'),
  noise('Land', 'Noise designs', 'noise design', 'noise'),
  images('Land', 'Image maps', 'image map', 'image-maps'),
  water('Land', 'Water', 'water', 'rivers'),
  caves('Land', 'Caves', 'cave', 'caves'),
  trees('Nature', 'Trees', 'tree', 'tree'),
  plants('Nature', 'Plants and rocks', 'plant or rock', 'plant'),
  objects('Builds', 'Objects', 'object', 'objects'),
  towns('Builds', 'Towns', 'town', 'town'),
  castles('Builds', 'Castles', 'castle', 'castle'),
  dungeons('Builds', 'Dungeons', 'dungeon', 'dungeon'),
  structures('Builds', 'Structures', 'structure', 'structure'),
  parts('Builds', 'Building parts', 'building part', 'part'),
  doors('Builds', 'Doors', 'doors', 'door'),
  creatures('Life', 'Creatures', 'creature', 'creature'),
  spawns('Life', 'Spawns', 'spawn group', 'spawn'),
  loot('Life', 'Loot', 'loot table', 'loot'),
  markers('Life', 'Markers', 'marker', 'marker'),
  shared('Shared', 'Shared settings', 'shared setting', 'shared'),
  blocks('Shared', 'Blocks', 'block', 'block'),
  mods('Shared', 'Mods and datapacks', 'mod or datapack', 'mod'),
  other('Shared', 'Other files', 'file', 'file');

  /// The heading it is under, the name of its list, what one of them is and its icon.
  final String group, title, noun, icon;
  const PackKind(this.group, this.title, this.noun, this.icon);

  /// The kinds of the structures that Iris plans, by the setting that describes the plan.
  static const Map<String, PackKind> plans = <String, PackKind>{
    'compound': castles,
    'dungeon': dungeons,
    'town': towns,
  };

  static const Map<String, PackKind> _types = <String, PackKind>{
    'dimensions': dimension,
    'regions': regions,
    'biomes': biomes,
    'generators': terrain,
    'expressions': noise,
    'image-maps': images,
    'images': images,
    'caves': caves,
    'objects': objects,
    'procedural': objects,
    'structures': structures,
    'doors': doors,
    'entities': creatures,
    'spawners': spawns,
    'loot': loot,
    'markers': markers,
    'blocks': blocks,
  };

  /// The kind of a file of [type] as far as its type tells it.
  static PackKind ofType(String type) => _types[type] ?? (type.startsWith('snippet/') ? shared : other);
}

/// What one file of [type] is, such as "image map". It is more exact than the kind where
/// a kind has several types.
String typeNoun(String type) => switch (type) {
  'images' => 'image',
  'procedural' => 'procedural object',
  _ when type.startsWith('snippet/') => 'shared ${words(type.substring(8)).toLowerCase()}',
  _ when PackKind._types.containsKey(type) => PackKind._types[type]!.noun,
  _ => 'file',
};

/// The name of a list of files of [type], such as "Image maps".
String typeTitle(String type) => switch (type) {
  'images' => 'Images',
  'procedural' => 'Procedural',
  _ when type.startsWith('snippet/') => words(type.substring(8)),
  _ => PackKind.ofType(type).title,
};

/// How a file is called. The [suffix] is empty when nothing else of its kind has the [title].
class PackName {
  final String file, title, suffix;
  final PackKind kind;
  const PackName(this.file, this.kind, this.title, [this.suffix = '']);

  String get type => Schemas.forPath(file);
  String get full => suffix.isEmpty ? title : '$title · $suffix';

  /// Whether the suffix is or has the type, as in "Valleys · Image map".
  bool get saysType => suffix.split(', ').contains(capital(typeNoun(type)));

  /// What it is, such as "Cave". It is the type where the kind says less.
  String get what {
    final String noun = switch (kind) {
      PackKind.shared || PackKind.images => typeNoun(type),
      _ => kind.noun,
    };
    return capital(noun);
  }
}

final RegExp _said = RegExp('[a-z]{2}', caseSensitive: false);

/// The last part of the key of [file] in words, such as "Croak 10" for croak10. A part that
/// says nothing alone, such as 17, follows what the folder says: "Spruce 17".
String keyTitle(String file) {
  final String last = file.substring(file.lastIndexOf('/') + 1), key = last.replaceFirst(_ending, '');
  final String title = _title(key.isEmpty ? last : key);
  if (_said.hasMatch(title)) return title;
  final Set<String> plain = <String>{title, words(Schemas.forPath(file))};
  final String? parent = _parents(file).where((String each) => _said.hasMatch(each) && !plain.contains(each)).firstOrNull;
  return parent == null ? title : '$parent $title';
}

String _title(String key) => words(key).replaceFirstMapped(_number, (Match m) => '${m[1]} ${m[2]}');

/// The folders between the type and the name of [file] in words, the nearest first.
List<String> _parents(String file) {
  final int type = Schemas.forPath(file).length + 1, last = file.lastIndexOf('/');
  return last < type
      ? const <String>[]
      : file.substring(type, last).split('/').reversed.map(_title).toList();
}

/// The name of a file that the pack does not have.
PackName absentName(String file) {
  final List<String> parents = _parents(file);
  return PackName(file, PackKind.ofType(Schemas.forPath(file)), keyTitle(file), parents.join(', '));
}

/// Names for files of one [kind] whose [titles] are the same. The suffix is as much of where
/// a file is, and of what it is, as it takes to tell it from the others.
Map<String, PackName> tellApart(PackKind kind, Map<String, String> titles) {
  if (titles.length == 1) {
    return titles.map((String file, String title) => MapEntry<String, PackName>(file, PackName(file, kind, title)));
  }
  final List<_Marks> marks = <_Marks>[
    for (final String file in titles.keys.toList()..sort()) _Marks(file, titles[file]!),
  ];
  final Map<String, int> alone = _tally(marks.map((_Marks mark) => mark.single));
  Map<String, int>? pairs;
  final Set<String> taken = <String>{};
  final Map<String, PackName> names = <String, PackName>{};
  for (final _Marks mark in marks) {
    String? suffix = mark.single.where((String text) => alone[text] == 1).firstOrNull;
    if (suffix == null) {
      pairs ??= _tally(marks.map((_Marks mark) => mark.pairs));
      suffix = mark.pairs.where((String text) => pairs![text] == 1 && !alone.containsKey(text)).firstOrNull ?? mark.whole;
    }
    String text = suffix;
    for (int n = 2; !taken.add(text.toLowerCase()); n++) {
      text = suffix.isEmpty ? '$n' : '$suffix $n';
    }
    names[mark.file] = PackName(mark.file, kind, mark.title, text);
  }
  return names;
}

/// [name] with the folder that it is in.
PackName placed(PackName name) => switch (_parents(name.file).firstOrNull) {
  final String parent when parent != name.title => PackName(name.file, name.kind, name.title, parent),
  _ => name,
};

/// How many of [lists] have each text.
Map<String, int> _tally(Iterable<List<String>> lists) {
  final Map<String, int> counts = <String, int>{};
  for (final List<String> texts in lists) {
    for (final String text in texts.toSet()) {
      counts[text] = (counts[text] ?? 0) + 1;
    }
  }
  return counts;
}

/// What can tell a file from others with its title.
class _Marks {
  final String file, title;
  final String _what, _key;
  late final List<String> _parentNames = _parents(file).toSet().difference(<String>{_what, title}).toList();
  _Marks(this.file, this.title)
    : _what = capital(typeNoun(Schemas.forPath(file))),
      _key = keyTitle(file) == title ? '' : keyTitle(file);

  late final List<String> single = <String>[..._parentNames, _what, if (_key.isNotEmpty) _key];
  late final List<String> pairs = <String>[
    for (final String parent in _parentNames) ...<String>[
      '$parent, $_what',
      if (_key.isNotEmpty) '$parent, $_key',
    ],
    for (int i = 0; i < _parentNames.length; i++)
      for (int j = i + 1; j < _parentNames.length; j++) '${_parentNames[i]}, ${_parentNames[j]}',
  ];
  late final String whole = single.join(', ');
}
