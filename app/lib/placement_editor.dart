part of 'studio.dart';

extension _PlacementEditor on _Studio {
  /// The procedural and saved objects that [owner] places, with what matters in a [cave].
  List<Widget> placementRows(_Fields owner, {bool cave = false}) => <Widget>[
    ...entryRows(owner.child('proceduralObjects'), 'recipes', 'Procedural object',
        (_Fields own, Json row, int i) => _placement(own, row, 'Procedural object', i, cave)),
    ...entryRows(owner, 'objects', 'Object', (_Fields own, Json row, int i) => _placement(own, row, 'Object', i, cave)),
  ];

  /// Places one more object and opens its settings.
  void addPlacement(_Fields owner) {
    final Object? rows = owner.get('objects');
    openEntry = _openKey(owner.child('objects').child(rows is List ? rows.length : 0));
    owner.addReference(
      'objects',
      'objects',
      title: 'Object',
      unique: false,
      wrap: (String key) => newPlacement(<String>[key]),
    );
  }

  Widget _placement(_Fields own, Json row, String noun, int i, bool cave) {
    final Object? place = row['place'];
    final List<String> keys = <String>[if (place is List) ...place.whereType<String>()];
    final String? first = keys.isEmpty ? null : targetPath('objects', keys.first);
    final String mode = '${own.get('mode', IrisObjectPlacement.mode)}';
    return entryRow(
      own,
      noun,
      i,
      text: first == null ? '$noun ${i + 1}' : '${nameOf(first).full}${keys.length > 1 ? ' +${keys.length - 1}' : ''}',
      leading: first == null ? null : filePicture(first, 26),
      facts: <String>[_percent(numberOr(row['chance'], IrisObjectPlacement.chance).toDouble())],
      settings: () => <Widget>[
        own.references('place', 'objects', title: 'Objects'),
        own.number('chance', IrisObjectPlacement.chance),
        own.number('separation', IrisObjectPlacement.separation, title: 'Spacing'),
        if (numberOr(row['separation'], IrisObjectPlacement.separation) == 0) own.number('density', IrisObjectPlacement.density),
        own.options('mode', IrisObjectPlacement.mode),
        own.child('translate', prefix: '${own.prefix} offset').number('y', IrisObjectTranslate.y, title: 'Y offset'),
        own.options('mirror', IrisObjectPlacement.mirror),
        if (cave) ...<Widget>[
          own.options('carvingSupport', IrisObjectPlacement.carvingSupport),
          if (mode != 'CEILING_HANG') own.options('caveAnchorMode', IrisObjectPlacement.caveAnchorMode, title: 'Stands on'),
          headroom(own),
        ],
        if (mode.endsWith('STILT') || mode == 'CEILING_HANG') ..._stilt(own.child('stiltSettings', prefix: '${own.prefix} stilt'), mode),
      ],
    );
  }

  List<Widget> _stilt(_Fields stilt, String mode) => <Widget>[
    group('Stilt'),
    if (mode == 'ORGANIC_STILT' || mode == 'CEILING_HANG') ...<Widget>[
      stilt.number('organicMaxScan', IrisStiltSettings.organicMaxScan, title: 'Reach'),
      stilt.number('organicJitter', IrisStiltSettings.organicJitter, title: 'Ragged edge'),
      stilt.number('organicScratch', IrisStiltSettings.organicScratch, title: 'Broken tips'),
    ] else ...<Widget>[
      stilt.number('yMax', IrisStiltSettings.yMax, title: 'Longest'),
      stilt.number('yRand', IrisStiltSettings.yRand, title: 'Random length'),
      stilt.number('overStilt', IrisStiltSettings.overStilt, title: 'Into the ground'),
    ],
  ];
}
