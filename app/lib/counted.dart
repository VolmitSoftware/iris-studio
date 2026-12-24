/// A number and what it counts.
String counted(int number, String one, [String? many]) => '$number ${number == 1 ? one : many ?? '${one}s'}';
