import 'dart:async';

import 'package:arcane_ui/arcane_ui.dart';
import 'package:iris_studio/turn.dart';

/// Arcane UI measures the page once it is mounted. An empty page makes that
/// cheap, and the first screen is then a task of its own.
class Start extends StatefulWidget {
  final Widget Function() open;
  const Start(this.open, {super.key});
  @override
  State<Start> createState() => _StartState();
}

class _StartState extends State<Start> {
  Widget? _screen;

  @override
  void initState() {
    super.initState();
    unawaited(_open());
  }

  Future<void> _open() async {
    await nextTurn();
    setState(() => _screen = widget.open());
  }

  @override
  Widget build(BuildContext context) => _screen ?? const SizedBox.shrink();
}
