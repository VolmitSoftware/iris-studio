import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:arcane_ui/arcane_ui.dart';
import 'package:image/image.dart' as im;

import 'atlas.dart';
import 'agent_port.dart';
import 'area_desk.dart' deferred as area_desk;
import 'area_objects.dart';
import 'assets_unavailable.dart';
import 'block_cut.dart';
import 'block_request.dart';
import 'counted.dart';
import 'creation.dart';
import 'land_choice.dart';
import 'land_desk.dart' deferred as land_desk;
import 'land_packs.dart';
import 'land_source.dart';
import 'landscapes.dart';
import 'gallery.dart';
import 'samples.dart';
import 'region.dart';
import 'region_grid.dart';
import 'live_region.dart';
import 'live_geography.dart';
import 'live_noise.dart';
import 'live_water.dart';
import 'components.dart';
import 'host.dart';
import 'opening.dart';
import 'pack.dart';
import 'pack_files.dart';
import 'pack_keys.dart';
import 'pack_kinds.dart';
import 'pack_paths.dart';
import 'picture_text.dart' show PictureFont;
import 'pixels.dart';
import 'distribution.dart';
import 'drawings.dart';
import 'server/pack_transfer.dart';
import 'server/pair_problem.dart';
import 'server/pairing.dart';
import 'server/scope_words.dart';
import 'server/server_connection.dart';
import 'server/server_draft.dart';
import 'server/server_files.dart';
import 'server/server_follow.dart';
import 'server/server_hub.dart';
import 'server/server_opening.dart';
import 'server/server_profiles.dart';
import 'server/server_state.dart';
import 'server/transport.dart' show ConnectionPath;
import 'server_catalog.dart';
import 'drafts.dart';
import 'code_editor.dart';
import 'folder_link.dart';
import 'folder_sync.dart';
import 'revisions.dart';
import 'templates.dart';
import 'population.dart';
import 'problem.dart';
import 'geography.dart';
import 'navigation.dart';
import 'project_search.dart';
import 'map_colours.dart' show borrowedName;
import 'materials.dart';
import 'plant_patches.dart' show formsPatches;
import 'iob.dart';
import 'door_desk.dart' deferred as door_desk;
import 'object_doors.dart';
import 'object_markers.dart';
import 'issue_text.dart';
import 'kept_sketches.dart';
import 'recipe_desk.dart' deferred as recipe_desk;
import 'recipes.dart';
import 'recipe_parents.dart';
import 'object_graph.dart';
import 'preview.dart';
import 'preview_inputs.dart';
import 'preview_link.dart';
import 'preview_tools.dart';
import 'screen_part.dart';
import 'sight.dart';
import 'noise_graph.dart';
import 'noise_grid.dart';
import 'noise_atlas.dart';
import 'noise_cost.dart';
import 'object_build.dart';
import 'object_export.dart';
import 'object_import.dart';
import 'object_pictures.dart';
import 'object_wall.dart';
import 'leaf_desk.dart' deferred as leaf_desk;
import 'leaf_fix.dart' show LeafFix, isLeaf;
import 'leaf_fixes.dart';
import 'loot_chests.dart';
import 'loot_desk.dart' deferred as loot_desk;
import 'mod_build.dart';
import 'mod_captured.dart';
import 'mod_content.dart';
import 'mod_desk.dart' deferred as mod_desk;
import 'mod_jar.dart' show ModJar;
import 'mod_kept_land.dart';
import 'mod_link.dart';
import 'mod_pack.dart';
import 'mod_read.dart' show ServerLand, biomeTags;
import 'mod_rows.dart';
import 'mod_server.dart' show pluginContent;
import 'mod_shelf.dart';
import 'mod_store.dart';
import 'official_packs.dart';
import 'noise_desk.dart' deferred as noise_desk;
import 'noise_designer.dart';
import 'noise_designer_fields.dart';
import 'noise_designer_layout.dart';
import 'noise_designer_mixes.dart';
import 'noise_designer_sheet.dart';
import 'image_desk.dart' deferred as image_desk;
import 'image_map.dart';
import 'cave_look.dart';
import 'cave_pillars.dart';
import 'cave_scene.dart';
import 'cave_water_style.dart' show CaveWaterScopes;
import 'caves.dart';
import 'choice_box.dart';
import 'choices.dart';
import 'cave_water.dart';
import 'water.dart';
import 'water_desk.dart' deferred as water_desk;
import 'water_map.dart';
import 'image_preview.dart';
import 'expression.dart';
import 'export_files.dart';
import 'export_limits.dart';
import 'schema.dart';
import 'schema_export.dart';
import 'setting_options.dart';
import 'setting_guide.dart';
import 'site_ground.dart';
import 'resources.dart';
import 'rule_table.dart';
import 'ruler.dart';
import 'resource_render.dart';
import 'structure_layouts.dart';
import 'structure_placement.dart';
import 'structure_replay.dart';
import 'layout_objects.dart';
import 'studio_icons.dart';
import 'studio_theme.dart';
import 'surface.dart';
import 'iris_data.dart';
import 'iris_engine.dart' show CavePoolUnset, WarpMode, ParamOperation;
import 'iris_noise.dart' show NoiseProblem;
import 'iris_options.dart';
import 'iris_release.dart';
import 'iris_values.dart';
import 'small_picture.dart';
import 'still.dart';
import 'studio_assets.dart';
import 'studio_reload.dart';
import 'sketch_codec.dart' show Parcel;
import 'sketches.dart';
import 'speed_desk.dart' deferred as speed_desk;
import 'speed_run.dart';
import 'turn.dart';
import 'unused_files.dart';
import 'vanilla_land.dart';
import 'view_list.dart';
import 'placement.dart';
import 'object_placement.dart';

