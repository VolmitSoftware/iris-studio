part of 'studio.dart';

extension _DecoratorEditor on _Studio {
  /// The decorators of [owner]. Only in a [cave] do they hang, climb and mind the headroom.
  List<Widget> decoratorRows(_Fields owner, String noun, {bool cave = false}) =>
      entryRows(owner, 'decorators', noun, (_Fields own, Json row, int i) => _decorator(own, row, noun, i, cave));

  /// Adds a decorator and opens it.
  void addDecorator(_Fields owner, Json recipe) {
    final Object? rows = owner.get('decorators');
    final int next = <Object?>[if (rows is List) ...rows].length;
    openEntry = _openKey(owner.child('decorators').child(next));
    owner.append('decorators', recipe);
  }

  Widget _decorator(_Fields own, Json row, String noun, int i, bool cave) {
    final String part = '${own.get('partOf', IrisDecorator.partOf)}';
    final Object? palette = row['palette'];
    final List<Json> blocks = <Json>[if (palette is List) ...palette.whereType<Json>()];
    final String first = blocks.isEmpty ? '' : '${blocks.first['block']}';
    final Object? top = own.get('topPalette');
    final bool tipped = top is List && top.isNotEmpty;
    final bool stacks = tipped || numberOr(row['stackMax'], IrisDecorator.stackMax) > 1 || flagOr(row['scaleStack'], IrisDecorator.scaleStack);
    return entryRow(
      own,
      noun,
      i,
      text: first.isEmpty
          ? '$noun ${i + 1}'
          : '${words(blockName(first).split(':').last)}${blocks.length > 1 ? ' +${blocks.length - 1}' : ''}',
      leading: first.isEmpty ? null : blockIcon(first, 24, blockStates(first, blocks.first['data'])),
      facts: <String>[
        if (part != IrisDecorator.partOf) words(part.toLowerCase()),
        _percent(numberOr(row['chance'], IrisDecorator.chance).toDouble()),
      ],
      settings: () => <Widget>[
        own.options('partOf', IrisDecorator.partOf, title: 'Place'),
        own.number('chance', IrisDecorator.chance),
        own.blocks(required: true, title: 'Blocks', weighted: true),
        own.ends('Stack', <(String, num, String)>[
          ('stackMin', IrisDecorator.stackMin, 'Min'),
          ('stackMax', IrisDecorator.stackMax, 'Max'),
        ]),
        if (cave) own.toggle('scaleStack', IrisDecorator.scaleStack, 'Percent of height'),
        if (cave && own.get('scaleStack', IrisDecorator.scaleStack) == true)
          own.number('absoluteMaxStack', IrisDecorator.absoluteMaxStack, title: 'Longest'),
        if (stacks) own.blocks(key: 'topPalette', title: 'Tip', weighted: true),
        if (tipped) own.number('topThreshold', IrisDecorator.topThreshold, title: 'Tip from'),
        own.style('style', IrisDecorator.style, title: 'Spread'),
        if (formsPatches(resolveMaterial(pack, own.get('style', IrisDecorator.style)) ?? IrisDecorator.style))
          own.number('patchFill', IrisDecorator.patchFill),
        if (cave) headroom(own),
        if (part == 'WALL') ...<Widget>[
          own.child('wallBand', prefix: '${own.prefix} band').ends('Wall band', const <(String, num, String)>[
            ('from', IrisWallBand.from, 'From'),
            ('to', IrisWallBand.to, 'To'),
          ]),
          own.child('wallBand', prefix: '${own.prefix} band').ends('Gap', const <(String, num, String)>[
            ('floorGap', IrisWallBand.floorGap, 'Floor'),
            ('ceilingGap', IrisWallBand.ceilingGap, 'Ceiling'),
          ], width: 43),
        ],
      ],
    );
  }
}
