/// A pack on a server, as `GET /v1/packs` and the event stream name it.
class ServerPack {
  const ServerPack(
    this.pack, {
    this.active = false,
    this.studio = false,
    this.validated,
    this.errors = 0,
    this.warnings = 0,
  });

  final String pack;

  /// A running world uses it.
  final bool active;

  /// A studio world has it open.
  final bool studio;

  /// When the server last checked it, null when it never did.
  final DateTime? validated;
  final int errors, warnings;

  static ServerPack? read(Object? json) {
    if (json is! Map<String, Object?> || json['pack'] is! String) return null;
    final Object? validated = json['validated'];
    return ServerPack(
      json['pack']! as String,
      active: json['active'] == true,
      studio: json['studio'] == true,
      validated: validated is num
          ? DateTime.fromMillisecondsSinceEpoch(validated.toInt())
          : null,
      errors: _count(json['errors']),
      warnings: _count(json['warnings']),
    );
  }

  /// The packs of a `packs` list, null when [json] has none.
  static List<ServerPack>? list(Object? json) => json is List<Object?>
      ? <ServerPack>[for (final Object? entry in json) ?read(entry)]
      : null;
}

int _count(Object? json) => json is num ? json.toInt() : 0;

/// What the server does at the moment.
class ServerMonitor {
  const ServerMonitor({required this.busy, required this.studio, this.pregen});

  /// Something else works on the packs of the server.
  final bool busy;
  final bool studio;
  final PregenStatus? pregen;

  static ServerMonitor? read(Object? json) => json is Map<String, Object?>
      ? ServerMonitor(
          busy: json['busy'] == true,
          studio: json['studio'] == true,
          pregen: PregenStatus.read(json['pregen']),
        )
      : null;

  ServerMonitor withPregen(PregenStatus? pregen) =>
      ServerMonitor(busy: busy, studio: studio, pregen: pregen);
}

enum PregenAction { pause, resume, cancel }

class PregenStatus {
  const PregenStatus({
    required this.generated,
    required this.total,
    required this.pending,
    required this.failed,
    required this.eta,
    required this.rate,
    required this.paused,
    required this.stopping,
    this.watch,
    this.elapsed = 0,
    this.rate30,
    this.rate60,
    this.overallRate,
    this.job,
    this.world,
  });

  final int generated, total, pending, failed;

  /// Milliseconds to go.
  final int eta;

  /// Chunks per second.
  final double rate;
  final double? rate30, rate60, overallRate;
  final int elapsed;
  final String? watch;
  final bool paused, stopping;

  /// Both only for a pairing that controls pregeneration.
  final String? job, world;

  static PregenStatus? read(Object? json) {
    if (json is! Map<String, Object?>) return null;
    double? speed(String key) {
      final value = json[key];
      return value is num && value.isFinite && value >= 0
          ? value.toDouble()
          : null;
    }

    final Object? watch = json['watch'];
    final Object? job = json['job'];
    final Object? world = json['world'];
    return PregenStatus(
      generated: _count(json['generated']),
      total: _count(json['total']),
      pending: _count(json['pending']),
      failed: _count(json['failed']),
      eta: _count(json['eta']),
      rate: speed('rate') ?? 0,
      rate30: speed('rate30'),
      rate60: speed('rate60'),
      overallRate: speed('overallRate'),
      elapsed: _count(json['elapsed']),
      watch: watch is String ? watch : null,
      paused: json['paused'] == true,
      stopping: json['stopping'] == true,
      job: job is String ? job : null,
      world: world is String ? world : null,
    );
  }

  double get fraction => total <= 0 ? 0 : (generated / total).clamp(0, 1);
}
