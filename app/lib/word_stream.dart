import 'dart:typed_data';

/// Numbers and texts in one flat block that changes threads without a copy.
/// Each different text is kept once.
class WordWriter {
  final Map<String, int> _ids = <String, int>{};
  final List<String> texts = <String>[];
  Int32List _words = Int32List(1 << 14);
  int _length = 0;

  Int32List get words => _words.sublist(0, _length);

  void add(int word) {
    if (_length == _words.length) {
      _words = Int32List(_length * 2)..setAll(0, _words);
    }
    _words[_length++] = word;
  }

  int _id(String text) => _ids[text] ??= (texts..add(text)).length - 1;

  void text(String value) => add(_id(value));

  /// Null is allowed here only.
  void optional(String? value) => add(value == null ? -1 : _id(value));

  void list(Iterable<String> values) {
    add(values.length);
    values.forEach(text);
  }

  /// The keys and list positions that lead to a setting.
  void trail(List<dynamic> steps) {
    add(steps.length);
    for (final Object? step in steps) {
      add(step is int ? -1 - step : _id(step! as String));
    }
  }
}

class WordReader {
  final Int32List _words;
  final List<String> _texts;
  int _at = 0;
  WordReader(this._words, this._texts);

  bool get done => _at == _words.length;
  int next() => _words[_at++];
  String text() => _texts[next()];

  String? optional() {
    final int id = next();
    return id < 0 ? null : _texts[id];
  }

  Iterable<String> list() => Iterable<String>.generate(next(), (int _) => text());

  List<dynamic> trail() => <dynamic>[
    for (int left = next(); left > 0; left--)
      switch (next()) {
        final int step when step < 0 => -1 - step,
        final int id => _texts[id],
      },
  ];
}
