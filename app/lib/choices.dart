import 'dart:math' as math;

/// One value a setting can take.
class Choice {
  final String key, detail;
  final String? file, _name;
  const Choice(this.key, [this.detail = '', this.file, this._name]);

  /// What the list shows, where the value alone says too little.
  String get name => _name ?? key;
}

final RegExp _separator = RegExp(r'[ _\-]');
final RegExp _hump = RegExp(r'([a-z0-9])([A-Z])');
const int _slash = 0x2f;

bool _inWord(int unit) =>
    unit >= 0x61 && unit <= 0x7a || unit >= 0x30 && unit <= 0x39;

class _Entry {
  final Choice choice;

  /// The [key] is empty for a value that is its own name.
  final String scope, name, joined, detail, key;
  _Entry(this.choice, this.scope, this.name, this.detail, [this.key = ''])
    : joined = name.replaceAll('_', '');
}

String _folded(String text) => text.trim().toLowerCase().replaceAll(_separator, '_');

/// Splits an id into its namespace and a name with one kind of separator.
/// The default namespace is empty, so it neither matches nor differs.
(String?, String) _split(String text) {
  String value = text
      .trim()
      .replaceAllMapped(_hump, (Match m) => '${m[1]}_${m[2]}')
      .toLowerCase();
  if (value.startsWith('#')) value = value.substring(1);
  final int colon = value.indexOf(':');
  final String? scope = colon < 0 ? null : value.substring(0, colon);
  return (
    scope == 'minecraft' ? '' : scope,
    value.substring(colon + 1).replaceAll(_separator, '_'),
  );
}

/// The values of one setting. An open list also takes values it does not name,
/// such as ids a mod adds. The list is built and indexed on first use.
class Choices {
  final bool open;

  /// Minecraft ids compare without case and default namespace.
  final bool ids;

  /// Names a list many settings share, so they share recent values.
  final String source;
  final Iterable<Choice> Function() _build;
  final bool Function(String value)? _known;

  Choices(
    this._build, {
    this.open = false,
    this.ids = false,
    this.source = '',
    this._known,
  });

  Choices.of(Iterable<Choice> choices, {bool open = false})
    : this(() => choices, open: open);

  Choices.values(
    Iterable<String> values, {
    bool open = false,
    bool ids = false,
    String source = '',
  }) : this(() => values.map(Choice.new), open: open, ids: ids, source: source);

  late final List<Choice> items = List.unmodifiable(_build());

  /// The same list without [value].
  Choices without(String value) => Choices.of(items.where((Choice choice) => choice.key != value), open: open);

  late final Map<String, Choice> _byKey = {
    for (final Choice choice in items.reversed) _same(choice.key): choice,
  };

  late final bool described = items.any((Choice c) => c.detail.isNotEmpty);

  /// The letters of the longest description.
  late final int longest = items.fold(0, (int most, Choice c) => math.max(most, c.detail.length));
  late final bool pictured = items.any((Choice c) => c.file != null);

  late final List<_Entry> _entries = [
    for (final Choice choice in items) _entry(choice),
  ];

  static _Entry _entry(Choice choice) {
    if (choice._name case final String name) {
      return _Entry(choice, '', _folded(name), choice.detail.toLowerCase(), _folded(choice.key));
    }
    final (String? scope, String name) = _split(choice.name);
    return _Entry(choice, scope ?? '', name, choice.detail.toLowerCase());
  }

  String _same(String value) {
    if (!ids) return value;
    final String lower = value.trim().toLowerCase();
    final String mark = lower.startsWith('#') ? '#' : '';
    final String id = lower.substring(mark.length);
    return id.contains(':') ? lower : '${mark}minecraft:$id';
  }

  Choice? find(String value) => _byKey[_same(value)];

  bool has(String value) =>
      _known?.call(value) ?? (items.isEmpty || find(value) != null);

