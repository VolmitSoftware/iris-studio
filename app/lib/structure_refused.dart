part of 'studio.dart';

/// What Iris turned down on the way to a plan.
extension _StructureRefused on _Studio {
  static const double _title = 28, _row = 30;

  /// The final layout sums up what was refused, unless something was refused at its own step.
  bool _refusedSum(StructureReplay plan, int step) => step >= plan.steps.length - 1 && plan.refusedAt(step).isEmpty;

  /// As many rows as the fullest step needs, so nothing moves from step to step.
  int _refusedRows(StructureReplay plan) => math.min(
    4,
    <int>[
      if (_refusedSum(plan, plan.steps.length - 1)) _refusedOnce(plan).length,
      for (int i = 0; i < plan.steps.length; i++) plan.refusedAt(i).length,
    ].fold(0, math.max),
  );

  double refusedHeight(StructureReplay? plan) =>
      plan == null || plan.refusals.isEmpty ? 0 : _title + 6 + _row * _refusedRows(plan);

  Map<(String, String), int> _refusedOnce(StructureReplay plan) {
    final Map<(String, String), int> times = <(String, String), int>{};
    for (final StructureRefusal each in plan.refusals) {
      times.update((each.key, each.reason), (int count) => count + 1, ifAbsent: () => 1);
    }
    return times;
  }

  /// What was refused at the step shown.
  Widget? refusedList(StructureReplay plan) {
    if (plan.refusals.isEmpty) return null;
    final _StructureState ui = structureUI;
    final bool sum = _refusedSum(plan, ui.step);
    final List<Widget> rows = sum
        ? <Widget>[
            for (final MapEntry<(String, String), int> entry in _refusedOnce(plan).entries)
              _refusedRow(entry.key.$1, entry.value == 1 ? entry.key.$2 : '${entry.key.$2}  ·  ${entry.value} times'),
          ]
        : <Widget>[
            for (final StructureRefusal each in plan.refusedAt(ui.step))
              _refusedRow(
                each.key,
                each.reason,
                active: ui.refused == each,
                pick: each.marked ? () => setState(() => ui.refused = ui.refused == each ? null : each) : null,
              ),
          ];
    return SizedBox(
      height: refusedHeight(plan) - 6,
      child: rows.isEmpty
          ? null
          : stack(<Widget>[
              group(sum ? 'Refused' : 'Refused here', flush: true),
              scroll(stack(rows, gap: 2), _row * _refusedRows(plan), id: 'refused-$path-${ui.step}', name: 'Refused objects'),
            ], gap: 0),
    );
  }

  Widget _refusedRow(String key, String reason, {bool active = false, void Function()? pick}) {
    final String file = targetPath('objects', key) ?? 'objects/$key.iob';
    final String name = nameOf(file).title;
    return rowItem(
      '$name  ·  $reason',
      pick,
      text: name,
      leading: filePicture(file, 24),
      active: active,
      trailing: label(reason, size: 12, muted: true),
    );
  }
}
