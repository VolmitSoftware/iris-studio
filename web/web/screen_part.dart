import 'package:arcane_ui/arcane_ui.dart' show Widget;
import 'package:iris_studio/screen_part.dart';
import 'package:jaspr/jaspr.dart';

class BrowserPart extends StatelessComponent {
  final ScreenPart part;
  final Component Function(Widget) render;
  const BrowserPart(this.part, this.render);

  @override
  bool shouldRebuild(BrowserPart next) => next.part.inputs != part.inputs;

  @override
  Component build(BuildContext context) => render(part.build());
}
