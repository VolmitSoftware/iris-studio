/// The pages of the settings, from the data that Iris exports for Studio.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:iris_studio/atlas.dart' show Json;
import 'package:iris_studio/bundle_io.dart';
import 'package:iris_studio/file_groups.dart' show words;
import 'package:iris_studio/iris_data.dart';
import 'package:iris_studio/iris_options.dart' show curveShapes;
import 'package:iris_studio/iris_release.dart' show minecraftVersion;
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/schema.dart';
import 'package:iris_studio/setting_options.dart';

import 'reference.controls.dart';
import 'reference.dart';

/// An object with settings, or a list of values, and where it is explained.
class Section {
  final String page, id, title, about;
  final Json node;

  /// The folder of files that can hold the object on its own.
  String? folder;

  /// The settings that take it, as links.
  final Set<String> users = <String>{};

  /// The objects that its own settings take.
  final Set<Section> parts = <Section>{};
  Section(this.page, this.id, this.title, this.about, this.node);
}

/// A row of the A to Z list.
typedef Entry = ({String key, String page, String id, String title});

// A wiki removes an anchor with one of these names, because a page has fields of that name.
const Set<String> _taken = <String>{'name', 'children', 'style', 'title', 'type', 'action', 'method', 'target', 'length', 'id', 'mode'};

/// The place of a setting on its page. Settings of the file itself keep their plain key.
String anchor(String section, String key, {bool root = false}) => root && !_taken.contains(key) ? key : '$section-$key';

const String _home = '/iris/studio';

const String _indexText = '''
Everything in a pack is a setting in some file. This part of the wiki lists all of them: what each setting does, which values it takes and what happens when you leave it out. You do not have to read it from start to end. Come here when you meet a name that you do not know.

Looking for one name? [Settings from A to Z]($_home/settings/a-z) lists every setting with the page it is on.

## The files of a pack {#files}

Each kind of file has a folder of its own, and a page of its own here. If the words are unknown to you, read [the ideas behind a world]($_home/01-concepts) first.

| Folder | What is in it | Settings | Where Studio edits it |
|---|---|---|---|
%TYPES%

## Parts that many files share {#shared}

Some groups of settings appear in many files. A palette of blocks looks the same in a biome and in a river. These groups are explained once, and the pages above link to them.

| Page | What is in it | Settings |
|---|---|---|
%SHARED%

## How to read the tables {#tables}

| Column | What it says |
|---|---|
| **Setting** | The name in words, as the **Design** section shows it, and below it the name in the file, as the **Settings** list shows it |
| **What it does** | The effect in the world. A setting that it names is a link when it is on the same page |
| **Value** | What you can enter, with the smallest and the largest number. A link leads to the settings or the list behind it |
| **When left out** | What Iris uses when the file does not mention the setting |

Words in the column **Value**:

| Value | What you enter |
|---|---|
| Whole number | A number without a decimal point, such as `4` |
| Number | A number that can have a decimal point, such as `0.25` |
| [Number, range or curve]($_home/settings/values#numbers) | A fixed number, or one that is different each time |
| `true` or `false` | On or off. Studio shows a switch |
| Text | Any words |
| Name of a file in … | The path of the file inside that folder, without its ending: `temperate/meadows` for `biomes/temperate/meadows.json` |
| List | Several values, and what each one is. In the text of the file they stand between `[` and `]` |
| Pairs of … | Names, each with a value of its own |

## Settings that are not in the file {#defaults}

A file only has to mention what you want to change. For everything else Iris uses the value in the column **When left out**:

| What stands there | What it means |
|---|---|
| A value, such as `0.5` | Iris uses this value |
| Not set, Empty | The setting does nothing until you fill it in |
| As … | Iris takes the value of the setting that is named there |
| The defaults of … | A group of settings, each with the default from its own table |
| **Required** | The file is not complete without it. Studio reports it when it is missing |
| **Required.** Starts as … | You have to have it, and Studio fills in this value when it makes the file |

To go back to a default, take the setting out of the file with the cross behind its value. [Change settings]($_home/41-edit-settings#defaults) shows how.

## Find a setting in Studio {#find}

1. Open the file and select **Settings**.
2. Type a part of the name into **Find a setting**. The list shows the settings that the file has and those that you can add.
3. A setting can sit inside another one, such as `zoom` inside `style`. Click **Search nested** to look through all levels.

To find a setting anywhere in the pack, use [Search everywhere]($_home/43-search-history#search-everywhere). Hold the pointer over the name of a setting to read what it does without leaving Studio.

## Names from Minecraft {#minecraft}

Some settings take a name from Minecraft, such as a block or a mob. The lists are too long for a page, so Studio shows them when you click the value. You can search there, and blocks have pictures. The counts here are those of Minecraft %MINECRAFT%. When Studio is [connected to a server]($_home/70-connect-server), it shows the names that the server knows, also those of its mods and plugins.

| List | Names | What it is for |
|---|---|---|
%LISTS%
''';


