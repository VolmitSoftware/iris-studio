part of 'studio.dart';

final RegExp _lastWords = RegExp(r'^(.{10,}?) (\S.{4,14})$');

/// [text] on one line. A long name loses its middle, because its end tells it from the others.
Widget nameLine(String text, {bool bold = false, bool muted = false, double size = 13, Color? color}) {
  Widget part(String text) => label(text, bold: bold, muted: muted, size: size, color: color);
  return switch (_lastWords.firstMatch(text)) {
    final RegExpMatch words => Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: size * .28,
      // The browser takes the flex for how much more the start shrinks than the end.
      children: <Widget>[Flexible(flex: 1000, child: part(words[1]!)), part(words[2]!)],
    ),
    null => part(text),
  };
}

/// How files are called on screen.
extension _PackLabels on _Studio {
  /// The kind and the name of [file]. A file that the pack does not have gets the name its
  /// key says.
  PackName nameOf(String file) => file == _waterTab
      ? PackName(file, PackKind.water, PackKind.water.title)
      : _modName(file) ?? (history == null ? absentName(file) : index.names.of(file));

  /// The name in one line, with a muted suffix.
  Widget nameLabel(String file, {bool bold = false, bool muted = false, double size = 13, Color? color}) {
    final PackName name = nameOf(file);
    final Widget title = nameLine(name.title, bold: bold, muted: muted, size: size, color: color);
    if (name.suffix.isEmpty) return title;
    // A short title is cut last.
    final bool short = name.title.length < 16;
    return Row(
      spacing: 5,
      children: <Widget>[
        short ? title : Flexible(child: title),
        Flexible(flex: short ? 1000 : 1, child: label('· ${name.suffix}', muted: true, size: size)),
      ],
    );
  }

  /// What the setting at [trail] of [file] has, with names for the files it refers to.
  String describe(String file, List<dynamic> trail, dynamic value) => summary(
    value,
    named: (List<Object> at, String text) => switch (index.linkAt(file, <dynamic>[...trail, ...at])) {
      final Link link => switch (text.split('#')) {
        [_, final String variant] => '${nameOf(link.to).full}   #$variant',
        _ => nameOf(link.to).full,
      },
      null => null,
    },
  );

  /// The value of a setting that takes one of [choices].
  String choiceName(Choices choices, String value) {
    if (choices.find(value) case final Choice choice) return choice.name;
    final String type = choices.source;
    final bool files = widget.schemas.types.contains(type) || type.startsWith('snippet/');
    return switch (files ? targetPath(type, value) : null) {
      final String file => nameOf(file).full,
      null => value,
    };
  }

  /// The name of the shared setting that a value of a document links to.
  String sharedName(Object? link) => nameOf('$link.json').full;

  /// What [file] is and how it is called, for lists of several kinds.
  String called(String file) {
    final PackName name = nameOf(file);
    return name.what == name.full ? name.full : '${name.what} ${name.full}';
  }

  /// What [pack] has, by kind and with the names in their order.
  List<(PackKind, List<String>)> contents(Pack pack) {
    final PackNames names = inspector.index(pack).names;
    return <(PackKind, List<String>)>[
      for (final PackKind kind in PackKind.values)
        if (names.files.containsKey(kind)) (kind, <String>[for (final String file in names.sorted(kind)) names.of(file).full]),
    ];
  }

  /// [text] with the names of the files it mentions.
  String readable(String text) => withNames(text, nameOf);
}