part 'chrome.dart';
part 'agent_panel.dart';
part 'resume.dart';
part 'draft_recovery.dart';
part 'folder_panel.dart';
part 'history_editor.dart';
part 'recent_projects.dart';
part 'server/pair_page.dart';
part 'server/server_line.dart';
part 'server/server_rows.dart';
part 'server/server_side.dart';
part 'shell.dart';
part 'views.dart';
part 'thing_list.dart';
part 'map_view.dart';
part 'area_objects_view.dart';
part 'world_spot.dart';
part 'edit_in_pack.dart';
part 'iris_side.dart';
part 'iris_server.dart';
part 'server/pregen_watch.dart';
part 'field_view.dart';
part 'region_view.dart';
part 'gpu_view.dart';
part 'paint_view.dart';
part 'still_view.dart';
part 'view_files.dart';
part 'loading.dart';
part 'mods_state.dart';
part 'mod_list.dart';
part 'mod_page.dart';
part 'mod_panels.dart';
part 'model_preview.dart';
part 'pictures_state.dart';
part 'walk_view.dart';
part 'live_panel.dart';
part 'panes.dart';
part 'picks.dart';
part 'property.dart';
part 'setting_preview.dart';
part 'resource_preview.dart';
part 'geography_preview.dart';
part 'property_search.dart';
part 'workspace_tools.dart';
part 'color.dart';
part 'library.dart';
part 'template_editor.dart';
part 'population_editor.dart';
part 'geography_editor.dart';

