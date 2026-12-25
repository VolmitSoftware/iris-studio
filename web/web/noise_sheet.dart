import 'package:arcane_ui/arcane_ui.dart' show Color;
import 'package:iris_studio/noise_designer_sheet.dart';
import 'package:jaspr/dom.dart' as dom;
import 'package:jaspr/jaspr.dart';

String _css(Color color) => '#${(color.value & 0xffffff).toRadixString(16).padLeft(6, '0')}';

void _trace(SheetLine line, StringBuffer path) {
  String n(double value) => value.toStringAsFixed(1);
  NoiseSheet.trace(
    line.points,
    move: (double x, double y) => path.write('M${n(x)} ${n(y)}'),
    line: (double x, double y) => path.write('L${n(x)} ${n(y)}'),
    turn: (double cx, double cy, double x, double y) => path.write('Q${n(cx)} ${n(cy)} ${n(x)} ${n(y)}'),
  );
}

/// One path for all lines that look the same.
Iterable<Component> _paths(List<SheetLine> lines) {
  final Map<(String, double), StringBuffer> paths = <(String, double), StringBuffer>{};
  for (final SheetLine line in lines) {
    _trace(line, paths[(_css(line.color), line.width)] ??= StringBuffer());
  }
  return paths.entries.map((MapEntry<(String, double), StringBuffer> path) => Component.element(
    tag: 'path',
    attributes: <String, String>{
      'd': '${path.value}',
      'fill': 'none',
      'stroke': path.key.$1,
      'stroke-width': '${path.key.$2}',
    },
  ));
}

Component browserNoiseSheet(NoiseSheet sheet, Component child) => Component.element(
  tag: 'div',
  // A hidden overflow would scroll to a node that gets the focus.
  styles: const dom.Styles(raw: <String, String>{'position': 'absolute', 'inset': '0', 'overflow': 'clip'}),
  children: <Component>[_sheet(sheet, child)],
);

Component _sheet(NoiseSheet sheet, Component child) => Component.element(
  tag: 'div',
  styles: dom.Styles(raw: <String, String>{
    'position': 'absolute',
    'left': '0',
    'top': '0',
    'width': '0',
    'height': '0',
    'transform-origin': '0 0',
    'transform': 'translate(${sheet.x.toStringAsFixed(1)}px,${sheet.y.toStringAsFixed(1)}px) scale(${sheet.zoom})',
  }),
  children: <Component>[
    Component.element(
      tag: 'svg',
      attributes: const <String, String>{'width': '1', 'height': '1', 'aria-hidden': 'true'},
      styles: const dom.Styles(raw: <String, String>{
        'position': 'absolute',
        'overflow': 'visible',
        'pointer-events': 'none',
      }),
      children: _paths(sheet.lines).toList(),
    ),
    child,
  ],
);