  /// Exact names first, then a path segment, a word, any other part of the
  /// name, the name without its separators and last the description. A value that has a
  /// name of its own is also found by what it is written as. The list order holds inside
  /// each rank.
  List<Choice> match(String term, {Iterable<String> first = const []}) {
    final String text = term.trim();
    if (text.isEmpty) {
      final Set<Choice> lead = {for (final String key in first) ?find(key)};
      return lead.isEmpty
          ? items
          : [...lead, ...items.where((Choice c) => !lead.contains(c))];
    }
    final (String? scope, String name) = _split(text);
    final String words = text.toLowerCase();
    final String joined = name.replaceAll('_', '');
    final String folded = _folded(text);
    final List<String> parts = folded.split('_').where((String part) => part.isNotEmpty).toList();
    final List<List<Choice>> ranks = List.generate(6, (_) => <Choice>[]);
    for (final _Entry entry in _entries) {
      final int rank = entry.key.isEmpty
          ? _rank(entry, scope, name, joined, words)
          : _namedRank(entry, folded, parts, words);
      if (rank >= 0) ranks[rank].add(entry.choice);
    }
    return [for (final List<Choice> rank in ranks) ...rank];
  }

  static int _namedRank(_Entry entry, String text, List<String> parts, String words) {
    if (entry.key == text) return 0;
    final int rank = _rank(entry, null, text, text.replaceAll('_', ''), words);
    if (rank >= 0) return rank;
    return parts.every((String part) => entry.name.contains(part) || entry.key.contains(part)) ? 5 : -1;
  }

  static int _rank(
    _Entry entry,
    String? scope,
    String name,
    String joined,
    String words,
  ) {
    if (scope != null && entry.scope != scope) return -1;
    if (entry.name == name) return 0;
    int best = -1;
    for (
      int at = entry.name.indexOf(name);
      at >= 0;
      at = entry.name.indexOf(name, at + 1)
    ) {
      final int before = at == 0 ? _slash : entry.name.codeUnitAt(at - 1);
      if (before == _slash) return 1;
      if (!_inWord(before)) {
        best = 2;
      } else if (best < 0) {
        best = 3;
      }
    }
    if (best >= 0) return best;
    if (joined.isNotEmpty && entry.joined.contains(joined)) return 4;
    if (scope != null) return -1;
    if (entry.scope.startsWith(name)) return 2;
    return entry.detail.contains(words) ? 5 : -1;
  }
}

enum ChoiceStep { up, down, pageUp, pageDown, first, last }

/// What is typed, which rows that leaves and which one Enter takes.
class ChoiceCursor {
  final Choices choices;
  final String value;
  final Iterable<String> recent;
  String term = '';
  late List<Choice> rows;
  late int active;

  late final Choice? selected = choices.find(value);

  /// The current value of an open list that does not name it.
  late final Choice? _stray =
      choices.open && value.isNotEmpty && selected == null
      ? Choice(value)
      : null;
  late final bool _unknown = _stray != null && !choices.has(value);

  ChoiceCursor(this.choices, this.value, {this.recent = const []}) {
    type('');
  }

  bool unlisted(Choice choice) => _unknown && identical(choice, _stray);

  bool isSelected(Choice choice) => identical(choice, selected ?? _stray);

  void type(String text) {
    term = text;
    final List<Choice> found = choices.match(text, first: recent);
    final Choice? stray = _stray;
    final bool lead =
        stray != null &&
        (text.trim().isEmpty || Choices.of([stray]).match(text).isNotEmpty);
    rows = lead ? [stray, ...found] : found;
    active = text.trim().isEmpty
        ? rows.indexWhere(isSelected)
        : rows.isEmpty
        ? -1
        : 0;
  }

  void move(ChoiceStep step, int page) {
    if (rows.isEmpty) return;
    final int last = rows.length - 1;
    active = switch (step) {
      ChoiceStep.up => active < 0 ? last : active - 1,
      ChoiceStep.down => active + 1,
      ChoiceStep.pageUp => active - page,
      ChoiceStep.pageDown => math.max(active, 0) + page,
      ChoiceStep.first => 0,
      ChoiceStep.last => last,
    }.clamp(0, last);
  }

  /// The typed text when the list is open and does not name it.
  String? get typed {
    final String text = term.trim();
    return !choices.open || text.isEmpty || choices.find(text) != null
        ? null
        : text;
  }

  /// The value Enter takes.
  String? get entered => active >= 0 ? rows[active].key : typed;
}
