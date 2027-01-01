import 'dart:convert';
import 'dart:io';

import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:iris_studio/atlas.dart' show Json;
import 'package:test/test.dart';

import 'iris_literals.dart';
import 'iris_owners.dart';

/// What a source may write by hand: the file, the properties and the reason.
const List<(String, Set<String>, String)>
allowed = <(String, Set<String>, String)>[
  (
    'app/block_models',
    <String>{'x', 'y', 'z', 'rotation'},
    'the block models of Minecraft',
  ),
  ('app/block_joins', <String>{'facing', 'shape', 'layers'}, 'the states of a block'),
  ('app/entity_models', <String>{'rotation', 'facing'}, 'the entity models of Minecraft'),
  ('app/item_models', <String>{'rotation', 'scale'}, 'the item models of Minecraft'),
  (
    'app/preview_tools',
    <String>{'x', 'y', 'z', 'size'},
    'a request to the preview',
  ),
  (
    'app/world_spot',
    <String>{
      'mapTileTypes without BIOME_LAND BIOME_SEA REGION_PREVIEW HEIGHT RIVER OBJECT_LOAD DECORATOR_LOAD LAYER_LOAD',
    },
    'what a clicked place is made of',
  ),
  (
    'desktop/mcp_workspace',
    <String>{'x', 'y', 'z', 'seed', 'scale', 'pitch', 'layer', 'span'},
    'a request to a tool',
  ),
  ('app/preview', <String>{'fallback'}, 'a switch of the drawing'),
  ('app/fields', <String>{'fallback'}, 'an empty text field'),
  ('app/placement_editor', <String>{'objects'}, 'the number of rows so far'),
  (
    'app/image_editor',
    <String>{'fallbackTarget'},
    'the text of an empty field',
  ),
  ('app/population_editor', <String>{'type'}, 'the text of an empty field'),
  ('app/water_editor', <String>{'fluid'}, 'the text of an empty field'),
  ('app/water', <String>{'level'}, 'the level state of a Minecraft water block'),
  ('app/water', <String>{'bed'}, 'a block for a palette that is unset'),
  ('app/schema', <String>{'minLength'}, 'a keyword of JSON Schema'),
  // Iris has null here and exports no meaning for it.
  ('app/layout_sketches', <String>{'fluid'}, 'null in Iris'),
  // The name that the renderer registers for the default block.
  (
    'app/live_region',
    <String>{'rockPalette', 'fluidPalette'},
    'see the default blocks below',
  ),
  (
    'app/water',
    <String>{'rockPalette', 'palette', 'shore'},
    'a palette without a usable block',
  ),
  (
    'app/water_settings',
    <String>{'radius', 'depth', 'length'},
    'Iris exports no limits for a pair',
  ),
  // Behaviour for some of the values. A new one has to be looked at here.
  (
    'app/unused_files',
    <String>{'resourceTypes without caves dimensions doors image-maps images procedural'},
    'the folders that Iris reads by the names in settings',
  ),
  (
    'app/image_map',
    <String>{
      'IrisImageMapType without RGB_HEIGHT COLOR_MAP ALPHA_MASK',
      'IrisImageMapType without GRAYSCALE_HEIGHT BINARY_MASK GRAYSCALE_MASK ALPHA_MASK',
      'IrisImageMapType without GRAYSCALE_HEIGHT BINARY_MASK GRAYSCALE_MASK',
    },
    'what a PNG layout can hold',
  ),
  (
    'app/image_map',
    <String>{
      'IrisImageMapApplication without TERRAIN_HEIGHT MASK CUSTOM',
      'IrisImageMapApplication without TERRAIN_HEIGHT BIOME REGION SURFACE_BLOCK',
    },
    'the maps that name a resource, and the ones without a target',
  ),
  ('app/water_config', <String>{'IrisDecorationPart without NONE CEILING WALL'}, 'the parts that touch water'),
  (
    'app/resource_facts',
    <String>{'resourceTypes without blocks expressions image-maps images markers'},
    'the files that a world cannot do without',
  ),
  (
    'app/noise_designer_kinds',
    <String>{'expressionFunctions without abs atan2 if max min pow sigmoid'},
    'the functions of one value',
  ),
  (
    'app/building_templates',
    <String>{
      'BuildingFootprint without T U COURTYARD OCTAGON ROUND',
      'BuildingFootprint, DungeonRoomShape without RECTANGLE L T U COURTYARD',
      'BuildingFootprint without U COURTYARD OCTAGON ROUND',
    },
    'the footprints of a template',
  ),
  (
    'app/generation_templates',
    <String>{'BuildingFrame without NONE COURSES QUOINS PILASTERS BUTTRESSES'},
    'the two timber frames chosen for a manor wing',
  ),
  (
    'app/storybook_templates',
    <String>{'BuildingFootprint, DungeonRoomShape without L T U COURTYARD ROUND', 'BuildingFrame without NONE COURSES QUOINS PILASTERS BUTTRESSES'},
    'the footprints and frames of a template',
  ),
  ('app/growth_spires', <String>{'RoofShape no case for GABLE HIP GAMBREL MANSARD SHED FLAT DOME'}, 'the roofs that are round'),
  ('app/growth_furniture', <String>{'BlockForm no case for FULL STAIRS SLAB'}, 'the forms that end like their name'),
  ('app/snippet_samples', <String>{"role 'furniture'"}, 'the role that Iris gives furniture without one'),
  ('app/mod_link', <String>{'version'}, 'the archive of a mod'),
  ('app/recipes', <String>{'min', 'max'}, 'a range that has both ends'),
  ('app/mod_blocks', <String>{'type'}, 'the features of Minecraft'),
  ('app/mod_files', <String>{'version'}, 'the archive of a mod'),
  ('app/mod_land', <String>{'temperature', 'type'}, 'the features of Minecraft'),
  ('app/mod_placement', <String>{'IrisJigsawHeightmap without SOURCE NONE OCEAN_FLOOR_WG OCEAN_FLOOR', 'IrisJigsawHeightmap without SOURCE NONE WORLD_SURFACE_WG WORLD_SURFACE MOTION_BLOCKING MOTION_BLOCKING_NO_LEAVES', 'y'}, 'the features of Minecraft'),
  ('app/mod_server', <String>{'version'}, 'an answer of Iris'),
  ('app/mod_shape_blocks', <String>{'facing'}, 'the features of Minecraft'),
  ('app/mod_shape_parts', <String>{'x', 'z'}, 'the features of Minecraft'),
  ('app/mod_shape_rules', <String>{'IrisJigsawHeightmap no case for SOURCE NONE', 'facing'}, 'the features of Minecraft'),
  ('app/mod_shape_run', <String>{'x', 'y', 'z'}, 'the features of Minecraft'),
  ('app/mod_split', <String>{'type'}, 'the features of Minecraft'),
  ('app/mod_structure_doors', <String>{'DoorSide, LeanSide without UP DOWN'}, 'the structures of Minecraft'),
  ('app/mod_structure_rules', <String>{'probability'}, 'the structures of Minecraft'),
  ('app/mod_trace', <String>{'loot'}, 'whether an owner needs a setting'),
  ('app/mod_tree_extras', <String>{'x', 'y', 'z'}, 'the features of Minecraft'),
  ('app/tile_upgrade', <String>{'value'}, 'the data of a block entity'),
  ('app/mod_climate_density', <String>{'value'}, 'the functions of a dimension of Minecraft'),
  ('app/mod_climate_end', <String>{'weight'}, 'the biomes of a dimension of Minecraft'),
  ('app/mod_climate_layout', <String>{'min', 'max', 'weight'}, 'the biomes of a dimension of Minecraft'),
  ('app/mod_climate_share', <String>{'temperature', 'erosion', 'depth'}, 'the functions of a dimension of Minecraft'),
];