/// The examples as the pack they are, for the checks of Studio.
Pack examplePackOf(ReferenceData data) {
  final Json files = data.settings['examples'] as Json;
  return Pack.open(<String, Uint8List>{
    for (final MapEntry<String, dynamic> file in files.entries)
      file.key: switch (file.value) {
        final String bytes => base64Decode(bytes),
        final Object? json => utf8.encode(jsonEncode(json)),
      },
  });
}

class SettingsReference {
  final Json _texts, _titles, _examples;

  /// What the pages say about themselves, by the end of their path.
  final Json pages;
  final Schemas schemas;
  final Map<String, List<String>> _tools;
  final Json _definitions;
  final Map<String, String> _captions;

  /// By the name of the definition, and by the folder for the files themselves.
  final Map<String, Section> sections = <String, Section>{};
  final List<String> _problems = <String>[];
  final Set<String> _usedTexts = <String>{};
  final Map<String, String> _defaults = <String, String>{};
  final List<Entry> _entries = <Entry>[];

  factory SettingsReference(String repository, ReferenceData data) {
    final Map<String, String> source = studioSource(repository);
    final Schemas schemas = Schemas(repositoryBundle(repository, 'iris/editor'));
    return SettingsReference._(
      schemas,
      (jsonDecode(utf8.decode(schemas.files['schemas.json']!)) as Json)['definitions'] as Json,
      data.settings,
      toolTypes(source),
      <String, String>{
        for (final RegExpMatch caption in RegExp(r"key == '(\w+)' \? '([^']+)'").allMatches(source['setting_form.dart']!))
          caption[1]!: caption[2]!,
      },
    );
  }

  SettingsReference._(this.schemas, this._definitions, Json written, this._tools, this._captions)
    : pages = written['pages'] as Json,
      _texts = written['texts'] as Json,
      _titles = written['sections'] as Json,
      _examples = written['examples'] as Json {
    _place();
  }

  /// The class of a definition with its package, without what all of them share.
  static String shortName(String definition) =>
      definition.replaceFirst(RegExp(r'^(obj|oneof-enum)-art-arcane-(iris-)?'), '');

  static String _id(String name) {
    final List<String> parts = name.split('-');
    final int at = parts.indexWhere((String part) => part.startsWith('iris') && part.length > 4);
    return at < 0 ? parts.last : parts.sublist(at).join('-').substring(4);
  }

  /// The starts of the names of the definitions on a page.
  static List<String> _holds(Json page) => List<String>.from(page['holds'] as List<dynamic>? ?? const <dynamic>[]);

  /// The page with the longest start of [name].
  String? _pageOf(String name) {
    String? best;
    int length = 0;
    for (final MapEntry<String, dynamic> page in pages.entries) {
      for (final String start in _holds(page.value as Json)) {
        if (name.startsWith(start) && start.length > length) (best, length) = (page.key, start.length);
      }
    }
    return best;
  }

  static Json _fields(Json node) => node['properties'] as Json? ?? const <String, dynamic>{};

  void _place() {
    for (final String type in schemas.types) {
      final Json? page = pages[type] as Json?;
      if (page == null) {
        _problems.add('reference.json has no page for the folder $type');
        continue;
      }
      sections[type] = Section(type, type, page['title'] as String, '', schemas.resolve(schemas.root(type)));
    }
    final Map<String, String> same = <String, String>{
      for (final String type in schemas.types) (_fields(schemas.resolve(schemas.root(type))).keys.toList()..sort()).join(' '): type,
    };
    final Set<String> titled = <String>{};
    for (final String name in _definitions.keys) {
      final bool object = name.startsWith('obj-'), values = name.startsWith('oneof-enum-');
      if (!object && !values) continue;
      final String short = shortName(name);
      final Json node = object ? schemas.resolve(<String, dynamic>{r'$ref': '#/definitions/$name'}) : _definitions[name] as Json;
      if (object) {
        // The object in a list and the file of its own are the same settings.
        if (same[(_fields(node).keys.toList()..sort()).join(' ')] case final String type) {
          sections[name] = sections[type]!;
          continue;
        }
      }
      final String? page = _pageOf(short);
      if (page == null) {
        _problems.add('No page in reference.json holds $short');
        continue;
      }
      final Object? title = _titles[short];
      if (object && title == null) _problems.add('reference.json has no title for $short');
      titled.add(short);
      sections[name] = Section(
        page,
        // The file itself has the name of its page.
        object ? (_id(short) == page ? '$page-entry' : _id(short)) : 'values-${_id(short)}',
        switch (title) {
          final String only => only,
          [final String first, _] => first,
          _ => '',
        },
        title is List ? title[1] as String : object ? _said(node['description'] as String? ?? '') : '',
        node,
      );
    }
    for (final String left in _titles.keys.where((String name) => !titled.contains(name))) {
      _problems.add('reference.json has a title for $left, which Iris does not have');
    }
    for (final String folder in schemas.snippets.keys) {
      final String? name = schemas.resolve(schemas.root(folder)).definition;
      sections[name]?.folder = folder;
    }
    for (final MapEntry<String, dynamic> page in pages.entries) {
      for (final String start in _holds(page.value as Json)) {
        if (!_definitions.keys.any((String name) => shortName(name).startsWith(start))) {
          _problems.add('The page ${page.key} holds $start, which Iris does not have');
        }
      }
    }
  }

