/// A text editor on this computer that a pack folder can open in.
abstract class CodeEditor {
  final String name;

  /// Whether it opens the workspace file. The others open the folder.
  final bool workspace;
  const CodeEditor(this.name, {required this.workspace});

  /// Opens the file or folder at [path], which the editor may take from Studio.
  Future<void> open(String path);
}
