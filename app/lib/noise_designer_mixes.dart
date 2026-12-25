import 'atlas.dart' show Json;

Json _noise(String name, String style, {double zoom = 1, int seed = 1}) => <String, dynamic>{
  'name': name,
  'styleValue': <String, dynamic>{
    'style': style,
    if (zoom != 1) 'zoom': zoom,
    'seed': seed,
  },
};

/// Designs to begin with. Each one is a finished expression file.
final Map<String, Json> startingMixes = <String, Json>{
  'Hills with detail': <String, dynamic>{
    'expression': 'hills * (1 - 0.2) + rough * 0.2',
    'variables': <dynamic>[
      _noise('hills', 'SIMPLEX', zoom: 5),
      _noise('rough', 'PERLIN', zoom: .6, seed: 2),
    ],
  },
  'Ridges': <String, dynamic>{
    'expression': 'pow(1 - abs(range * 2 - 1), 1.6) * (0.5 - 0.5 * cos(pi * min(max((land - 0.25) / (0.75 - 0.25), 0), 1))) * 0.88 + (1 - abs(rock * 2 - 1)) * 0.12',
    'variables': <dynamic>[
      _noise('range', 'SIMPLEX', zoom: 5),
      _noise('land', 'SIMPLEX', zoom: 7, seed: 2),
      _noise('rock', 'SIMPLEX', zoom: 1.2, seed: 3),
    ],
  },
  'Islands': <String, dynamic>{
    'expression': '(0.5 - 0.5 * cos(pi * min(max((coast * (1 - 0.25) + bays * 0.25 - 0.45) / (0.7 - 0.45), 0), 1))) * (0.35 + hills * 0.6)',
    'variables': <dynamic>[
      _noise('coast', 'SIMPLEX', zoom: 6),
      _noise('bays', 'SIMPLEX', zoom: 1.6, seed: 2),
      _noise('hills', 'SIMPLEX', zoom: 2.5, seed: 3),
    ],
  },
  'Terraces': <String, dynamic>{
    'expression': 'floor(hills * 7) / 7 + (hills - floor(hills * 7) / 7) * 0.25',
    'variables': <dynamic>[_noise('hills', 'SIMPLEX', zoom: 5)],
  },
  'Warped veins': <String, dynamic>{
    'expression': 'veins(x + (shiftX - 0.5) * 140, y + (shiftZ - 0.5) * 140) * (0.25 + height * 0.7)',
    'variables': <dynamic>[
      _noise('shiftX', 'SIMPLEX', zoom: 2.5, seed: 2),
      _noise('shiftZ', 'SIMPLEX', zoom: 2.5, seed: 3),
      _noise('height', 'SIMPLEX', zoom: 6, seed: 4),
    ],
    'functions': <dynamic>[_noise('veins', 'VASCULAR', zoom: 4)],
  },
};