  String _said(String text) {
    if (_texts[text] case final String better) {
      _usedTexts.add(text);
      return better;
    }
    return sentence(text, keys: _keys);
  }

  late final Set<String> _keys = <String>{
    for (final Section section in sections.values) ..._fields(section.node).keys,
  };

  /// The words in capitals that a setting takes.
  late final Set<String> _values = <String>{
    for (final MapEntry<String, dynamic> entry in _definitions.entries)
      if (entry.value case {'oneOf': final List<dynamic> values})
        for (final Object? value in values)
          if (value case {'const': final String id}) id,
  };

  String _label(String key) => _captions[key] ?? words(key);

  String _link(Section to, String from, [String? text]) =>
      '[${text ?? to.title}](${to.page == from ? '' : '$_home/settings/${to.page}'}${to.page == to.id ? to.page == from ? '#settings' : '' : '#${to.id}'})';

  static String _number(num value) {
    final num whole = plain(value);
    if (whole is int) return '$whole';
    return whole.abs() < .001 ? whole.toStringAsFixed(7).replaceFirst(RegExp(r'0+$'), '') : '$whole';
  }

  static String _limits(Json form) {
    num? end(String name) => switch (form[name]) {
      final num value when value.abs() < 1 << 30 => value,
      _ => null,
    };
    if (form['enum'] case final List<dynamic> numbers) {
      final List<String> all = <String>[for (final Object? number in numbers) '`${_number(number! as num)}`'];
      return ': ${all.take(all.length - 1).join(', ')} or ${all.last}';
    }
    return switch ((end('minimum'), end('maximum'))) {
      (final num low?, final num high?) => ', ${_number(low)} to ${_number(high)}',
      (final num low?, null) => ', ${_number(low)} or more',
      (null, final num high?) => ', ${_number(high)} or less',
      _ => '',
    };
  }

  /// What can be written for a setting, in words and links.
  String _value(Json node, String from, String owner, [String? label]) {
    final List<Setting> forms = schemas.forms(node);
    if (forms.first.free) return 'Any value';
    if (forms.first.definition == 'procedural-value') {
      return '[Number, range or curve]($_home/settings/values#numbers)${_limits(forms.first)}';
    }
    final Set<String> parts = <String>{
      for (final Setting form in forms)
        if (!form.snippet || forms.length == 1) _form(form, from, owner, label),
    };
    return parts.indexed.map(((int, String) part) => part.$1 == 0 ? part.$2 : _small(part.$2)).join(' or ');
  }

  static String _small(String text) =>
      text.startsWith('[') ? '[${text[1].toLowerCase()}${text.substring(2)}' : '${text[0].toLowerCase()}${text.substring(1)}';

  String _form(Setting form, String from, String owner, String? label) {
    switch (form['type']) {
      case 'boolean':
        return '`true` or `false`';
      case 'integer':
        return 'Whole number${_limits(form)}';
      case 'number':
        return 'Number${_limits(form)}';
      case 'array':
        final int low = form['minItems'] as int? ?? 0;
        final int? high = form['maxItems'] as int?;
        final String count = low == high ? '$low ' : high != null ? 'up to $high ' : '';
        final String size = low == high || low < 2 ? '' : ', at least $low';
        final String entry = _value(form['items'] as Json, from, owner, label);
        return switch (_plurals[entry]) {
          final String many => 'List of $count$many$size',
          null => 'List${count.isEmpty ? '' : ' of ${count.trim()}'}$size. Each entry: ${_small(entry)}',
        };
      case 'object':
        if (sections[form.definition] case final Section section?) {
          section.users.add('$owner|$from');
          _writing.parts.add(section);
          return _link(section, from, section.id == section.page ? (pages[section.page] as Json)['one'] as String? : null);
        }
        if (form.states) return 'Names and values of the block state';
        if (form['additionalProperties'] case final Json value) {
          final SettingOptions? keys = form.keyOptions;
          return 'Pairs of ${keys == null ? 'a name' : _small(_options(form, keys, from, owner, label))} and ${_small(_value(value, from, owner, label))}';
        }
        return 'Any names and values';
      default:
        final SettingOptions? options = form.options;
        if (options == null) return 'Text';
        return _options(form, options, from, owner, label);
    }
  }