/// The keys and values that are not of a pack: the file, the names and what they belong to. A * stands for all.
const List<(String, Set<String>, String)> strangers = <(String, Set<String>, String)>[
  ('app/schema', <String>{'*'}, 'the words of a JSON schema'),
  ('app/object_graph', <String>{'properties'}, 'the words of a JSON schema'),
  ('app/structure_layouts', <String>{'properties'}, 'the words of a JSON schema'),
  ('app/setting_options', <String>{'*'}, 'the words of a JSON schema'),
  ('app/schema_export', <String>{'*'}, 'the words of a JSON schema and of an editor'),
  ('app/fields', <String>{'minimum', 'maximum'}, 'the words of a JSON schema'),
  ('app/inspector', <String>{'minimum', 'maximum'}, 'the words of a JSON schema'),
  ('app/noise_atlas_picture', <String>{'minimum', 'maximum'}, 'the words of a JSON schema'),
  ('app/noise_designer_controls', <String>{'properties', 'default', 'minimum', 'maximum'}, 'the words of a JSON schema'),
  ('app/templates', <String>{'minimum', 'maximum'}, 'the words of a JSON schema'),
  ('app/navigation', <String>{'properties', 'items'}, 'the words of a JSON schema'),
  ('app/recipes', <String>{'minimum', 'maximum'}, 'the words of a JSON schema'),
  ('app/property', <String>{'properties', 'sources', 'values', 'required', 'default', 'enum', 'minimum', 'maximum', 'minItems', 'maxItems'}, 'the words of a JSON schema'),
  ('app/resource_facts', <String>{'properties', 'enum', 'minimum', 'maximum'}, 'the words of a JSON schema'),
  ('app/resource_facts', <String>{'irishydrologydelta', 'irisloot', 'irisobjectplacement'}, 'the classes that a schema names'),
  ('app/setting_form', <String>{'properties', 'additionalProperties', 'default', 'minimum', 'maximum', 'minItems', 'maxItems'}, 'the words of a JSON schema'),
  ('app/setting_guide', <String>{'enum', 'const', 'minimum', 'maximum'}, 'the words of a JSON schema'),
  ('app/setting_values', <String>{'enum', 'default'}, 'the words of a JSON schema'),
  ('app/template_editor', <String>{'enum'}, 'the words of a JSON schema'),
  ('app/block_models', <String>{'*'}, 'the block models of Minecraft'),
  ('app/entity_models', <String>{'*'}, 'the block models of Minecraft'),
  ('app/item_models', <String>{'*'}, 'the item models of Minecraft'),
  ('app/entity_textures', <String>{'*'}, 'the kinds of a block'),
  ('app/live_region', <String>{'axis', 'yaw'}, 'the states of a block'),
  ('app/block_joins', <String>{'half'}, 'the states of a block'),
  ('app/water', <String>{'age', 'half'}, 'the states of a block'),
  ('app/cave_growth', <String>{'half', 'down'}, 'the states of a block'),
  ('app/materials', <String>{'podzol', 'dirt', 'andesite', 'stone', 'clay', 'gravel', 'calcite', 'diorite', 'tuff', 'sand', 'sandstone', 'basalt', 'blackstone', 'deepslate'}, 'the blocks of a palette'),
  ('app/materials', <String>{'east', 'west', 'left'}, 'the states of a block'),
  ('app/growth_decorations', <String>{'berries', 'axis'}, 'the states of a block'),
  ('app/growth_furniture', <String>{'half', 'hanging', 'axis'}, 'the states of a block'),
  ('app/leaf_fix', <String>{'distance', 'persistent', 'axis'}, 'the states of a block'),
  ('app/building_templates', <String>{'foundation', 'frame', 'chimney'}, 'the roles of a building'),
  ('app/generation_templates', <String>{'wood', 'leaves', 'foundation', 'frame', 'window', 'flowers'}, 'material role names in the samples'),
  ('app/recipe_viewport', <String>{'default', 'minimum', 'maximum'}, 'the words of a JSON schema'),
  ('app/storybook_templates', <String>{'foundation', 'frame', 'chimney', 'spot', 'gill'}, 'the roles of a building'),
  ('app/snippet_samples', <String>{'grass', 'dirt'}, 'the roles of the ground in a sample'),
  ('app/region', <String>{'air'}, 'a block'),
  ('app/tile_entity', <String>{'UUID'}, 'the data of a block entity'),
  ('app/object_build', <String>{'*'}, 'a build of another program'),
  ('app/connection_session', <String>{'*'}, 'a message of a server'),
  ('app/direct_transport', <String>{'*'}, 'a message of a server'),
  ('app/error_copy', <String>{'*'}, 'a message of a server'),
  ('app/handshake', <String>{'*'}, 'a message of a server'),
  ('app/pack_change', <String>{'*'}, 'a message of a server'),
  ('app/pack_transfer', <String>{'*'}, 'a message of a server'),
  ('app/pair_server', <String>{'*'}, 'a message of a server'),
  ('app/pairing', <String>{'*'}, 'a message of a server'),
  ('app/relay_transport', <String>{'*'}, 'a message of a server'),
  ('app/server_connection', <String>{'*'}, 'a message of a server'),
  ('app/server_draft', <String>{'*'}, 'a message of a server'),
  ('app/server_files', <String>{'*'}, 'a message of a server'),
  ('app/server_follow', <String>{'*'}, 'a message of a server'),
  ('app/server_hub', <String>{'*'}, 'a message of a server'),
  ('app/server_profiles', <String>{'*'}, 'a message of a server'),
  ('app/server_state', <String>{'*'}, 'a message of a server'),
  ('app/transport', <String>{'*'}, 'a message of a server'),
  ('app/server_rows', <String>{'iris'}, 'a message of a server'),
  ('app/server_catalog', <String>{'sha', 'document', 'registries'}, 'what Studio saves for itself'),
  ('app/distribution', <String>{'errors', 'warnings', 'limits'}, 'an answer of Iris'),
  ('app/export_editor', <String>{'*'}, 'an answer of Iris'),
  ('app/export_limits', <String>{'*'}, 'an answer of Iris'),
  ('app/host', <String>{'*'}, 'an answer of Iris'),
  ('app/iris_data', <String>{'*'}, 'an answer of Iris'),
  ('app/speed_run', <String>{'*'}, 'an answer of Iris'),
  ('app/structure_replay', <String>{'model', 'models', 'drawn', 'floors', 'voxels', 'minX', 'minZ', 'maxX', 'maxZ', 'north', 'replay', 'transforms', 'bounds', 'outcome', 'refusals', 'placed'}, 'a step of a replay'),
  ('app/live_region', <String>{'bounds', 'limits', 'pivot'}, 'what the renderer draws'),
  ('app/agent_panel', <String>{'*'}, 'a request to a tool'),
  ('app/preview_inputs', <String>{'*'}, 'a request to a tool'),
  ('app/preview_link', <String>{'*'}, 'a request to a tool'),
  ('app/preview_map', <String>{'*'}, 'a request to a tool'),
  ('app/preview_tools', <String>{'*'}, 'a request to a tool'),
  ('desktop/mcp_edit', <String>{'*'}, 'a request to a tool'),
  ('desktop/mcp_port', <String>{'*'}, 'a request to a tool'),
  ('desktop/mcp_workspace', <String>{'*'}, 'a request to a tool'),
  ('desktop/preview_share', <String>{'*'}, 'a request to a tool'),
  ('app/mesh_server', <String>{'*'}, 'a message to a worker or a view'),
  ('app/object_jobs', <String>{'*'}, 'a message to a worker or a view'),
  ('app/sketch_codec', <String>{'*'}, 'a message to a worker or a view'),
  ('app/sketch_server', <String>{'*'}, 'a message to a worker or a view'),
  ('app/sketch_thread', <String>{'*'}, 'a message to a worker or a view'),
  ('desktop/pane_window', <String>{'title'}, 'a message to a worker or a view'),
  ('app/file_record', <String>{'*'}, 'what Studio saves for itself'),
  ('app/noise_designer_state', <String>{'loose'}, 'what Studio saves for itself'),
  ('app/resume', <String>{'*'}, 'what Studio saves for itself'),
  ('app/revisions', <String>{'*'}, 'what Studio saves for itself'),
  ('desktop/draft_folder', <String>{'*'}, 'what Studio saves for itself'),
  ('desktop/engine', <String>{'*'}, 'what Studio saves for itself'),
  ('desktop/pack_folder', <String>{'*'}, 'what Studio saves for itself'),
  ('app/landscapes', <String>{'*'}, 'the app data'),
  ('app/end_islands', <String>{'cell', 'middle', 'corners'}, 'the app data'),
  ('app/mojang_assets', <String>{'*'}, 'the app data'),
  ('app/studio_icons', <String>{'*'}, 'the app data'),
  ('web/archive_streams', <String>{'*'}, 'the app data'),
  ('app/templates', <String>{'format', 'root', 'pack', 'parameters'}, 'the header of a template'),
  ('app/template_editor', <String>{'collection', 'root', 'favorite', 'preview'}, 'the header of a template'),
  ('app/expression', <String>{'n', 'u', 'm', 'k'}, 'the letters of a number'),
  ('app/chrome', <String>{'tree', 'plant', 'castle', 'creature', 'spawn', 'shared', 'mod'}, 'the icon of a kind'),
  ('app/chrome', <String>{'checks', 'speed', 'connection', 'changes', 'monitor', 'agent', 'overview', 'history', 'folder', 'export'}, 'the icon of a page'),
  ('app/noise_designer_edit', <String>{'fit'}, 'a node of the noise canvas'),
  ('app/creation', <String>{'starter', 'landmark'}, 'a name in a new pack'),
  ('app/layout_templates', <String>{'stone', 'altar', 'post', 'cottage', 'tower', 'well', 'lamp'}, 'a name in a new pack'),
  ('web/choice_box', <String>{'*'}, 'the page'),
  ('web/drag_rows', <String>{'cursor', 'pointerdown'}, 'the page'),
  ('web/noise_module', <String>{'wasm'}, 'a message to a worker or a view'),
  ('web/worker_sketches', <String>{'wasm'}, 'a message to a worker or a view'),
  ('web/key_focus', <String>{'*'}, 'the page'),
  ('web/noise_sheet', <String>{'*'}, 'the page'),
  ('web/region_gl', <String>{'*'}, 'the shaders'),
  ('web/region_scene', <String>{'*'}, 'the shaders'),
  ('web/still', <String>{'*'}, 'the page'),
  ('web/surface', <String>{'*'}, 'the page'),
  ('*', <String>{'ARROW', 'ARROWUP', 'ARROWDOWN', 'ARROWLEFT', 'ARROWRIGHT', 'ESCAPE', 'SPACE', 'SHIFT', 'BLUR', 'DELETE', 'BACKSPACE', 'MOUSEBACK', 'MOUSEFORWARD'}, 'the keys'),
  ('*', <String>{'GET', 'POST', 'OPTIONS', 'DIRECT'}, 'a request'),
  ('*', <String>{'PICKS', 'BOTH', 'CONTINENT'}, 'the maps that only Studio draws'),
  ('app/image_map', <String>{'RGB', 'RGBA'}, 'the colours of a PNG'),
  ('desktop/code_editors', <String>{'LOCALAPPDATA', 'PATH', 'HOME'}, 'the environment of a program'),
  ('app/compare', <String>{'IOB'}, 'the kind of a file'),
  ('app/distribution', <String>{'PACK'}, 'the kind of a file'),
  ('app/preview', <String>{'IRISDUMP'}, 'the kind of a file'),
  ('*', <String>{'IRIS_STUDIO_CHECK', 'IRIS_STUDIO_ENGINE', 'IRIS_STUDIO_TRACE'}, 'the environment'),
  ('desktop/iris_worlds', <String>{'STUDIO_STARTED', 'STUDIO_LOADED', 'STUDIO_PROGRESS', 'STUDIO_PART', 'STUDIO_READY', 'STUDIO_UNCHANGED', 'STUDIO_STOPPED', 'STUDIO_FAILED'}, 'a message of the engine'),
  ('app/mod_art', <String>{'multipart'}, 'the block models of Minecraft'),
  ('app/mod_codec', <String>{'*'}, 'a message to a worker or a view'),
  ('app/mod_kept_land', <String>{'*'}, 'what Studio saves for itself'),
  ('app/mod_link', <String>{'*'}, 'an answer of Iris'),
  ('app/mod_read', <String>{'*'}, 'a message to a worker or a view'),
  ('app/mod_shelf', <String>{'*'}, 'what Studio saves for itself'),
  ('app/mod_work', <String>{'*'}, 'a message to a worker or a view'),
  ('app/setting_values', <String>{'item'}, 'a kind of id'),
  ('app/block_upgrade', <String>{'active'}, 'the states of a block'),
  ('app/land_files', <String>{'*'}, 'the features of Minecraft'),
  ('app/mod_biomes', <String>{'badlands', 'beach', 'cave', 'desert', 'downfall', 'forest', 'jungle', 'mountain', 'mushroom', 'ocean', 'plains', 'savanna', 'snowy', 'swamp', 'taiga'}, 'the words in the name of a biome'),
  ('app/mod_blocks', <String>{'feature', 'properties'}, 'the features of Minecraft'),
  ('app/mod_columns', <String>{'age', 'direction', 'leaves', 'provider', 'stage'}, 'the features of Minecraft'),
  ('app/mod_files', <String>{'*'}, 'the archive of a mod'),
  ('app/land_packs', <String>{'*'}, 'the header of a datapack'),
  ('app/mod_jar', <String>{'multipart'}, 'the archive of a mod'),
  ('app/mod_land', <String>{'*'}, 'the features of Minecraft'),
  ('app/mod_natural', <String>{'predicate', 'predicates', 'tag'}, 'the features of Minecraft'),
  ('app/mod_ores', <String>{'predicates', 'replacements', 'rule', 'state', 'tag', 'target', 'targets'}, 'the features of Minecraft'),
  ('app/mod_placement', <String>{'placements', 'predicate', 'predicates', 'state', 'tag'}, 'the features of Minecraft'),
  ('app/mod_plants', <String>{'feature', 'placement', 'plateau', 'tries'}, 'the features of Minecraft'),
  ('app/mod_server', <String>{'*'}, 'an answer of Iris'),
  ('app/mod_shape_bake', <String>{'down', 'lower', 'templates'}, 'the features of Minecraft'),
  ('app/mod_shape_blocks', <String>{'*'}, 'the features of Minecraft'),
  ('app/mod_shape_bodies', <String>{'*'}, 'the features of Minecraft'),
  ('app/mod_shape_caves', <String>{'*'}, 'the features of Minecraft'),
  ('app/mod_shape_columns', <String>{'*'}, 'the features of Minecraft'),
  ('app/mod_shape_coral', <String>{'feature'}, 'the features of Minecraft'),
  ('app/mod_shape_features', <String>{'crevasse'}, 'the features of Minecraft'),
  ('app/mod_shape_ice', <String>{'*'}, 'the features of Minecraft'),
  ('app/mod_shape_ore', <String>{'ore', 'state', 'target', 'targets'}, 'the features of Minecraft'),
  ('app/mod_shape_parts', <String>{'*'}, 'the features of Minecraft'),
  ('app/mod_shape_random', <String>{'firstOctave', 'normalize'}, 'the features of Minecraft'),
  ('app/mod_shape_rules', <String>{'*'}, 'the features of Minecraft'),
  ('app/mod_shape_run', <String>{'*'}, 'the features of Minecraft'),
  ('app/mod_shape_templates', <String>{'*'}, 'the features of Minecraft'),
  ('app/mod_split', <String>{'*'}, 'the features of Minecraft'),
  ('app/mod_spots', <String>{'predicate', 'state'}, 'the features of Minecraft'),
  ('app/mod_structure_creatures', <String>{'chest', 'components', 'equipment', 'feet', 'legs', 'mainhand', 'offhand', 'profession', 'rgb', 'text'}, 'the structures of Minecraft'),
  ('app/mod_structure_pools', <String>{'*'}, 'the structures of Minecraft'),
  ('app/mod_structure_rules', <String>{'*'}, 'the structures of Minecraft'),
  ('app/mod_structure_spot', <String>{'distance', 'frequency', 'placement', 'step'}, 'the structures of Minecraft'),
  ('app/mod_structure_template', <String>{'*'}, 'the structures of Minecraft'),
  ('app/mod_tree_bake', <String>{'bees'}, 'the features of Minecraft'),
  ('app/mod_tree_extras', <String>{'*'}, 'the features of Minecraft'),
  ('app/mod_tree_growth', <String>{'*'}, 'the features of Minecraft'),
  ('app/mod_tree_kinds', <String>{'*'}, 'the features of Minecraft'),
  ('app/mod_tree_recipe', <String>{'distance', 'tries'}, 'the features of Minecraft'),
  ('app/mod_tree_trims', <String>{'directions', 'provider', 'tries'}, 'the features of Minecraft'),
  ('app/mod_tree_world', <String>{'*'}, 'the features of Minecraft'),
  ('app/mod_trees', <String>{'predicate'}, 'the features of Minecraft'),
  ('app/mod_types', <String>{'vines'}, 'the features of Minecraft'),
  ('app/mod_values', <String>{'*'}, 'the features of Minecraft'),
  ('app/mod_veins', <String>{'amplitudes', 'firstOctave', 'state', 'target', 'targets'}, 'the features of Minecraft'),
  ('app/tile_upgrade', <String>{'*'}, 'the data of a block entity'),
  ('app/vanilla_land', <String>{'features', 'resource'}, 'the features of Minecraft'),
  ('app/mod_captured', <String>{'*'}, 'an answer of Iris'),
  ('app/mod_climate', <String>{'usual'}, 'what Studio saves for itself'),
  ('app/mod_climate_density', <String>{'*'}, 'the functions of a dimension of Minecraft'),
  ('app/mod_climate_end', <String>{'*'}, 'the biomes of a dimension of Minecraft'),
  ('app/mod_climate_layout', <String>{'*'}, 'the biomes of a dimension of Minecraft'),
  ('app/mod_climate_share', <String>{'argument'}, 'the creatures of a biome of Minecraft'),
  ('app/mod_ground', <String>{'feature'}, 'the features of Minecraft'),
  ('app/mod_ground_land', <String>{'more'}, 'the biomes of a dimension of Minecraft'),
  ('app/mod_ground_layers', <String>{'roll'}, 'a name in a formula'),
  ('app/mod_ground_noise', <String>{'firstOctave', 'amplitudes', 'normalize'}, 'the noises of Minecraft'),
  ('app/mod_ground_rules', <String>{'sequence', 'conditions'}, 'the ground rules of Minecraft'),
];

