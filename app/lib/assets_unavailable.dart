/// App data did not arrive. After a new release its old files are gone, so
/// the page has to load again.
class AssetsUnavailable implements Exception {
  static const String text = 'Studio could not load some of its files.';
  final String name;
  final Object cause;
  const AssetsUnavailable(this.name, this.cause);
  @override
  String toString() => text;
}
