/// A number and what it counts.
String counted(int number, String one, [String? many]) => '$number ${number == 1 ? one : many ?? '${one}s'}';

String grouped(int number) => '$number'.replaceAll(RegExp(r'\B(?=(\d{3})+$)'), ',');

/// The size of a file as the disk tools of a system show it.
String fileSize(int bytes) {
  if (bytes < 1000) return counted(bytes, 'byte');
  final bool large = bytes >= 999500;
  final double size = bytes / (large ? 1000000 : 1000);
  return '${size.toStringAsFixed(size < 10 ? 1 : 0)} ${large ? 'MB' : 'KB'}';
}