part 'wizard.dart';
part 'wizard_preview.dart';
part 'lab.dart';
part 'leaf_panel.dart';
part 'leaf_view.dart';
part 'speed_panel.dart';
part 'speed_view.dart';
part 'object_trial.dart';
part 'compare.dart';
part 'export_options.dart';
part 'noise_state.dart';
part 'noise_picture.dart';
part 'noise_loading.dart';
part 'loot_chest.dart';
part 'problem_line.dart';
part 'noise_editor.dart';
part 'expression_editor.dart';
part 'noise_graph_view.dart';
part 'noise_atlas_view.dart';
part 'noise_atlas_picture.dart';
part 'noise_cost_view.dart';
part 'noise_designer_state.dart';
part 'noise_designer_view.dart';
part 'noise_designer_canvas.dart';
part 'noise_designer_controls.dart';
part 'image_editor.dart';
part 'fields.dart';
part 'cave_editor.dart';
part 'cave_pillar_editor.dart';
part 'cave_room.dart';
part 'cave_water_editor.dart';
part 'decorator_editor.dart';
part 'entry_rows.dart';
part 'placement_editor.dart';
part 'water_editor.dart';
part 'water_view.dart';
part 'placement_view.dart';
part 'structure_picture.dart';
part 'structure_refused.dart';
part 'geography_design.dart';
part 'water_picture.dart';
part 'water_settings.dart';
part 'image_picture.dart';
part 'palette_picture.dart';
part 'cave_picture.dart';
part 'object_picture.dart';
part 'door_panel.dart';
part 'door_tool.dart';
part 'object_wall_view.dart';
part 'official_view.dart';
part 'object_import_view.dart';
part 'object_export_view.dart';
part 'land_editor.dart';
part 'pack_design.dart';
part 'layout_editor.dart';
part 'dungeon_graph.dart';
part 'structure_editor.dart';
part 'layout_pictures.dart';
part 'curves.dart';
part 'setting_form.dart';
part 'designer.dart';
part 'recipe_fields.dart';
part 'recipe_graph.dart';
part 'recipe_viewport.dart';
part 'drawing_editor.dart';
part 'recipe_controls.dart';
part 'variant_tools.dart';
part 'crown_editor.dart';
part 'stencil_editor.dart';
part 'hand_controls.dart';
part 'assistants.dart';
part 'editor.dart';
part 'pack_labels.dart';
part 'pack_delete.dart';
part 'pack_new.dart';
part 'pack_pictures.dart';
part 'pack_side.dart';
part 'choice_picker.dart';
part 'export_editor.dart';
part 'shared_editor.dart';
part 'inspector.dart';
part 'palettes.dart';

class Studio extends StatefulWidget {
  final StudioAssets assets;
  final StudioHost host;
  final Pack? initialPack;
  const Studio(this.assets, this.host, {this.initialPack, super.key});
  Atlas get atlas => assets.atlas;
  Schemas get schemas => assets.schemas;
  LandscapeCatalog? get catalog => assets.catalog;
  @override
  State<Studio> createState() => _Studio();
}

class _Studio extends State<Studio> {
  StudioHost get host => widget.host;
  StudioAssets get assets => widget.assets;
  Landscape? _landscape;
  Landscape get landscape => switch (_landscape) {
    final Landscape known? when identical(known.atlas, widget.atlas) => known,
    _ => _landscape = Landscape(widget.atlas),
  };
  late Atlas _drawnAtlas = widget.atlas;
  Timer? _prefetch;
  final thumbnails = <Foundation, Pixels>{};
  (Foundation, Pack)? galleryPack;
  final Map<Foundation, RegionVolume> blankRegions = <Foundation, RegionVolume>{};
  int galleryRegion = -2, galleryBiome = 0;
  final gallery = GalleryView();
  (Foundation, RegionVolume)? galleryArea;
  (RegionStep, int)? generatedArea;
  int regionRequest = 0;
  Foundation? regionLoading;
  bool wholeSample = true, regionMode = false;
  String regionError = '';
  final recent = <String, String>{};
  var query = '',
      blockQuery = '',
      selectedBlock = 'minecraft:grass_block';
  bool editState = false, inspecting = false, packBlocksOnly = false;
  int templateIndex = Foundation.standard.index;
  var busy = false;
  _Pictures packPictures = _Pictures(), viewPictures = _Pictures();
  late final modelWindows = <String,_ModelMonitor>{};
  var placementQuery = '';
  var tab = 'Overview', resourceType = 'biomes', newName = '';

  /// The open file of Pack, and what each view shows.
  String packFile = '';
  final Map<String, String> shown = <String, String>{};

  /// The file on screen.
  String get path => tab == 'Tool' ? shown[view] ?? '' : packFile;
  set path(String file) => tab == 'Tool' ? shown[view] = file : packFile = file;
  final crumbs = <dynamic>[];
  final state = <String, String>{};
  int page = 0, step = 0, seed = 1337, cx = 0, cz = 0;
  Chunk? chunk;
  PreviewShare? previewShare;
  PreviewLink? previewLink;
  Timer? previewExpiry;
  void stopSharing() {
    previewExpiry?.cancel();
    previewShare?.stop();
    previewShare = null;
    final link = previewLink;
    previewLink = null;
    if (link != null) {
      unawaited(link.close());
      _refusals.clear();
      world = null;
      mapCache.clear();
      packPictures.unlink();
      viewPictures.unlink();
      chunk = null;
      generatedArea = null;
      regionMode = false;
      hover = viewError = '';
    }
  }

