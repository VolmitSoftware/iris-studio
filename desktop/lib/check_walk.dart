import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:iris_studio/host.dart';
import 'package:iris_studio/pack_kinds.dart';
import 'package:iris_studio/view_list.dart';

/// Writes files as one archive to stdout. A check in the sandbox can write nowhere else that its
/// caller may read. What was written before a failure stays readable.
class CheckOutput {
  static const int _block = 512;

  void add(String name, Uint8List data) {
    final Uint8List head = Uint8List(_block);
    void text(int at, String value) => head.setAll(at, ascii.encode(value));
    String octal(int value, int digits) => '${value.toRadixString(8).padLeft(digits, '0')}\u0000';
    text(0, name);
    text(100, octal(0x1a4, 7));
    text(108, octal(0, 7));
    text(116, octal(0, 7));
    text(124, octal(data.length, 11));
    text(136, octal(0, 11));
    text(148, ' ' * 8);
    text(156, '0');
    text(257, 'ustar\u000000');
    text(148, '${octal(head.fold(0, (int sum, int byte) => sum + byte), 6)} ');
    stdout
      ..add(head)
      ..add(data)
      ..add(Uint8List(-data.length % _block));
  }

  Future<void> close() {
    stdout.add(Uint8List(_block * 2));
    return stdout.flush();
  }
}

/// Holds the app at the size that a check asks for, whatever the size of its window.
class CheckStage extends StatelessWidget {
  final ValueNotifier<Size> size;
  final GlobalKey capture;
  final Widget child;
  const CheckStage({super.key, required this.size, required this.capture, required this.child});

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<Size>(
    valueListenable: size,
    builder: (BuildContext context, Size size, Widget? child) => MediaQuery(
      data: MediaQuery.of(context).copyWith(size: size),
      child: OverflowBox(
        alignment: Alignment.topLeft,
        minWidth: size.width,
        maxWidth: size.width,
        minHeight: size.height,
        maxHeight: size.height,
        child: child,
      ),
    ),
    child: RepaintBoundary(key: capture, child: child),
  );
}

/// Uses the app as a person would, with presses and keys, and keeps pictures of it.
class CheckWalk {
  static const List<Size> sizes = <Size>[Size(1440, 880), Size(820, 520)];

  final StudioHost host;
  final ValueNotifier<Size> stage;
  final GlobalKey capture;
  final CheckOutput output;
  final List<String> problems = <String>[];
  int _pointer = 1;
  CheckWalk(this.host, this.stage, this.capture, this.output);

  RenderRepaintBoundary get _picture => capture.currentContext!.findRenderObject()! as RenderRepaintBoundary;

  Future<void> wait([int milliseconds = 350]) async {
    await Future<void>.delayed(Duration(milliseconds: milliseconds));
    await WidgetsBinding.instance.endOfFrame;
  }

  Future<Uint8List> _pixels(double scale, ui.ImageByteFormat format) async {
    await WidgetsBinding.instance.endOfFrame;
    final ui.Image image = await _picture.toImage(pixelRatio: scale);
    try {
      return (await image.toByteData(format: format))!.buffer.asUint8List();
    } finally {
      image.dispose();
    }
  }

  Future<void> shot(String name, {double scale = 1}) async {
    output.add('$name.png', await _pixels(scale, ui.ImageByteFormat.png));
    await stdout.flush();
  }

  /// The texts on screen that say that something is still being made.
  List<String> get _working => <String>[
    for (final Element element in _elements((Widget widget) => widget is RichText && _progress.hasMatch(widget.text.toPlainText())))
      if (_place(element).overlaps(Offset.zero & stage.value)) (element.widget as RichText).text.toPlainText(),
  ];

  static final RegExp _progress = RegExp(r'^(?!Choose|Move).{2,160}…$|/ [\d,]+ chunks$|\bLoading ');

  /// How many pixels of two pictures differ.
  static int _changes(Uint32List a, Uint32List b) {
    if (a.length != b.length) return a.length;
    int count = 0;
    for (int i = 0; i < a.length; i++) {
      if (a[i] != b[i]) count++;
    }
    return count;
  }

