import 'atlas.dart' show Json;

Json _noise(String name, String style, {double zoom = 1, int octaves = 1, int seed = 1}) => <String, dynamic>{
  'name': name,
  'styleValue': <String, dynamic>{
    'style': style,
    if (zoom != 1) 'zoom': zoom,
    if (octaves != 1) 'octaves': octaves,
    'seed': seed,
  },
};

/// Designs to begin with. Each one is a finished expression file.
final Map<String, Json> startingMixes = <String, Json>{
  'Hills with detail': <String, dynamic>{
    'expression': 'hills * (1 - 0.2) + rough * 0.2',
    'variables': <dynamic>[
      _noise('hills', 'SIMPLEX', zoom: 5),
      _noise('rough', 'SIMPLEX', zoom: 1.5, octaves: 3, seed: 2),
    ],
  },
  'Mountain ranges': <String, dynamic>{
    'expression': 'ranges(x + (bendX - 0.5) * 200, y + (bendZ - 0.5) * 200) * (1 - 0.25) + foothills * 0.25',
    'variables': <dynamic>[
      _noise('bendX', 'SIMPLEX', zoom: 4, seed: 2),
      _noise('bendZ', 'SIMPLEX', zoom: 4, seed: 3),
      _noise('foothills', 'ALPINE', zoom: 2.5, seed: 4),
    ],
    'functions': <dynamic>[_noise('ranges', 'RANGES', zoom: 4)],
  },
  'Mesas': <String, dynamic>{
    'expression': 'max(mesas * 0.95, slopes * 0.45)',
    'variables': <dynamic>[
      _noise('mesas', 'PLATEAU', zoom: 1.5),
      _noise('slopes', 'ERODED', zoom: 3, seed: 2),
    ],
  },
  'Canyons': <String, dynamic>{
    'expression': 'cut * (0.4 + terraces * 0.55)',
    'variables': <dynamic>[
      _noise('cut', 'RAVINE', zoom: 3.5),
      _noise('terraces', 'TERRACE', zoom: 4, seed: 2),
    ],
  },
  'Islands': <String, dynamic>{
    'expression': '(0.5 - 0.5 * cos(pi * min(max((coast - 0.45) / (0.65 - 0.45), 0), 1))) * (0.3 + peaks * 0.65)',
    'variables': <dynamic>[
      _noise('coast', 'SIMPLEX', zoom: 6, octaves: 3),
      _noise('peaks', 'ALPINE', zoom: 4, seed: 2),
    ],
  },
  'Karst towers': <String, dynamic>{
    'expression': 'plain * 0.25 + towers * 0.7',
    'variables': <dynamic>[
      _noise('plain', 'ERODED', zoom: 4),
      _noise('towers', 'KARST', zoom: 4, seed: 2),
    ],
  },
};