  var wizardUI = _WizardState();
  Creation? draft;
  String region = '', biome = '';
  Foundation biomePreset = Foundation.overworld;
  History? history;
  LiveRegion? live;
  LiveRegion? explorer;
  bool get liveDetached => windows.containsKey(_liveWindow);
  late final resourceCameras=<String,SliceCamera>{};
  late final geographyPreviews = <String, LiveGeography>{};
  final geography = _GeographyState();
  var journal = RevisionJournal();
  late DraftWriter writer = DraftWriter(host.drafts);
  String historyWarning = '';
  final Map<String, Json> savedParts = <String, Json>{};
  late final Sketches sketches = host.createSketches()..lands = _lendLand;
  late PreviewLands previewLands = PreviewLands(_landFile);
  SketchJob<WorldMap>? _mapJob, _firstMapJob;
  late final noiseWindows = <String, _NoiseState>{};

  /// The editor chosen last for files whose Design tab has several.
  String designPart = 'Geography';

  /// The decorator whose settings are open.
  String openEntry = '';
  late final waterWindows = <String, _WaterState>{};

  PackInspector? _inspector;
  PackInspector get inspector => switch (_inspector) {
    final PackInspector known? when identical(known.schemas, widget.schemas) => known,
    _ => _inspector = PackInspector(widget.schemas),
  };
  ResourceIndex get index => inspector.index(pack);
  var pane = 'Settings',
      drawer = '',
      filter = '';
  String look = 'Dark', activity = '', selectedKey = '';
  String get fileType => Schemas.forPath(path);
  String? get file =>
      history != null && opens(path) ? path : null;
  bool get dark => look == 'Dark' || look == 'Match system' && host.systemDark;
  // Asking a browser for its size makes it lay the page out.
  late final bool _mountsLater = host.page != null;
  bool showSide = true,
      mobileMenu = false,
      allKeys = true,
      dirty = false;
  Side get side => switch (tab) {
    'Maps' || 'Tool' => Side.views,
    'Iris' => Side.iris,
    _ => Side.pack,
  };

  /// What each side showed last. Switching sides returns there.
  String view = mapView, layer = studioLayers.first.id, packTab = 'Resources', irisPage = irisPages.first.name;

  /// The caves of a region instead of a single one.
  bool regionCaves = true;
  _Spot? spot;
  String picked = '';
  final Map<String, _ThingList> thingLists = <String, _ThingList>{};
  bool get narrow => winWidth < 760;
  double sideWidth = 270, winWidth = 1280, winHeight = 800;
  late final paneWidths = <String,double>{};
  late final windows = <String,PaneWindow>{};
  double get panelWidth => narrow
      ? math.min(306.0, winWidth - 12)
      : math.min(sideWidth, winWidth * .4);
  double? fraction;
  final watch = Stopwatch();
  Timer? tick;
  int _requestId = 0;
  int _writeRevision = 0;
  _PackSideState packUI = _PackSideState();
  _SmallPictures smallPictures = _SmallPictures();
  _DoorState doorUI = _DoorState();
  _ModState mods = _ModState();
  _WallState wallUI = _WallState();

  /// The builds that are being brought in, and whether files are held above Studio.
  _ImportState? importing;
  bool dropping = false;
  late final visits = _Visits();
  final editors = <String, _Location>{};
  // Keep activation order separate so a click never reorders the strip.
  late final recentEditors = editors.keys.toSet();
  late final expandedSettings = <String,Set<String>>{};
  bool settingsSide = false;
  bool revealBranch = false;
  double branchOffset = 0;
  void Function(int)? moveSearch;
  _OpenPanelState? _openPanel;
  final backStack = <({String path, List<dynamic> trail})>[];
  WorldMap? world;
  MapStats? measured;
  bool useBundledMaps=false;
  final List<_KeptMap> mapCache = <_KeptMap>[];
  int? worldSeed;
  String? highlighted, regionPreview;
  final expandedRegions = <String, bool>{};
  bool? riverMaterialOverride;
  bool shading = true, borders = true, water = true, grid = true;
  String display = 'PICKS';
  Timer? wheelTimer;
  int batchRadius = 1;
  bool legend = true;
  int mapX = 0, mapZ = 0;
  double mapScale = 4;
  final _FieldHandle mapHandle = _FieldHandle();
  final _Readout readout = _Readout();
  String get hover => readout.text;
  set hover(String text) => readout.text = text;
  String viewError = '';
  NoiseProblem? viewProblem;

