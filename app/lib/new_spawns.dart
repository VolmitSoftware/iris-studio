part of 'studio.dart';

/// Asks for one of [choices] and returns to the panel that wanted it.
typedef _PickInPanel = void Function(String title, String current, Choices choices, void Function(String choice) take);

/// What the New dialog asks about a spawn group.
extension _NewSpawns on _Studio {
  static const List<String> _landTypes = <String>['dimensions', 'regions', 'biomes'];

  /// Everything that can have spawn groups.
  List<String> get landFiles => <String>[for (final String type in _landTypes) ...index.targets(type)];

  /// The land that is on screen, or else the dimension.
  String get _shownLand => tab == 'Resources' && _landTypes.contains(fileType) ? path : pack.dimension;

  Map<String, _Start> _spawnStarts(Population plan) => <String, _Start>{
    for (final PopulationPreset preset in PopulationPreset.values)
      preset.title: (String file) => (plan..key = loadKey(file)).documents,
  };

  /// Where the group of [plan] is used. One that is made for a setting is used there.
  Widget _spawnPlace(Population plan, _PickInPanel pick) => choiceField(
    'Spawn in',
    'Spawn in',
    plan.owner.isEmpty ? 'None' : nameOf(plan.owner).full,
    () => pick(
      'Spawn in',
      plan.owner,
      Choices.of(<Choice>[
        const Choice('', '', null, 'None'),
        for (final String file in landFiles) Choice(file, nameOf(file).what, file, nameOf(file).full),
      ]),
      (String file) => plan.owner = file,
    ),
  );

  List<Widget> _spawnFields(Population plan, _PickInPanel pick, {required bool linked}) {
    Widget option(String title, String current, Choices choices, void Function(String choice) take) =>
        choiceField(title, title, choiceName(choices, current), () => pick(title, current, choices, take));
    Widget toggle(String title, bool value, void Function(bool on) set) =>
        _switch(label: title, value: value, onChanged: (bool on) => setPanel(() => set(on)));
    return <Widget>[
      option('Creature', plan.entity, choicesOf('entities', <dynamic>['type']), (String next) => plan.entity = next),
      option('Position', plan.group, choicesOf('spawners', <dynamic>['group']), (String next) => plan.group = next),
      option('Surface', plan.surface, choicesOf('entities', <dynamic>['surface']), (String next) => plan.surface = next),
      TextInput(
        label: 'Name tag',
        value: plan.name,
        size: ComponentSize.sm,
        onChanged: (String text) => plan.name = text,
      ),
      toggle('Initial population', plan.initial, (bool on) => plan.initial = on),
      if (!linked) toggle('Use object marker', plan.marker, (bool on) => plan.marker = on),
      toggle('Replace vanilla drops', plan.replaceDrops, (bool on) => plan.replaceDrops = on),
      if (plan.replaceDrops)
        option('Drop item', plan.item, choicesOf('loot', <dynamic>['loot', 0, 'type']), (String next) => plan.item = next),
      if (!plan.initial) hourStrip(plan.start, plan.end),
      hint('Up to ${plan.amount} per group   ·   ${counted(plan.documents.length, 'new file')}'),
    ];
  }
}
