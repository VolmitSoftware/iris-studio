/// What went wrong, without the name of the error type.
String problemText(Object error) => switch (error) {
  StateError(:final String message) || FormatException(:final String message) => message,
  _ => '$error',
};