  /// What Iris has against the pack, by the view that heard it.
  final Map<String, _Refusal> _refusals = <String, _Refusal>{};

  /// What Iris said of a pack, for one [index].
  final Map<_Refusal, List<IssueGroup>> _told = <_Refusal, List<IssueGroup>>{};
  ResourceIndex? _toldIn;
  bool get generating => tick != null;
  Widget Function(double, double)? dialog;
  String dialogName = '';
  double? dialogHeight;
  bool dialogFits = false;
  void Function()? dismiss;
  _SpeedState? speedUI;
  final Map<String, List<String>> recentChoices = <String, List<String>>{};
  String referenceQuery = '';
  String get status => history == null
      ? 'Iris Studio'
      : '${pack.key}   /   ${counted(index.visibleFiles.length, 'file')}';
  void refresh() {
    if (!mounted) return;
    if (pendingWaterMap) renderMap();
    setState(() {});
  }

  @override
  void dispose() {
    _releaseFolder();
    _prefetch?.cancel();
    packPictures.close();
    servers.close();
    assets.dispose();
    wizardUI.release();
    host.agent?.stop();
    dockAll();
    resourceCameras.clear();
    closeGeographyPreviews();
    stopLive();
    stopSpeed();
    stopSharing();
    wheelTimer?.cancel();
    tick?.cancel();
    host.watchPairing(null);
    host.watchDrops();
    host.onCheckpoint = null;
    host.onKey = host.fieldSteps = null;
    host.onAppearance = null;
    host.lands = null;
    host.cancelPreview();
    sketches.stop();
    super.dispose();
  }

  late final ServerCatalog serverCatalog = ServerCatalog(assets.useCatalog, host.read, host.write);
  late final _Servers servers = _Servers(this);

  /// What the line above the bottom bar says.
  String _message = '';
  String get message => _message;
  set message(String text) {
    _message = text;
    servers.noticed(text);
  }
  _FolderLink? folderLink;
  List<CodeEditor> codeEditors = const <CodeEditor>[];

  /// Ends when the folder of the last project has everything.
  Future<void> folderClosed = Future<void>.value();

  /// The folder of each draft that is linked to one.
  Map<String, String> draftFolders = <String, String>{};

  /// The newest commit of each official pack that GitHub was asked for.
  final Map<OfficialPack, PackCommit> newest = <OfficialPack, PackCommit>{};

  /// The official pack on its way, and how much of it is here.
  (OfficialPack, String)? downloading;
  Pack get pack => history!.current;
  RegionGrid get regionGrid => RegionGrid.of(pack);
  _Document? _document;
  void Function(String)? choose;
  Future<void> saving = Future.value();
  String? draftFailure;
  final invalid = <String>{};
  late final ignoredWarnings = <String>{};
  ExportOptions exportOptions = const ExportOptions();

  /// What Iris said about the datapack of a pack, by the options that matter for it.
  final Expando<Map<Object, ExportResult>> limitChecks = Expando<Map<Object, ExportResult>>();
  final numbers = <String, String>{};

  @override
  void initState() {
    super.initState();
    assets
      ..changed = assetsChanged
      ..failed = assetsFailed;
    // Ready before the first project opens, without holding up this screen.
    _prefetch = Timer(const Duration(seconds: 1), () => assets.editor().ignore());
    _Projection.perspective = false;
    _Projection.keep = _keepProjection;
    host.onKey = shortcut;
    host.fieldSteps = () => dialog != null && moveSearch != null;
    host.onCheckpoint = checkpoint;
    host.onAppearance = refresh;
    host.lands = _lendLand;
    host.watchDrops(over: holdFiles, drop: dropFiles);
    if (widget.initialPack case final Pack pack?) {
      unawaited(run(() async {
        await assets.project();
        if (mounted) load(pack, 'preview-check');
      }));
    }
    restore().whenComplete(() {
      if (!mounted) return;
      host.watchPairing((String link) {
        if (!mounted) return;
        if (link.startsWith('#/pregen/') || link.startsWith('iris-studio://pregen/')) {
          watchPregen(link);
        } else {
          openPairing(link: link);
        }
      });
    });
  }

