part of 'studio.dart';

typedef PanelAction = ({String label, void Function() open});

extension _ChoicePicker on _Studio {
  /// Rows show their picture when [art] is set and are tall enough for it.
  void pickChoice(
    String title,
    String value,
    Choices choices,
    void Function(String) onSelect, {
    PanelAction? other,
    Widget Function(Choice)? art,
    double? artHeight,
  }) {
    final back = (dialogName, dialogHeight, dialogFits, dialog);
    final ChoiceCursor cursor = choiceCursor(choices, value);
    final Widget Function(double, double) list = choiceList(
      title,
      cursor,
      (String key) {
        closePanel();
        onSelect(key);
      },
      other: other,
      art: art,
      artHeight: artHeight,
    );
    final double row = choiceHeight(choices, artHeight);
    panel(
      title,
      list,
      height:
          54 +
          ChoiceBox.frame(footer: choices.open || other != null) +
          row * math.max(2, cursor.rows.length),
    );
    if (back.$4 != null) {
      dismiss = () {
        dialogName = back.$1;
        dialogHeight = back.$2;
        dialogFits = back.$3;
        dialog = back.$4;
      };
    }
  }

  double choiceHeight(Choices choices, double? artHeight) =>
      artHeight ??
      (choices.described
          ? 36 + 14.0 * _detailLines(choices)
          : choices.pictured
          ? 44
          : winWidth < 525
          ? 44
          : 30);

  /// Two lines for the descriptions when one is too narrow for the longest. A letter takes some six pixels.
  int _detailLines(Choices choices) => choices.longest * 6 > math.min(winWidth, 680) - 70 ? 2 : 1;

  ChoiceCursor choiceCursor(Choices choices, String value) => ChoiceCursor(
    choices,
    value,
    recent: choices.source.isEmpty
        ? const []
        : recentChoices.putIfAbsent(choices.source, () => []),
  );

  /// The picker without a panel. Its cursor keeps what is typed.
  Widget Function(double, double) choiceList(
    String title,
    ChoiceCursor cursor,
    void Function(String) onSelect, {
    PanelAction? other,
    Widget Function(Choice)? art,
    double? artHeight,
  }) {
    final Choices choices = cursor.choices;
    final Widget Function(Choice)? pictured =
        art ?? (choices.source == 'item' ? (Choice choice) => itemIcon(choice.key, 24) : null);
    final String owner = dialog == null ? '' : dialogName;
    void select(String key) {
      if (recentChoices[choices.source] case final List<String> recent) {
        recent
          ..remove(key)
          ..insert(0, key);
        if (recent.length > 5) recent.removeLast();
      }
      onSelect(key);
    }

    Widget? footer() => !choices.open && other == null
        ? null
        : Row(
            spacing: 6,
            children: [
              if (other != null) action(other.label, other.open),
              if (cursor.typed case final String text)
                Expanded(
                  child: _Press(
                    'Use $text',
                    () => select(text),
                    outlined: true,
                    fill: true,
                  ),
                ),
            ],
          );
    return (double w, double h) => PlatformSlot(
      choiceSlot,
      ChoiceBox(
        title: title,
        cursor: cursor,
        height: h,
        rowHeight: choiceHeight(choices, artHeight),
        colors: paint,
        pick: select,
        row: (int i) => _choiceFace(cursor, i, pictured),
        footer: footer,
        returns: () => dialog == null || dialogName == owner,
      ),
      key: ValueKey<ChoiceCursor>(cursor),
      fallback: const SizedBox.shrink(),
    );
  }

  Widget _choiceFace(ChoiceCursor cursor, int i, Widget Function(Choice)? art) {
    final Choice choice = cursor.rows[i];
    final int lines = _detailLines(cursor.choices);
    final Widget detail = label(choice.detail, muted: true, size: 11, lines: lines);
    return Row(
      spacing: 8,
      children: [
        if (art != null)
          art(choice)
        else if (choice.file case final String file)
          filePicture(file, 34),
        Expanded(
          child: stack([
            label(
              choice.name,
              mono: choice.file == null && choice.name == choice.key,
              size: choice.file == null ? 12 : 13,
            ),
            if (choice.detail.isNotEmpty)
              choice.detail.length * 6 > lines * (math.min(winWidth, 680) - 70) ? Tooltip(message: choice.detail, child: detail) : detail,
          ], gap: 2),
        ),
        if (cursor.unlisted(choice))
          label('Unknown', size: 12, color: paint.problem),
        if (cursor.isSelected(choice)) ArcaneIcon.check(size: IconSize.sm),
      ],
    );
  }

  PanelAction createResource({
    required String type,
    Json? initial,
    required void Function(Pack next, String key) linked,
  }) => (
    label: 'Create ${typeNoun(type)}',
    open: () => newResource(type: type, initial: initial, linked: linked),
  );

  /// Marks the value of a row. The box puts both on one line in a browser.
  Widget unknownMark() =>
      Container(child: label('Unknown', size: 12, color: paint.problem));

  /// A setting that takes one of [choices]. The placeholder stands for a
  /// setting that has no value yet.
  Widget choiceRow(
    String name,
    String? value,
    Choices choices,
    void Function(String) update, {
    String? title,
    String placeholder = '',
    PanelAction? other,
    Widget? art,
  }) => choiceButton(
    name,
    choiceName(choices, value == null || value.isEmpty ? placeholder : value),
    () => pickChoice(
      title ?? words(name),
      value ?? (choices.find(placeholder) == null ? '' : placeholder),
      choices,
      update,
      other: other,
    ),
    title: title,
    unknown: value != null && value.isNotEmpty && !choices.has(value),
    art: art,
  );

  Widget enumRow(
    String name,
    String value,
    Iterable<String> choices,
    void Function(String) update, {
    String? title,
  }) => choiceRow(name, value, Choices.values(choices), update, title: title);

  /// A choice in a dialog, in line with the text fields above it.
  Widget choiceField(String name, String title, String value, void Function() open) => Row(children: <Widget>[
    Expanded(child: label(title)),
    _Press(
      'Choose $name',
      open,
      outlined: true,
      child: Row(mainAxisSize: MainAxisSize.min, spacing: 6, children: <Widget>[
        Container(constraints: const BoxConstraints(maxWidth: 260), child: label(value)),
        ArcaneIcon.chevronDown(size: IconSize.xs),
      ]),
    ),
  ]);

  Widget choiceButton(
    String name,
    String value,
    void Function() open, {
    String? title,
    bool unknown = false,
    Widget? art,
  }) => rowItem(
    'Choose $name',
    open,
    text: title ?? words(name),
    trailing: Row(
      mainAxisSize: MainAxisSize.min,
      spacing: 4,
      children: [
        ?art,
        Container(
          constraints: const BoxConstraints(maxWidth: 152),
          child: label(
            value,
            size: 12,
            color: unknown ? paint.problem : paint.link,
          ),
        ),
        if (unknown) unknownMark(),
        ArcaneIcon.chevronDown(size: IconSize.xs),
      ],
    ),
  );
}
