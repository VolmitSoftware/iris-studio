part of 'gallery.dart';

const Map<Foundation, GalleryEntry> galleryEntries = <Foundation, GalleryEntry>{
  Foundation.blank: (
    edition: 'overworld',
    counts: '1 regions   ·   1 biomes   ·   1 generators   ·   0 models   ·   0 recipes',
    habitats: <(String, int)>[
    ],
    places: 2, x: 0, z: 0, floor: -64, height: 384, cut: null,
  ),
  Foundation.overworld: (
    edition: 'overworld',
    counts: '3 regions   ·   13 biomes   ·   6 generators   ·   25 models   ·   8 recipes',
    habitats: <(String, int)>[
      ('Golden orchards', 0x9bee61),
      ('Redwood foothills', 0x9cb0b9),
    ],
    places: 9, x: 0, z: -32, floor: -64, height: 384, cut: null,
  ),
  Foundation.desert: (
    edition: 'overworld',
    counts: '3 regions   ·   18 biomes   ·   6 generators   ·   17 models   ·   0 recipes',
    habitats: <(String, int)>[
      ('Oasis country', 0xd1cd44),
      ('Painted mesas', 0xce7141),
    ],
    places: 9, x: 0, z: 0, floor: -64, height: 384, cut: null,
  ),
  Foundation.frozen: (
    edition: 'overworld',
    counts: '3 regions   ·   18 biomes   ·   5 generators   ·   16 models   ·   32 recipes',
    habitats: <(String, int)>[
      ('Blue ice fields', 0x44c3d1),
      ('Winter pines', 0x6ea78f),
    ],
    places: 9, x: 0, z: 0, floor: -64, height: 384, cut: null,
  ),
  Foundation.volcanic: (
    edition: 'overworld',
    counts: '3 regions   ·   20 biomes   ·   10 generators   ·   34 models   ·   6 recipes',
    habitats: <(String, int)>[
      ('Cinder highlands', 0xd85836),
      ('Magnetic badlands', 0x7b9ec9),
    ],
    places: 9, x: 0, z: 64, floor: -64, height: 384, cut: null,
  ),
  Foundation.islands: (
    edition: 'overworld',
    counts: '4 regions   ·   31 biomes   ·   5 generators   ·   34 models   ·   13 recipes',
    habitats: <(String, int)>[
      ('Coral keys', 0x3ac8cb),
      ('Bamboo headwaters', 0x54ea2c),
      ('Willow floodplain', 0x69943c),
    ],
    places: 9, x: 0, z: 0, floor: -64, height: 384, cut: null,
  ),
  Foundation.standard: (
    edition: 'overworld',
    counts: '6 regions   ·   47 biomes   ·   7 generators   ·   62 models   ·   15 recipes',
    habitats: <(String, int)>[
      ('Golden orchards', 0x9bee61),
      ('Redwood foothills', 0x9cb0b9),
      ('Willow floodplain', 0x69943c),
      ('Alpine divide', 0x446600),
      ('Bamboo headwaters', 0x54ea2c),
    ],
    places: 9, x: 0, z: 0, floor: -64, height: 384, cut: null,
  ),
  Foundation.continental: (
    edition: 'overworld',
    counts: '5 regions   ·   39 biomes   ·   7 generators   ·   46 models   ·   5 recipes',
    habitats: <(String, int)>[
      ('Alpine divide', 0x446600),
      ('Redwood foothills', 0x9cb0b9),
      ('Painted mesas', 0xce7141),
      ('Willow floodplain', 0x69943c),
    ],
    places: 9, x: 0, z: 0, floor: -64, height: 384, cut: null,
  ),
  Foundation.skylands: (
    edition: 'overworld',
    counts: '3 regions   ·   12 biomes   ·   5 generators   ·   1 models   ·   13 recipes',
    habitats: <(String, int)>[
      ('Windcut spires', 0x8873c7),
      ('Bloomspire groves', 0xb26be8),
    ],
    places: 9, x: 0, z: 0, floor: -64, height: 384, cut: null,
  ),
  Foundation.cavernous: (
    edition: 'overworld',
    counts: '4 regions   ·   27 biomes   ·   13 generators   ·   26 models   ·   16 recipes',
    habitats: <(String, int)>[
      ('Giant mushroom beds', 0xf1c3ef),
      ('Amethyst terraces', 0xbd83de),
      ('Magnetic badlands', 0x7b9ec9),
    ],
    places: 9, x: 0, z: 0, floor: -64, height: 384, cut: 112,
  ),
  Foundation.tropical: (
    edition: 'overworld',
    counts: '5 regions   ·   39 biomes   ·   6 generators   ·   44 models   ·   16 recipes',
    habitats: <(String, int)>[
      ('Bamboo headwaters', 0x54ea2c),
      ('Coral keys', 0x3ac8cb),
      ('Cinder highlands', 0xd85836),
      ('Willow floodplain', 0x69943c),
    ],
    places: 9, x: 0, z: 64, floor: -64, height: 384, cut: null,
  ),
  Foundation.fantasy: (
    edition: 'overworld',
    counts: '5 regions   ·   30 biomes   ·   12 generators   ·   25 models   ·   29 recipes',
    habitats: <(String, int)>[
      ('Bloomspire groves', 0xb26be8),
      ('Windcut spires', 0x8873c7),
      ('Magnetic badlands', 0x7b9ec9),
      ('Amethyst terraces', 0xbd83de),
    ],
    places: 9, x: 64, z: 0, floor: -64, height: 384, cut: null,
  ),
  Foundation.underworld: (
    edition: 'underworld',
    counts: '5 regions   ·   37 biomes   ·   7 generators   ·   35 models   ·   64 recipes',
    habitats: <(String, int)>[
      ('Emberbark wastes', 0xd35a47),
      ('Soul glass barrens', 0x6a7e83),
      ('Warped canopy', 0x299a91),
      ('Basalt rift', 0x9b3a24),
    ],
    places: 9, x: 0, z: 0, floor: -64, height: 384, cut: 85,
  ),
};
