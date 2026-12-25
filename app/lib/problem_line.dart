part of 'studio.dart';

extension _ProblemLine on _Studio {
  /// [text], with the name of the file that Iris found the problem in and the way there.
  Widget problemLine(String text, NoiseProblem? problem) {
    final String file = problem?.file ?? '';
    if (history == null || !pack.files.containsKey(file)) return label(readable(text), wrap: true, selectable: true, size: 12);
    final String name = nameOf(file).full;
    return stack(<Widget>[
      label('$name  ·  ${readable(text)}', wrap: true, selectable: true, size: 12),
      bar(<Widget>[action('Open $name', () => openResource(file, trail: problem!.trail))]),
    ], gap: 6);
  }
}