  /// Whether the middle of the stage shows more than an even surface with a loader or a form.
  static bool _drawn(Uint32List pixels, int width) {
    final int height = pixels.length ~/ width;
    final Map<int, int> colors = <int, int>{};
    int count = 0;
    for (int y = height ~/ 4; y < height * 3 ~/ 4; y += 3) {
      for (int x = width ~/ 2; x < width * 3 ~/ 4; x += 3) {
        colors.update(pixels[y * width + x], (int same) => same + 1, ifAbsent: () => 1);
        count++;
      }
    }
    return colors.values.every((int same) => same < count * .7);
  }

  /// Waits until nothing changes and nothing is being made. Tells when the first picture was there
  /// and when it was complete. A blinking caret does not count.
  Future<({Duration? first, Duration complete})> settled({
    Duration still = const Duration(milliseconds: 1600),
    Duration limit = const Duration(minutes: 5),
  }) async {
    const double scale = .5;
    const int caret = 60;
    final Stopwatch watch = Stopwatch()..start();
    Duration changed = Duration.zero;
    Duration? first;
    Uint32List? last;
    int moved = 0;
    while (watch.elapsed - changed < still) {
      if (watch.elapsed > limit) {
        throw StateError('still changing after ${limit.inSeconds} s, $moved pixels ${_working.join(', ')}');
      }
      final Duration now = watch.elapsed;
      final Uint32List next = (await _pixels(scale, ui.ImageByteFormat.rawRgba)).buffer.asUint32List();
      moved = last == null ? 0 : _changes(last, next);
      if (moved > caret || _working.isNotEmpty) changed = now;
      if (first == null && _drawn(next, (stage.value.width * scale).round())) first = now;
      last = next;
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    return (first: first, complete: changed);
  }

  /// Keeps the finished picture under [name] and notes how long it took.
  Future<void> look(String name) async {
    try {
      final (:Duration? first, :Duration complete) = await settled();
      String seconds(Duration time) => '${(time.inMilliseconds / 1000).toStringAsFixed(1)} s';
      final bool sketch = first != null && complete - first > const Duration(milliseconds: 500);
      stderr.writeln('$name ${seconds(complete)}${sketch ? ', first picture ${seconds(first)}' : ''}');
    } on StateError catch (error) {
      problem('$name ${error.message}');
    }
    await shot(name);
  }

  void problem(String text) {
    problems.add(text);
    stderr.writeln('PROBLEM $text');
  }

  void key(String key, {bool command = false}) => host.onKey!(key, command, false);

  List<Element> _elements(bool Function(Widget widget) test) {
    final List<Element> found = <Element>[];
    void visit(Element element) {
      if (test(element.widget)) found.add(element);
      element.visitChildElements(visit);
    }

    visit(capture.currentContext! as Element);
    return found;
  }

  /// The controls called [name], or else the texts that say it.
  List<Element> named(String name) {
    final List<Element> controls = _elements((Widget widget) => widget is Semantics && widget.properties.label == name);
    return controls.isNotEmpty ? controls : _elements((Widget widget) => widget is RichText && widget.text.toPlainText() == name);
  }

  Rect _place(Element element) {
    final RenderBox box = element.renderObject! as RenderBox;
    return box.localToGlobal(Offset.zero) & box.size;
  }

  bool _reachable(Element element) {
    final RenderObject? box = element.renderObject;
    if (box is! RenderBox || !box.attached || !box.hasSize || box.size.isEmpty) return false;
    final HitTestResult hit = HitTestResult();
    WidgetsBinding.instance.hitTestInView(hit, _place(element).center, View.of(element).viewId);
    return hit.path.any((HitTestEntry entry) => entry.target == box);
  }

  /// The place of the control called [name].
  Rect at(String name) => _place(named(name).firstWhere(_reachable, orElse: () => throw StateError('nothing is called "$name"')));

  bool _beside(Element element) => _place(element).right < 300;

  /// Presses what is called [name], where a dialog is on top of what it covers. Only the sidebar
  /// counts with [beside], because the picture can use the same words.
  Future<void> press(String name, {bool beside = false}) async {
    List<Element> find() => named(name).where((Element element) => !beside || _beside(element)).toList();
    final List<Element> found = find();
    if (found.isEmpty) throw StateError('nothing is called "$name"');
    Element? target = found.where(_reachable).lastOrNull;
    if (target == null) {
      await Scrollable.ensureVisible(found.last, alignment: .5);
      await wait(100);
      target = find().where(_reachable).lastOrNull;
      if (target == null) throw StateError('"$name" cannot be reached');
    }
    await tap(_place(target).center);
  }

  void _send(PointerEvent event) => GestureBinding.instance.handlePointerEvent(event);

  /// Moves the mouse to [from], holds [buttons] and lets go at [to].
  Future<void> drag(Offset from, Offset to, {int buttons = kPrimaryButton}) async {
    final int view = View.of(capture.currentContext!).viewId;
    const PointerDeviceKind mouse = PointerDeviceKind.mouse;
    final int pointer = _pointer++;
    _send(PointerAddedEvent(viewId: view, kind: mouse, position: from));
    _send(PointerHoverEvent(viewId: view, kind: mouse, position: from));
    await wait(40);
    _send(PointerDownEvent(viewId: view, kind: mouse, pointer: pointer, position: from, buttons: buttons));
    if (from != to) {
      const int steps = 8;
      for (int i = 1; i <= steps; i++) {
        _send(PointerMoveEvent(
          viewId: view,
          kind: mouse,
          pointer: pointer,
          position: Offset.lerp(from, to, i / steps)!,
          delta: (to - from) / steps.toDouble(),
          buttons: buttons,
        ));
        await wait(30);
      }
    }
    _send(PointerUpEvent(viewId: view, kind: mouse, pointer: pointer, position: to));
    // Out of the way, so that nothing stays highlighted.
    final Offset away = Offset(stage.value.width - 2, stage.value.height - 2);
    _send(PointerHoverEvent(viewId: view, kind: mouse, position: away));
    _send(PointerRemovedEvent(viewId: view, kind: mouse, position: away));
    await wait();
  }

  Future<void> tap(Offset place) => drag(place, place);

  Future<void> wheel(Offset place, double amount) async {
    _send(PointerScrollEvent(viewId: View.of(capture.currentContext!).viewId, position: place, scrollDelta: Offset(0, amount)));
    await wait();
  }

  /// Fills the field called [name].
  Future<void> type(String name, String text) async {
    final List<Element> fields = _elements((Widget widget) => widget is EditableText);
    final List<Rect> captions = named(name).map(_place).toList();
    final Element? field = fields.where((Element field) {
      final Offset middle = _place(field).center;
      return captions.any((Rect caption) => caption.inflate(4).contains(middle) || caption.contains(_place(field).centerLeft));
    }).lastOrNull;
    if (field == null) throw StateError('no field is called "$name"');
    final EditableTextState state = (field as StatefulElement).state as EditableTextState;
    state.updateEditingValue(TextEditingValue(text: text, selection: TextSelection.collapsed(offset: text.length)));
    await wait();
  }

  /// Runs [steps] and goes on with the next part of the check when one fails.
  Future<void> part(String name, Future<void> Function() steps) async {
    try {
      await steps();
    } catch (error) {
      problem('$name: $error');
      await shot('$name-problem');
      for (int i = 0; i < 4; i++) {
        key('ESCAPE');
      }
      await wait();
    }
  }

  static String file(String name) => name.toLowerCase().replaceAll(RegExp('[^a-z0-9]+'), '-');

  /// Every view, every layer of the map, every page of Iris and every kind of the Pack side.
  Future<void> everything(String folder) async {
    int count = 0;
    Future<void> visit(String name, Future<void> Function() open) {
      final String picture = '$folder/${'${++count}'.padLeft(2, '0')}-${file(name)}';
      return part(picture, () async {
        await open();
        await look(picture);
      });
    }

    for (final StudioView view in studioViews) {
      await visit('view ${view.name}', () async => key(view.key));
    }
    for (final MapLayer layer in studioLayers) {
      await visit(layerTitle(layer), () async => key(layer.key));
    }
    for (final IrisPage page in irisPages) {
      await visit('iris ${page.name}', () async {
        await press(Side.iris.title, beside: true);
        await press(page.name, beside: true);
      });
    }
    await press(Side.pack.title, beside: true);
    for (final PackKind kind in PackKind.values) {
      if (named('Back to Pack').isNotEmpty) await press('Back to Pack');
      if (named(kind.title).where(_beside).isEmpty) continue;
      await visit('pack ${kind.title}', () async {
        await press(kind.title, beside: true);
        final Element? first = _elements((Widget widget) => widget is Semantics && (widget.properties.label ?? '').startsWith('Open '))
            .where(_beside).firstOrNull;
        if (first != null) await tap(_place(first).center);
      });
    }
  }
}
