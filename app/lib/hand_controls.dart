part of 'studio.dart';

/// The settings of a hand by what they change. What is in none of them comes last, so a new setting of Iris needs no change here.
const Map<String, List<String>> _handSettings = <String, List<String>>{
  'Pose': <String>['into', 'blend', 'side', 'size', 'sizeScale', 'pitch', 'azimuth', 'facing'],
  'Fingers': <String>['fingers', 'length', 'thickness', 'bend', 'curl', 'spread', 'claws', 'missing', 'broken'],
  'Palm and wrist': <String>['palm', 'cup', 'wrist', 'tilt', 'twist'],
  'Arm': <String>['arm', 'elbow', 'lean', 'buried'],
  'Joints and surface': <String>['joints', 'sinews', 'flesh', 'gnarl', 'roughness'],
  'Two hands': <String>['pair', 'otherPose', 'gap', 'apart'],
};

extension _HandControls on _Studio {
  Widget handControls(Recipe recipe, RecipePart part) {
    final List<dynamic> trail = <dynamic>[...part.trail, 'hand'];
    final _Cursor hand = _Cursor(this, recipe.doc, trail);
    final Json shape = part.shape;
    final String pose = '${shape['pose'] ?? PartHand.pose}';
    Widget drawn(String pose, double side, String alt) {
      final Json trial = handInPose(shape, pose, params: recipe.params);
      return _Drawn(
        (jsonEncode(trial), widget.atlas),
        null,
        () => Growth(pack, Recipe(trial), 1, 0).model().render(widget.atlas, pixels: (side * 2).round()),
        alt: alt,
        width: side,
        height: side,
        keep: true,
      );
    }

    final Set<String> grouped = <String>{for (final List<String> names in _handSettings.values) ...names};
    return stack(<Widget>[
      Row(
        spacing: 8,
        children: <Widget>[
          _Press(
            'Choose pose',
            () => pickChoice(
              'Pose',
              pose,
              Choices.values(IrisEnums.HandPose),
              (String pose) => hand.put('pose', pose),
              art: (Choice choice) => drawn(choice.key, 64, ''),
              artHeight: 70,
            ),
            height: 92,
            padding: 2,
            tip: words(pose),
            child: drawn(pose, 88, words(pose)),
          ),
          Expanded(child: heading(words(pose))),
        ],
      ),
      for (final MapEntry<String, List<String>> entry in _handSettings.entries) ...<Widget>[
        group(entry.key),
        settingForm(recipe.doc, trail, names: entry.value.where(hand.available.containsKey)),
        if (entry.key == 'Fingers') _digits(hand),
      ],
      group('Roles'),
      settingForm(recipe.doc, trail, without: <String>{...grouped, 'pose', 'thumb', 'each', 'part'}),
    ], gap: 5);
  }

  /// One button for the thumb and each finger, which has settings of its own once it is pressed.
  Widget _digits(_Cursor hand) {
    final List<dynamic> own = hand.get('each') is List ? hand.get('each') as List<dynamic> : const <dynamic>[];
    final Object? count = hand.get('fingers');
    final int most = switch (count) {
      final num count => count.round(),
      null => PartHand.fingers.round(),
      _ => PackLimits.MAX_PROCEDURAL_HAND_FINGERS,
    };
    int entryOf(int finger) => own.indexWhere((dynamic entry) => entry is Json && (entry['finger'] ?? HandFinger.finger) == finger);
    final int open = designer.digit;
    final int entry = open > 0 ? entryOf(open) : -1;
    final bool has = open == 0 ? hand.has('thumb') : entry >= 0;
    void fingers(List<dynamic> entries) => entries.isEmpty ? hand.remove('each') : hand.put('each', entries);
    void remove() {
      setState(() => designer.digit = -1);
      open == 0 ? hand.remove('thumb') : fingers(<dynamic>[...own]..removeAt(entry));
    }

    // A digit that was opened and left as it was keeps no settings of its own.
    void press(int digit) {
      final int next = digit == open ? -1 : digit;
      setState(() => designer.digit = next);
      final Object? thumb = hand.get('thumb');
      if (open == 0 && thumb is Json && thumb.isEmpty) hand.remove('thumb');
      if (next == 0 && thumb == null) hand.put('thumb', <String, dynamic>{});
      final List<dynamic> entries = <dynamic>[
        for (int index = 0; index < own.length; index++)
          if (index != entry || (own[index] as Json).length > 1) own[index],
        if (next > 0 && entryOf(next) < 0) <String, dynamic>{'finger': next},
      ];
      if (entries.length != own.length || next > 0 && entryOf(next) < 0) fingers(entries);
    }

    return stack(<Widget>[
      inset(
        bar(<Widget>[
          for (int digit = 0; digit <= most; digit++)
            tool(
              digit == 0 ? 'Thumb' : 'Finger $digit',
              () => press(digit),
              active: open == digit,
            ),
        ], gap: 3),
        x: 8,
        y: 3,
      ),
      if (has)
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Expanded(
              child: settingForm(
                hand.document,
                <dynamic>[...hand.trail, if (open == 0) 'thumb' else ...<dynamic>['each', entry]],
                without: const <String>{'finger'},
                owner: open == 0 ? 'Thumb' : 'Finger $open',
              ),
            ),
            tool(open == 0 ? 'Remove settings of the thumb' : 'Remove settings of finger $open', remove, icon: ArcaneIcon.trash2),
          ],
        ),
    ], gap: 3);
  }
}