  static const Map<String, String> _plurals = <String, String>{
    'Text': 'texts',
    'Whole number': 'whole numbers',
    'Number': 'numbers',
    '[Block]($_home/80-settings#block)': '[blocks]($_home/80-settings#block)',
  };

  String _options(Setting form, SettingOptions options, String from, String owner, String? label) {
    final List<String> parts = <String>[
      for (final OptionSource source in options.sources)
        switch (source) {
          ValueSource(:final List<String> values) => _listed(form, values, from, owner, label),
          RegistrySource(:final String key, :final bool tags, :final bool prefixes, :final bool namespaces) =>
            '[${_registry(key)}]($_home/80-settings#${_registryId(key)})'
                '${tags ? ' or a tag that starts with `#`' : ''}'
                '${prefixes ? ', or the start of one' : namespaces ? ', or a namespace with `:`' : ''}',
          ResourceSource(type: 'images') => 'Name of a PNG in `images`',
          ResourceSource(type: 'objects') => 'Name of an object in `objects`, or of a [recipe]($_home/settings/procedural) with `procedural/` before it',
          ResourceSource(:final String type) when sections.containsKey(type) =>
            'Name of a file in ${_link(sections[type]!, from, '`$type`')}',
          ResourceSource(:final String type) => 'Name of a file in `$type`',
          LocalSource(:final String path) => 'A name from `${path.replaceAll('[]', '')}`',
          ProviderSource() => 'An id that a plugin on the server offers',
          BlockSource() => '[Block]($_home/80-settings#block)',
          NoiseSource() => _noiseLink(from, owner, label),
          ColorSource() => 'Color, such as `#d08c3a`',
        },
    ];
    final String all = parts.indexed.map(((int, String) part) => part.$1 == 0 ? part.$2 : _small(part.$2)).join(' or ');
    return options.open && options.sources.every((OptionSource source) => source is ValueSource || source is LocalSource) ? '$all, or another name' : all;
  }

  String _noiseLink(String from, String owner, String? label) {
    _noise.users.add('$owner|$from|$label');
    return _link(_noise, from, 'Noise style');
  }

  late final Section _noise = sections.entries.firstWhere((MapEntry<String, Section> entry) => entry.key.endsWith('-noisestyle')).value;

  /// A few values are named in place. All of them have a list with what each one does.
  String _listed(Setting form, List<String> values, String from, String owner, String? label) {
    final Section? section = sections[form.definition];
    if (section != null) {
      section.users.add('$owner|$from|$label');
      final String all = '#${section.id}';
      final String link = section.page == from ? all : '$_home/settings/${section.page}$all';
      return values.length > 6 ? 'One of [${values.length} values]($link)' : '${_any(values)}, see [what they do]($link)';
    }
    return values.length > 60 ? 'One of ${values.length} values' : _any(values);
  }

  static String _any(List<String> values) {
    final List<String> all = <String>[for (final String value in values) '`$value`'];
    return all.length == 1 ? all.single : '${all.take(all.length - 1).join(', ')} or ${all.last}';
  }

  static String _registryId(String key) => key.replaceAll(RegExp('[/_]'), '-');
  static String _registry(String key) => switch (key) {
    'worldgen/biome' => 'Minecraft biome',
    'tags/worldgen/biome' => 'Tag of Minecraft biomes',
    'worldgen/structure' => 'Minecraft structure',
    'worldgen/structure_set' => 'Minecraft structure set',
    'worldgen/template_pool' => 'Minecraft template pool',
    'worldgen/placed_feature' => 'Minecraft feature',
    'mob_effect' => 'Potion effect',
    'dimension_type' => 'Dimension type',
    _ => words(key),
  };

  /// What stands in when the setting is left out.
  String _usual(Json node, bool required, String from, Section owner, String key) {
    final List<Setting> forms = schemas.forms(node);
    final Setting? form = forms.where((Setting form) => form.containsKey('default')).firstOrNull;
    if (form == null) {
      if (required) return '**Required**';
      final Setting first = forms.first;
      return switch (first.follows ?? first.unset) {
        final num usual => '`${_number(usual)}`',
        final String other when first.follows != null => 'As [`$other`](#${anchor(owner.id, other, root: owner.id == owner.page)})',
        'parent' => 'As the part it belongs to',
        'none' || null => 'Not set',
        final Object other => words('$other'),
      };
    }
    final String start = required ? '**Required.** Starts as ' : '';
    final String said = switch (form['default']) {
      '' || <dynamic>[] => required ? '' : 'Empty',
      final Map<dynamic, dynamic> map when map.isEmpty => required ? '' : 'Empty',
      final String text => '`$text`',
      final num number => '`${_number(number)}`',
      final bool flag => '`$flag`',
      _ => _filled(form, from, owner, key),
    };
    return said.isEmpty ? '**Required**' : '$start$said';
  }

