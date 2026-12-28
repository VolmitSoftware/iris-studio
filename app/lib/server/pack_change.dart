import 'dart:convert';
import 'dart:math';

import 'error_copy.dart';

/// Files to replace on a server in one step. It keeps its id, so that asking
/// for it again after a break applies nothing twice.
class PackChange {
  PackChange({
    required this.pack,
    required this.revision,
    required this.expected,
    required this.files,
    String? id,
  }) : id = id ?? _newId();

  final String id, pack;

  /// The state of the pack that the change is for, and the one it leads to.
  final String revision, expected;

  /// The new content of each file by its hash. A null deletes the file.
  final Map<String, String?> files;

  static String _newId() {
    final Random random = Random.secure();
    return base64Url
        .encode(List<int>.generate(18, (int _) => random.nextInt(256)))
        .replaceAll('=', '');
  }

  Map<String, Object?> toJson() => <String, Object?>{
    'id': id,
    'pack': pack,
    'revision': revision,
    'expected': expected,
    'files': files,
  };

  static PackChange? read(Object? json) {
    if (json case {
      'id': final String id,
      'pack': final String pack,
      'revision': final String revision,
      'expected': final String expected,
      'files': final Map<String, Object?> files,
    }) {
      return PackChange(
        id: id,
        pack: pack,
        revision: revision,
        expected: expected,
        files: <String, String?>{
          for (final MapEntry<String, Object?> file in files.entries)
            file.key: file.value as String?,
        },
      );
    }
    return null;
  }
}

enum ChangeState {
  waiting('Waiting'),
  checking('Checking'),
  writing('Writing'),
  reloading('Reloading'),
  done('Applied'),
  refused('Refused');

  const ChangeState(this.word);
  final String word;
}

/// How a change on the server stands.
class ChangeStatus {
  const ChangeStatus(
    this.state, {
    this.revision,
    this.backup,
    this.hotload,
    this.problem,
    this.error = const <String, Object?>{},
  });

  final ChangeState state;

  /// The state of the pack once it is done.
  final String? revision;

  /// The folder of the pack as it was before.
  final String? backup;

  /// Why studio worlds on the pack did not take the files over. Empty when
  /// they did, null when none is open.
  final List<String>? hotload;

  /// Why it was refused, with the whole [error] object.
  final ErrorCopy? problem;
  final Map<String, Object?> error;

  bool get over => state == ChangeState.done || state == ChangeState.refused;

  /// The names in one of the lists of [error]: `files`, `problems`, `missing`.
  List<String> named(String list) => _texts(error[list]) ?? const <String>[];

  static List<String>? _texts(Object? json) => json is List<Object?>
      ? <String>[
          for (final Object? text in json)
            if (text is String) text,
        ]
      : null;

  factory ChangeStatus.read(Map<String, Object?> json) {
    final ChangeState? state = ChangeState.values.asNameMap()[json['state']];
    if (state == null) {
      throw const FormatException('Iris sent an unreadable answer.');
    }
    final Object? error = json['error'];
    final Object? revision = json['revision'];
    final Object? backup = json['backup'];
    final Map<String, Object?> details = error is Map<String, Object?>
        ? error
        : const <String, Object?>{};
    final Object? code = details['code'];
    return ChangeStatus(
      state,
      revision: revision is String ? revision : null,
      backup: backup is String ? backup : null,
      hotload: _texts(json['hotload']),
      error: details,
      problem: state == ChangeState.refused
          ? serverCopy(code is String ? code : null, error: details)
          : null,
    );
  }
}
