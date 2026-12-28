/// Every scope of a pairing, in the order shown.
const List<String> scopeOrder = <String>[
  'read',
  'monitor',
  'pregen',
  'apply',
  'apply:commands',
];

/// A scope in words; an unknown one as it is.
String scopeWord(String scope) => switch (scope) {
  'read' => 'Read packs',
  'monitor' => 'Monitor the server',
  'pregen' => 'Control pregeneration',
  'apply' => 'Apply packs',
  'apply:commands' => 'Apply files that run console commands',
  _ => scope,
};

/// What a pairing allows, one line each, in [scopeOrder], unknown scopes last.
List<String> scopeLines(Iterable<String> scopes) {
  final Set<String> given = scopes.toSet();
  return <String>[
    for (final String scope in scopeOrder)
      if (given.contains(scope)) scopeWord(scope),
    for (final String scope in given)
      if (!scopeOrder.contains(scope)) scope,
  ];
}

/// The command that makes a pairing link, with the [scopes] and [packs] it
/// should have where they differ from what the server gives by itself.
String pairCommand({
  Iterable<String>? scopes,
  Iterable<String>? packs,
  String? pack,
}) {
  final Set<String> given = scopes?.toSet() ?? const <String>{};
  final bool usual =
      given.isEmpty ||
      given.length == 4 && scopeOrder.take(4).every(given.contains);
  return <String>[
    '/iris editor pair',
    if (!usual) 'scopes=${_ordered(given).join(',')}',
    if (packs != null) 'packs=${packs.join(',')}',
    if (pack != null) 'pack=$pack',
  ].join(' ');
}

List<String> _ordered(Set<String> scopes) => <String>[
  for (final String scope in scopeOrder)
    if (scopes.contains(scope)) scope,
  for (final String scope in scopes)
    if (!scopeOrder.contains(scope)) scope,
];