  String _filled(Setting form, String from, Section owner, String key) {
    final Object? own = schemas.initial(form);
    if (own is Json && own.isEmpty) {
      final Section? section = sections[form.definition];
      return section == null ? 'Empty' : 'The defaults of ${_link(section, from)}';
    }
    if (own case <dynamic>[final Json entry] when entry.isEmpty) return 'One entry with its defaults';
    final String flat = json(own, ' ');
    if (!flat.contains('\n') && flat.length <= 64) return '`${flat.replaceAll('|', r'\|')}`';
    final String id = '${anchor(owner.id, key, root: owner.id == owner.page)}-default';
    _defaults[id] = '**${_label(key)}** starts as:{#$id}\n\n```json\n${jsonEncode(key)}: ${json(own)}\n```\n';
    return '[Filled in](#$id)';
  }

  /// The object whose table is being written.
  late Section _writing;

  String _table(Section section) {
    _writing = section;
    final Json fields = _fields(section.node);
    final bool root = section.id == section.page;
    final List<dynamic> required = section.node['required'] as List<dynamic>? ?? const <dynamic>[];
    _defaults.clear();
    final StringBuffer out = StringBuffer('| Setting | What it does | Value | When left out |\n|---|---|---|---|\n');
    for (final String key in <String>[...fields.keys.where(required.contains), ...fields.keys.where((String key) => !required.contains(key))]) {
      final Json node = fields[key] as Json;
      final String id = anchor(section.id, key, root: root);
      final String owner = '${root ? '' : '${section.title}: '}${_label(key)}|${root ? '' : '$_home/settings/${section.page}'}#$id';
      final String about = _said(schemas.forms(node).first.doc);
      if (about.isEmpty) _problems.add('${section.page}: $key has no description');
      _entries.add((key: key, page: section.page, id: id, title: section.title));
      out.writeln(
        '| **${_label(key)}**<br>`$key`{#$id} | ${_marked(about, section, key)} | '
        '${_value(node, section.page, owner, _label(key))} | ${_usual(node, required.contains(key), section.page, section, key)} |',
      );
    }
    for (final String text in _defaults.values) {
      out.write('\n$text');
    }
    return out.toString();
  }

  /// The text with links to the other settings of the same object.
  String _marked(String text, Section section, [String? own]) => plainText(
    text,
    values: _values,
    link: (String name) => name != own && _fields(section.node).containsKey(name)
        ? '[`$name`](#${anchor(section.id, name, root: section.id == section.page)})'
        : null,
  );