/// The objects that can be of more classes than the constants beside them say.
const List<(String, Set<String>, String)> mixed = <(String, Set<String>, String)>[
  ('app/water_sketch', <String>{'section'}, 'a river or a pond'),
  ('app/noise_designer', <String>{'data'}, 'a variable or a function'),
  ('app/landscapes', <String>{'entry.value', '_editions[\'end\']'}, 'the app data'),
  ('app/mod_structure_spot', <String>{'placement'}, 'the placement of Minecraft'),
  ('desktop/mcp_edit', <String>{'value'}, 'a request to a tool'),
];

void main() {
  final Json defaults = jsonDecode(
    File('../build/iris/defaults.json').readAsStringSync(),
  ) as Json;
  final Json options =
      jsonDecode(File('../build/iris/options.json').readAsStringSync()) as Json;
  final Json schemas =
      jsonDecode(File('../build/iris/schemas.json').readAsStringSync()) as Json;
  final IrisFacts facts = IrisFacts.read(
    defaults,
    options,
    schemas,
    File('lib/iris_values.dart').readAsStringSync(),
  );

  final Map<String, String> sources = <String, String>{
    for (final (String name, String folder) in const <(String, String)>[
      ('app', 'lib'),
      ('web', '../web/web'),
      ('desktop', '../desktop/lib'),
    ])
      for (final File file in Directory(folder).listSync(recursive: true).whereType<File>())
        if (file.path.endsWith('.dart') && !RegExp(r'iris_(values|options|release|engine|tiles)\.dart$').hasMatch(file.path))
          '$name/${file.uri.pathSegments.last.replaceFirst('.dart', '')}': file.readAsStringSync(),
  };
  final Fallbacks fallbacks = Fallbacks();
  for (final String source in sources.values) {
    fallbacks.read(parseString(content: source).unit);
  }
  final List<LiteralScan> scans = <LiteralScan>[
    for (final MapEntry<String, String> source in sources.entries)
      LiteralScan.source(source.value, source.key, facts, fallbacks),
  ];

  /// Every finding has to be [excused], and every excuse has to be needed.
  void check(Iterable<Finding> found, List<(String, Set<String>, String)> excused, String Function(Finding) text) {
    final Set<(String, String)> used = <(String, String)>{};
    final List<String> problems = <String>[];
    for (final Finding item in found) {
      final Iterable<(String, String)> excuses = <(String, String)>[
        for (final (String file, Set<String> names, _) in excused)
          if (file == item.file || file == '*')
            for (final String name in names)
              if (name == '*' || name == item.property || name == '${item.property} ${item.literal}') (file, name),
      ];
      used.addAll(excuses);
      if (excuses.isEmpty) problems.add('${item.file}.dart:${item.line}  ${text(item)}');
    }
    expect(problems, isEmpty, reason: problems.join('\n'));
    expect(
      <(String, String)>[
        for (final (String file, Set<String> names, _) in excused)
          for (final String name in names)
            if (!used.contains((file, name))) (file, name),
      ],
      isEmpty,
      reason: 'an exception that no source needs',
    );
  }

  test('Studio takes the defaults, limits and lists of Iris from its data', () {
    check(
      scans.expand((LiteralScan scan) => scan.found),
      allowed,
      (Finding item) => '${item.property} ${item.literal}\n    use ${item.use}',
    );
  });

  test('every setting and value that Studio names is in Iris', () {
    check(
      scans.expand((LiteralScan scan) => scan.strangers),
      strangers,
      (Finding item) => 'Iris has no ${item.property}',
    );
  });

  test('every setting stands in the class that Studio reads it from', () {
    final IrisTypes types = IrisTypes.read(schemas);
    check(
      <Finding>[
        for (final MapEntry<String, String> source in sources.entries)
          for (final OwnedRead read in OwnerScan.source(source.value, source.key, types))
            if (!read.owners.any((String owner) => types.settings[owner]?.containsKey(read.setting) ?? false))
              (
                file: read.file,
                line: read.line,
                property: read.object,
                literal: read.setting,
                use: read.owners.join(', '),
              ),
      ],
      mixed,
      (Finding item) => '${item.use} has no setting ${item.literal}',
    );
  });

  test('the default blocks have the names that a sketch registers', () {
    Object? block(String palette) =>
        ((((defaults['IrisDimension'] as Json)[palette] as Json)['palette']
                    as List<Object?>)
                .single!
            as Json)['block'];
    expect(block('rockPalette'), 'stone');
    expect(block('fluidPalette'), 'water');
  });

  group('the scan finds', () {
    const IrisFacts small = IrisFacts(
      <String, Map<String, Object>>{
        'zoom': <String, Object>{'Style': 1.0, 'Climate': 24.0},
        'open': <String, Object>{'Cave': true},
        'mode': <String, Object>{'Cave': 'ADD'},
        'range': <String, Object>{
          'Cave': <String, dynamic>{'min': 0},
        },
        'empty': <String, Object>{'Cave': <String, dynamic>{}},
      },
      <String, List<String>>{
        'CaveMode': <String>['ADD', 'REPLACE', 'NONE'],
        'resourceTypes': <String>['biomes', 'caves', 'regions', 'loot'],
      },
      <String, Set<String>>{
        'zoom': <String>{'min'},
      },
      <String>{'zoom', 'open', 'mode', 'range', 'ADD', 'CAVE_FLOOR'},
    );
    List<(String, String)> scan(String body) {
      final String text = '''
num numberOr(Object? value, num fallback) => value is num ? value : fallback;
class Fields {
  num number(String key, num fallback, {num? min, num? max}) => fallback;
  num plain(Map<String, dynamic> doc, String key, num fallback) => fallback;
}
$body''';
      final Fallbacks fallbacks = Fallbacks()
        ..read(parseString(content: text).unit);
      return <(String, String)>[
        for (final Finding item in LiteralScan.source(
          text,
          'sample',
          small,
          fallbacks,
        ).found)
          (item.property, item.literal),
      ];
    }

    List<(String, String)> read(String code) =>
        scan('Object? f(Map<String, dynamic> doc, Fields fields) { $code }');

    test('a literal behind a read', () {
      expect(read("return doc['zoom'] ?? 24;"), <(String, String)>[
        ('zoom', '24'),
      ]);
      expect(read("return doc['zoom'] ?? Style.zoom;"), isEmpty);
      expect(read("return doc['other'] ?? 24;"), isEmpty);
      expect(read("return doc['empty'] ?? 24;"), isEmpty);
      expect(
        read("final Object? raw = doc['zoom']; return raw ?? -1;"),
        <(String, String)>[('zoom', '-1')],
      );
      expect(
        read("return doc['zoom'] is num ? doc['zoom'] : 2;"),
        <(String, String)>[('zoom', '2')],
      );
      expect(read("return doc['zoom'] == null ? 2 : 3;"), isEmpty);
      expect(read("return doc['range'] ?? {'min': 3};"), <(String, String)>[
        ('range', "{'min' : 3}"),
      ]);
    });

    test('a literal as the fallback of a function', () {
      expect(read("return numberOr(doc['zoom'], 1);"), <(String, String)>[
        ('zoom', '1'),
      ]);
      expect(read("return numberOr(doc['zoom'], Style.zoom);"), isEmpty);
      expect(read("return fields.number('zoom', 1);"), <(String, String)>[
        ('zoom', '1'),
      ]);
      expect(read("return fields.plain(doc, 'zoom', 1);"), <(String, String)>[
        ('zoom', '1'),
      ]);
      expect(
        read(
          "for (final String key in ['zoom', 'x']) fields.number(key, 1); return null;",
        ),
        <(String, String)>[('zoom', '1')],
      );
      expect(read("return const [('zoom', 1), ('x', 1)];"), <(String, String)>[
        ('zoom', '1'),
      ]);
      expect(
        scan('num g(Object? value, [num fallback = 0]) => 1;'),
        <(String, String)>[('fallback', '0')],
      );
    });

    test('a literal limit', () {
      expect(
        read("return fields.number('zoom', Style.zoom, min: 1, max: 9);"),
        <(String, String)>[('zoom', 'min: 1')],
      );
    });

    test('a comparison that takes a missing value for something else', () {
      expect(read("return doc['open'] == true;"), <(String, String)>[
        ('open', 'missing is not true'),
      ]);
      expect(read("return doc['open'] == false;"), isEmpty);
      expect(read("return doc['mode'] == 'ADD';"), <(String, String)>[
        ('mode', "missing is not 'ADD'"),
      ]);
      expect(read("return (doc['mode'] ?? Cave.mode) == 'ADD';"), isEmpty);
      expect(
        read(
          "final Object? mode = doc['mode'] ?? Cave.mode; return mode == 'ADD';",
        ),
        isEmpty,
      );
    });

    test('a copied list', () {
      expect(read("return const ['ADD', 'NONE'];"), <(String, String)>[
        ('CaveMode', 'without REPLACE'),
      ]);
      expect(read("return const ['ADD', 'OTHER'];"), isEmpty);
      expect(read("return const ['biomes', 'caves'];"), isEmpty);
      expect(read("return const {'biomes', 'caves', 'loot'};"), hasLength(1));
    });

    test('a key that is no setting', () {
      List<String> names(String code) {
        final String text = 'Object? f(Map<String, dynamic> doc) { $code }';
        return <String>[
          for (final Finding item in LiteralScan.source(text, 'sample', small, Fallbacks()).strangers) item.property,
        ];
      }

      expect(names("return doc['zoom'];"), isEmpty);
      expect(names("return doc['zooom'];"), <String>['zooom']);
      expect(names("return {'opened': 1, 'Open it': 2, 'minecraft:stone': 3};"), <String>['opened']);
      expect(names("return switch (doc) { {'modes': final Object v} => v, _ => null };"), <String>['modes']);
      expect(names("return number(doc, 'zooms', 1);"), <String>['zooms']);
      expect(names("return doc['mode'] == 'ADDED' || doc['mode'] == 'ADD';"), <String>['ADDED']);
      expect(names("return doc['mode'].startsWith('CAVE_') ? 'CAVES_' : 'Cave';"), <String>['CAVES_']);
      expect(names("return doc.containsKey('ranges') ? null : fields.child('ranged');"), <String>['ranges', 'ranged']);
    });

    test('a setting of another class', () {
      final IrisTypes types = IrisTypes.read(<String, dynamic>{
        'types': <String, dynamic>{
          'caves': <String, dynamic>{
            r'$id': 'schema/iriscave.json',
            'properties': <String, dynamic>{
              'open': <String, dynamic>{},
              'range': <String, dynamic>{r'$ref': '#/definitions/obj-iris-irisrange'},
              'styles': <String, dynamic>{
                'items': <String, dynamic>{r'$ref': '#/definitions/obj-iris-style'},
              },
            },
          },
        },
        'definitions': <String, dynamic>{
          'obj-iris-irisrange': <String, dynamic>{
            'properties': <String, dynamic>{'min': <String, dynamic>{}},
          },
          'obj-iris-style': <String, dynamic>{
            'anyOf': <dynamic>[
              <String, dynamic>{
                'properties': <String, dynamic>{'zoom': <String, dynamic>{}},
              },
            ],
          },
        },
      });
      List<String> wrong(String code) => <String>[
        for (final OwnedRead read in OwnerScan.source(
          'Object? f(Map<String, dynamic> doc, Fields fields) { $code }',
          'sample',
          types,
        ))
          if (!read.owners.any((String owner) => types.settings[owner]!.containsKey(read.setting)))
            '${read.object} ${read.owners.join(' ')} ${read.setting}',
      ];

      expect(wrong("return [doc['open'] ?? IrisCave.open, doc['zoom']];"), <String>['doc iriscave zoom']);
      expect(wrong("return [doc['open'], doc['zoom']];"), isEmpty);
      expect(wrong("return doc['range']['zoom'];"), <String>["doc['range'] irisrange zoom"]);
      expect(wrong("fields.number('open', IrisCave.open); fields.toggle('min');"), <String>['fields iriscave min']);
      expect(wrong("return [number(doc, 'open', IrisCave.open), number(doc, 'min', 1)];"), <String>['doc iriscave min']);
      expect(wrong("return [doc['open'] ?? IrisCave.open, fields.get('zoom')];"), isEmpty);
      expect(wrong("final Object? range = doc['range']; return range['open'];"), <String>['range irisrange open']);
      expect(wrong("for (final Object? style in doc['styles']) { style['min']; }"), <String>['style style min']);
      expect(wrong("return fields.child('styles').child(1).get('zoom');"), isEmpty);
      expect(wrong("doc['open'] ?? IrisCave.open; void g(Object? doc) { doc['zoom']; }"), isEmpty);
    });

    test('a value without a case', () {
      expect(
        read(
          "return switch (doc['mode']) { 'ADD' => 1, 'NONE' => 2, _ => 3 };",
        ),
        <(String, String)>[('CaveMode', 'no case for REPLACE')],
      );
      expect(
        read(
          "return switch (doc['mode']) { 'ADD' => 1, 'NONE' => 2, 'REPLACE' || _ => 3 };",
        ),
        isEmpty,
      );
      expect(
        read(
          "switch (doc['mode']) { case 'ADD' || 'NONE': return 1; default: return 2; }",
        ),
        hasLength(1),
      );
      expect(read("return const {'ADD': 1, 'NONE': 2};"), hasLength(1));
      expect(
        read("return const {'ADD': 1, 'NONE': 2, 'REPLACE': 3};"),
        isEmpty,
      );
    });
  });
}