  void _keepProjection(bool perspective) => unawaited(
      host.write('projection', perspective ? 'Perspective' : 'Isometric').catchError((Object error) {
        if (mounted) setState(() => message = 'Could not save the projection. $error');
      }));

  Future<void> restore() async {
    try {
      final theme = await host.read('appearance');
      if (theme != null &&
          mounted &&
          ['Match system', 'Light', 'Dark'].contains(theme)) {
        setState(() => look = theme);
      }
      final String? projection = await host.read('projection');
      if (mounted) _Projection.show(projection == 'Perspective');
      final library = await host.read('part-library');
      if (library != null && mounted) {
        final data = jsonDecode(library);
        if (data is Json) {
          savedParts.addAll({
            for (final e in data.entries)
              if (e.value is Json) e.key: e.value as Json,
          });
        }
      }
      await servers.restore();
      final Map<String, String> stored = await host.drafts.list();
      if (stored.isNotEmpty && mounted) {
        setState(() => recent.addAll(stored));
        await readPlaces();
        await resumeSavedView();
      }
    } on AssetsUnavailable catch (error) {
      assetsFailed(error);
    } catch (_) {
      if (mounted) {
        setState(() => message = 'Could not read the local draft list.');
      }
    }
  }

  Future<void> run(Future<void> Function() work) async {
    if (busy) return;
    setState(() {
      busy = true;
      message = '';
    });
    try {
      await work();
    } catch (e) {
      message = problemText(e);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  String get draftId => writer.id;

  void persist() {
    if (draftId == 'preview-check') return;
    final Pack snapshot = pack;
    final History timeline = history!;
    final RevisionJournal store = journal;
    final DraftWriter target = writer;
    store
      ..date(snapshot)
      ..trace(timeline);
    final revision = ++_writeRevision;
    dirty = true;
    draftFailure = null;
    saving = saving
        .then((_) async {
          if (timeline.current != snapshot ||
              revision != _writeRevision && history == timeline) {
            return;
          }
          final String label = <String>[
            snapshot.key,
            DateTime.now().toLocal().toString().substring(0, 16),
            ?store.commitOf(snapshot)?.title,
          ].join('  ·  ');
          final String warning = await target.save(timeline, store, label);
          if (identical(target, writer)) unawaited(_moveMods(target.id));
          recent.remove(target.id);
          recent[target.id] = label;
          if (mounted) {
            setState(() {
              if (history == timeline && revision == _writeRevision) {
                dirty = false;
                historyWarning = warning;
                if (warning.isNotEmpty) message = warning;
              }
            });
            followFolder();
            servers.follow?.follow();
          }
        })
        .catchError((Object e) {
          if (mounted && history == timeline && revision == _writeRevision) {
            setState(() {
              draftFailure = problemText(e);
              message = 'Draft save failed. Select Unsaved to retry or save a recovery ZIP.';
            });
          }
        });
  }

  /// A closed pack takes no memory.
  void _forgetPack() {
    packPictures.close();
    packPictures = _Pictures();
    viewPictures = _Pictures();
    smallPictures = _SmallPictures();
    doorUI = _DoorState();
    wallUI = _WallState();
    _document = null;
    _mapJob?.cancel();
    _firstMapJob?.cancel();
    _mapJob = _firstMapJob = null;
    mapCache.clear();
    KeptSketches.of(sketches).clear();
    ImageField.forget();
  }

  void load(Pack input, [String? id, StoredDraft? saved]) {
    _releaseFolder();
    wizardUI.release();
    host.agent?.stop();
    dockAll();
    resourceCameras.clear();
    closeGeographyPreviews();
    stopLive();
    if (history != null) host.releaseInputs();
    stopSpeed();
    stopSharing();
    servers.leave();
    invalid.clear();
    ignoredWarnings.clear();
    exportOptions = const ExportOptions();
    findEditors();
    numbers.clear();
    placementQuery = '';
    newName = '';
    draft = null;
    _forgetPack();
    journal = RevisionJournal();
    historyWarning = '';
    dirty = false;
    draftFailure = null;
    writer = DraftWriter(host.drafts);
    if (id != null) writer.id = id;
    if (saved == null) {
      history = History(input);
    } else {
      Map<int, int>? parents;
      try {
        history = journal.restore(input, saved.token, saved.history);
        parents = journal.parents;
      } catch (_) {
        history = History(input);
        historyWarning = 'The saved history does not match this draft. Your last saved files are open.';
        message = historyWarning;
      }
      writer = DraftWriter.opened(host.drafts, id!, saved, parents);
    }
    _startMods(stored: id != null);
    cancelGeneration();
    shown.clear();
    spot = null;
    picked = '';
    regionCaves = true;
    thingLists.clear();
    view = mapView;
    layer = studioLayers.first.id;
    irisPage = irisPages.first.name;
    packTab = 'Resources';
    tab = 'Maps';
    mapX = mapZ = cx = cz = 0;
    mapScale = 4;
    display = 'PICKS';
    measured=null;
    world = null;
    highlighted = regionPreview = null;
    expandedRegions.clear();
    viewError = '';
    viewProblem = null;
    _refusals.clear();
    _told.clear();
    hover = '';
    drawer = '';
    pane = 'Settings';
    filter = selectedKey = query = '';
    mobileMenu = false;
    packFile = input.dimension;
    backStack.clear();
    visits.clear();
    editors.clear();
    recentEditors.clear();
    expandedSettings.clear();
    packUI = _PackSideState();
    scheduleMicrotask(() {
      if (!mounted || history?.current != input) return;
      if (onMap) renderMap();
      host.warm(input, seed);
    });
    crumbs.clear();
    chunk = null;
    generatedArea = null;
    regionMode = false;
    if (id == null) persist();
  }

  void change(void Function() edit) {
    stopSharing();
    cancelGeneration();
    setState(() {
      edit();
      _followMods();
      measured=null;
      mapCache.clear();
      forgetEditors(editors.keys.where((file) => !opens(file)).toSet());
      world = _unchangedMap;
      highlighted = regionPreview = null;
      expandedRegions.clear();
      hover = '';
      viewError = '';
      if (!opens(packFile)) {
        packFile = pack.dimension;
        crumbs.clear();
      }
      shown.removeWhere((_, String file) => !pack.files.containsKey(file));
      if (!pack.files.containsKey(picked)) picked = '';
      spot = null;
      packPictures.clearModels();
      viewPictures.clearModels();
      chunk = null;
      generatedArea = null;
      regionMode = false;
      message = '';
    });
    persist();
    if (history != null) host.warm(pack, seed);
    // Undo, redo and agent edits can change a pack while a map is visible.
    // Only resample the latest revision if the map is still on screen.
    if (onMap) {
      final revision = history?.current;
      scheduleMicrotask(() {
        if (mounted && history?.current == revision && onMap && !generating && !_mapIsCurrent) renderMap();
      });
    }
  }

  void browse(
    void Function(String) done, [
    String block = 'minecraft:grass_block',
    Map<String, String>? data,
  ]) {
    setState(() {
      editState = data != null || draft == null && history == null;
      choose = done;
      selectedBlock = block.isEmpty ? 'minecraft:grass_block' : blockId(block);
      inspecting = false;
      dialog = null;
      drawer = '';
      packBlocksOnly = false;
      blockQuery = '';
      page = 0;
      state
        ..clear()
        ..addAll(data ?? {});
    });
  }

  void start(Foundation template) => run(() async {
    sketches.prepare();
    await Future.wait(<Future<void>>[assets.landscapes(), assets.assembled()]);
    await assets.project();
    if (!mounted) return;
    setState(() {
      selectTemplate(template);
      wizardUI.release();
      wizardUI = _WizardState();
      draft = Creation(template, catalog: widget.catalog, assemblies: assets.assemblies);
      step = 0;
      invalid.clear();
      numbers.clear();
      message = '';
      region = '';
      biome = '';
    });
  });

  @override
  Widget build(BuildContext context) => Theme(
    data: paint.theme,
    child: SafeArea(
      child: LayoutBuilder(
        builder: (context, bounds) {
          final (double, double)? first = bounds.viewportWidth == null ? host.page : null;
          winWidth = first?.$1 ?? bounds.maxWidth;
          winHeight = first?.$2 ?? bounds.maxHeight;
          return shell(winWidth, winHeight);
        },
      ),
    ),
  );
}