  /// Where an object is used. Many places are only named by their page.
  String _users(Section section) {
    final List<List<String>> users = <List<String>>[for (final String user in section.users) user.split('|')];
    String page(String path) => (pages[path] as Json)['title'] as String;
    if (users.isEmpty) return '';
    if (users.length > 6) {
      final Set<String> places = <String>{for (final List<String> user in users) '[${page(user[2])}]($_home/settings/${user[2]})'};
      return 'Used on ${places.length == 1 ? 'the page' : 'the pages'} ${places.join(', ')}.';
    }
    return 'Used by ${users.map((List<String> user) {
      final bool file = user[1].startsWith('#'), here = user[2] == section.page;
      final String text = file && !here ? '${page(user[2])}: ${user[0]}' : user[0];
      final String anchor = user[1].substring(user[1].indexOf('#'));
      return '[$text](${here ? '' : '$_home/settings/${user[2]}'}$anchor)';
    }).join(', ')}.';
  }

  String _valueList(Section section) {
    final List<dynamic> values = section.node['oneOf'] as List<dynamic>;
    final StringBuffer out = StringBuffer();
    final List<String> user = section.users.first.split('|');
    out.writeln('### ${section.title.isEmpty ? user[0].replaceFirst(': ', ', ') : section.title} {#${section.id}}\n');
    if (section.about.isNotEmpty) out.writeln('${plainText(section.about, values: _values)}\n');
    out.writeln('${_users(section)}\n');
    void table(Iterable<(String, String)> rows) {
      out.writeln('| Value | What it does |\n|---|---|');
      for (final (String id, String text) in rows) {
        out.writeln('| `$id` | ${plainText(_said(text), values: _values)} |');
      }
      out.writeln();
    }

    final List<(String, String)> all = <(String, String)>[
      for (final Object? value in values)
        if (value case {'const': final String id, 'description': final String text}) (id, text),
    ];
    if (identical(section, _noise)) {
      out.write(_noiseStyles());
    } else {
      table(all);
    }
    return out.toString();
  }

  /// Most styles are another one with a start or an end on its name, so each row holds one with its variants.
  String _noiseStyles() {
    final Json written = pages['noise'] as Json;
    final Json texts = written['styles'] as Json, ends = written['endings'] as Json, starts = written['starts'] as Json;
    final Map<String, NoiseStyle> styles = <String, NoiseStyle>{for (final NoiseStyle style in schemas.values.noiseStyles) style.id: style};
    final Map<String, List<String>> rows = <String, List<String>>{};
    final RegExp layers = RegExp(r'^(NOWHERE|\w+OCTAVE)_(\w+)$');
    for (final String id in styles.keys) {
      String owner = id;
      for (int at = id.indexOf('_'); at > 0 && owner == id; at = id.indexOf('_', at + 1)) {
        if (styles.containsKey(id.substring(0, at)) && ends.keys.any((String end) => id.substring(at + 1).startsWith(end.replaceAll(RegExp(r'\d+$'), '')))) {
          owner = id.substring(0, at);
        }
      }
      if (layers.firstMatch(id) case final RegExpMatch found when owner == id && styles.containsKey(found[2])) owner = found[2]!;
      (rows[owner] ??= <String>[]).add(id);
    }
    final StringBuffer out = StringBuffer(
      'The [Noise Atlas](/iris/45-noise-atlas) has a picture of each style, and so does the list in Studio.\n\n'
      '| Style | What it looks like | Variants |\n|---|---|---|\n',
    );
    for (final MapEntry<String, List<String>> row in rows.entries) {
      final Object? text = texts[row.key];
      if (text == null) _problems.add('reference.json does not say what the noise style ${row.key} looks like');
      final Iterable<String> others = row.value.where((String id) => id != row.key).map((String id) => '`$id`');
      out.writeln('| `${row.key}` | ${plainText('$text', values: styles.keys.toSet())} | ${others.isEmpty ? '' : others.join(', ')} |');
    }
    for (final String left in texts.keys.where((String id) => !rows.containsKey(id))) {
      _problems.add('reference.json explains the noise style $left, which is not in the list of Iris');
    }
    out.write('\nThe start and the end of a name say how a variant differs:\n\n| Part of the name | What it does |\n|---|---|\n');
    for (final MapEntry<String, dynamic> start in starts.entries) {
      out.writeln('| `${start.key}_…` | ${start.value} |');
    }
    for (final MapEntry<String, dynamic> end in ends.entries) {
      out.writeln('| `…_${end.key}` | ${end.value} |');
    }
    return '$out\n';
  }

  String _numbers() {
    final StringBuffer out = StringBuffer('## Number, range or curve {#numbers}\n\n');
    final Json written = pages['values'] as Json, forms = written['forms'] as Json, curves = written['curves'] as Json;
    out.writeln('${written['numbers']}\n\n| Name in Studio | What it does | Written as |\n|---|---|---|');
    final Set<String> known = <String>{};
    for (final Setting form in schemas.forms(<String, dynamic>{r'$ref': '#/definitions/procedural-value'})) {
      known.add(form.label);
      final Object? text = forms[form.label];
      if (text == null) _problems.add('reference.json does not explain the number form ${form.label}');
      out.writeln('| **${form.label}** | $text | `${jsonEncode(form['x-example'] ?? 5)}` |');
    }
    for (final String left in forms.keys.where((String name) => !known.contains(name))) {
      _problems.add('reference.json explains the number form $left, which Iris does not have');
    }
    out.writeln('\nA **Curve** has one of these shapes. `from` is its value at the start and `to` the one at the end.\n\n| Shape | What it does | Its own numbers |\n|---|---|---|');
    for (final CurveShape shape in curveShapes) {
      final Object? text = curves[shape.id];
      if (text == null) _problems.add('reference.json does not explain the curve ${shape.id}');
      final String numbers = shape.parameters.entries.map((MapEntry<String, double> entry) => '`${entry.key}` (`${_number(entry.value)}`)').join(', ');
      out.writeln('| `${shape.id}` | $text | ${numbers.isEmpty ? 'None' : numbers} |');
    }
    return '$out\n';
  }

  String _example(String page) {
    final String? path = _examples.keys.where((String path) => Schemas.forPath(path) == page).firstOrNull;
    if (path == null) return '';
    final Json example = _examples[path] as Json;
    final Json notes = (pages[page] as Json)['notes'] as Json? ?? const <String, dynamic>{};
    final Section section = sections[page]!;
    for (final String key in example.keys) {
      if (!notes.containsKey(key)) _problems.add('The example of $page has no note for $key');
    }
    final StringBuffer out = StringBuffer('## Example {#example}\n\nThe file `$path`:\n\n```json\n${json(example)}\n```\n\n| Line | What it says |\n|---|---|\n');
    for (final MapEntry<String, dynamic> note in notes.entries) {
      if (!example.containsKey(note.key)) _problems.add('The example of $page does not have ${note.key}');
      out.writeln('| [`${note.key}`](#${anchor(section.id, note.key, root: true)}) | ${note.value} |');
    }
    return '$out\n';
  }

  String _editors(String type) {
    final List<String> views = <String>[
      for (final MapEntry<String, List<String>> tool in _tools.entries)
        if (tool.value.contains(type)) '[${tool.key}]($_home/${viewPages[tool.key]})',
    ];
    const String form = '[Settings]($_home/41-edit-settings)';
    return views.isEmpty ? 'Studio edits it in the $form tab.' : 'Studio edits it in ${views.length > 1 ? '${views.take(views.length - 1).join(', ')} and ' : ''}${views.last}. Every setting is also in the $form tab.';
  }

  /// The setting that a control changes, as a link. When the pages [from] have several
  /// with the same name, the link goes to all of them in the A to Z list.
  String? settingLink(String label, List<String> from) {
    final String wanted = label.toLowerCase();
    final List<(Section, String)> found = <(Section, String)>[
      for (final Section section in <Section>{...sections.values})
        if (from.contains(section.page))
          for (final String key in _fields(section.node).keys)
            if (_label(key).toLowerCase() == wanted || words(key).toLowerCase() == wanted) (section, key),
    ];
    if (found.isEmpty) return null;
    final (Section section, String key) = found.first;
    final bool only = found.length == 1;
    return '[$label]($_home/settings/${only ? '${section.page}#${anchor(section.id, key, root: section.id == section.page)}' : 'a-z#key-$key'})';
  }

  /// The page of each view in Studio.
  late final Map<String, String> viewPages = (pages[''] as Json)['views'].cast<String, String>() as Map<String, String>;

  List<Page> build() {
    _entries.clear();
    final Map<String, StringBuffer> bodies = <String, StringBuffer>{};
    final List<Section> objects = <Section>{...sections.values}.where((Section section) => section.node.containsKey('properties')).toList();
    // The tables fill in who uses what, so they come before the introductions.
    final Map<Section, String> tables = <Section, String>{for (final Section section in objects) section: _table(section)};
    for (final MapEntry<String, dynamic> entry in pages.entries) {
      final String name = entry.key;
      if (name.isEmpty) continue;
      final Json page = entry.value as Json;
      final StringBuffer out = bodies[name] = StringBuffer('${page['what']}\n');
      final bool type = schemas.types.contains(name);
      if (type) out.write('\n${_editors(name)}');
      if (page['iris'] case final String iris) out.write('${type ? ' ' : '\n'}How it works in the world is on [${page['irisTitle'] ?? page['title']}](/iris/$iris).');
      out.write('\n\n');
      if (type) {
        out
          ..write(_example(name))
          ..write('## Settings {#settings}\n\n${tables[sections[name]!]}\n');
      }
      if (name == 'values') out.write(_numbers());
      for (final Section section in _ordered(name, objects)) {
        out.writeln('## ${section.title} {#${section.id}}\n');
        if (section.about.isNotEmpty) out.writeln('${_marked(section.about, section)}\n');
        final String users = _users(section);
        if (users.isEmpty) _problems.add('No setting uses ${section.id}');
        out.write(users);
        if (section.folder case final String folder) out.write(' A file in `$folder` can hold it for several places.');
        out.write('\n\n${tables[section]}\n');
      }
      final List<Section> lists = <Section>[
        for (final Section section in <Section>{...sections.values})
          if (section.page == name && !section.node.containsKey('properties') && section.users.isNotEmpty) section,
      ];
      if (lists.isNotEmpty) {
        out.writeln('## Values to choose from {#choices}\n');
        lists.map(_valueList).forEach(out.write);
      }
    }
    for (final String left in _texts.keys.where((String text) => !_usedTexts.contains(text))) {
      _problems.add('reference.json rewrites a text that Iris does not have: $left');
    }
    final String index = _index();
    if (_problems.isNotEmpty) throw ReferenceProblems(<String>{..._problems}.toList());
    return <Page>[
      (
        path: '80-settings',
        title: 'Iris Studio: All settings',
        description: 'Every setting of every file in a pack, and how to read the lists',
        tags: 'iris, iris-studio, reference, settings',
        body: index,
      ),
      (
        path: 'settings/a-z',
        title: 'Settings from A to Z',
        description: 'Every setting by its name in the file, with the page that explains it',
        tags: 'iris, iris-studio, reference, settings',
        body: _alphabet(),
      ),
      for (final MapEntry<String, StringBuffer> body in bodies.entries)
        (
          path: 'settings/${body.key}',
          title: 'Settings: ${(pages[body.key] as Json)['title']}',
          description: (pages[body.key] as Json)['short'] as String,
          tags: 'iris, iris-studio, reference, settings, ${body.key}',
          body: '${body.value.toString().trimRight()}\n',
        ),
    ];
  }

  /// The [objects] of a page as one reads them: what other pages take comes first, and each one is followed by its parts.
  Iterable<Section> _ordered(String page, List<Section> objects) {
    final List<String> holds = _holds(pages[page] as Json);
    int rank(Section section) {
      final String short = shortName(sections.entries.firstWhere((MapEntry<String, Section> entry) => entry.value == section).key);
      return holds.indexWhere(short.startsWith);
    }

    final Set<Section> out = <Section>{};
    void add(Section section) {
      if (section.page == page && section.id != page && out.add(section)) section.parts.forEach(add);
    }

    sections[page]?.parts.forEach(add);
    final Set<Section> wanted = <Section>{
      for (final Section other in objects)
        if (other.page != page) ...other.parts,
    };
    for (int i = 0; i < holds.length; i++) {
      objects.where((Section section) => section.page == page && rank(section) == i && wanted.contains(section)).forEach(add);
    }
    objects.where((Section section) => section.page == page).forEach(add);
    return out;
  }

  String _alphabet() {
    final Map<String, List<Entry>> keys = <String, List<Entry>>{};
    for (final Entry entry in _entries) {
      (keys[entry.key] ??= <Entry>[]).add(entry);
    }
    final List<String> names = keys.keys.toList()
      ..sort((String a, String b) => a.toLowerCase().compareTo(b.toLowerCase()) != 0 ? a.toLowerCase().compareTo(b.toLowerCase()) : a.compareTo(b));
    final StringBuffer out = StringBuffer(
      'All ${names.length} names that settings have in the files of a pack. Look a name up with your browser\'s search (`Ctrl` + `F`, or `Command` + `F` on a Mac), and click the place where you found it.\n',
    );
    String letter = '';
    for (final String key in names) {
      if (key[0].toUpperCase() != letter) {
        letter = key[0].toUpperCase();
        out.write('\n## $letter {#letter-${letter.toLowerCase()}}\n\n| Setting | Where it is |\n|---|---|\n');
      }
      final String places = keys[key]!.map((Entry entry) => '[${entry.title}]($_home/settings/${entry.page}#${entry.id})').join(', ');
      out.writeln('| `$key`{#key-$key} | $places |');
    }
    return out.toString();
  }

  String _index() {
    final Json about = pages[''] as Json;
    String row(String name) {
      final Json page = pages[name] as Json;
      final int count = _entries.where((Entry entry) => entry.page == name).length;
      final String views = <String>[
        for (final MapEntry<String, List<String>> tool in _tools.entries)
          if (tool.value.contains(name)) '[${tool.key}]($_home/${viewPages[tool.key]})',
      ].join(', ');
      final String title = schemas.types.contains(name) ? '`$name`' : page['title'] as String;
      return '| [$title]($_home/settings/$name) | ${page['short']} | $count | ${views.isEmpty ? '[Settings]($_home/41-edit-settings)' : views} |';
    }

    final Iterable<String> shared = pages.keys.where((String name) => name.isNotEmpty && !schemas.types.contains(name));
    final Set<String> registries = <String>{};
    void collect(Object? node) {
      if (node is Json) {
        for (final String name in const <String>['x-options', 'x-key-options']) {
          registries.addAll(SettingOptions.of(node[name])?.sources.whereType<RegistrySource>().map((RegistrySource source) => source.key) ?? const <String>[]);
        }
        node.values.forEach(collect);
      } else if (node is List<dynamic>) {
        node.forEach(collect);
      }
    }

    collect(jsonDecode(utf8.decode(schemas.files['schemas.json']!)));
    final Json lists = about['lists'] as Json;
    final List<String> known = <String>['block', ...(registries.toList()..sort()).where((String key) => key != 'block')];
    for (final String key in known) {
      if (!lists.containsKey(key)) _problems.add('reference.json does not say what the list $key is for');
    }
    final String long = known.map((String key) {
      final int count = schemas.values.registries.ids(key).length;
      return '| **${_registry(key)}**{#${_registryId(key)}} | $count | ${lists[key]} |';
    }).join('\n');
    return _indexText
        .replaceFirst('%TYPES%', schemas.types.map(row).join('\n'))
        .replaceFirst('%SHARED%', shared.map((String name) => row(name).replaceFirst(RegExp(r'[^|]+\|$'), '')).join('\n'))
        .replaceFirst('%LISTS%', long)
        .replaceFirst('%MINECRAFT%', minecraftVersion);
  }
}
