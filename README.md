# Iris Studio

Iris Studio is the editor for [Iris](https://github.com/VolmitSoftware/Iris), the world generation engine for Minecraft. Open it at [iris.volmitsoftware.com](https://iris.volmitsoftware.com). The two always have the same version number, and each supports only the latest version of the other.

It edits local Iris packs in a shared Arcane UI application. The Jaspr client runs from disk. The Flutter desktop host uses an isolated Java 25 process for Iris generation and model previews. The [guide](https://github.com/VolmitSoftware/docs/blob/master/iris/studio.md) explains every page, step and setting. See [Documentation](#documentation) for how it is kept current.

## Build from a checkout

Use Dart 3.13, Flutter 3.47.9 and a Java 25 JDK. For the Mac bundle, use a standalone Temurin 25 JDK. The engine script selects a cached Gradle Temurin toolchain when available, or accepts an explicit path to its `jlink` via `IRIS_JLINK`. Dependencies are locked per host.

[Iris](https://github.com/VolmitSoftware/Iris) is the submodule `iris/`. Fetch it with `git submodule update --init`. Iris takes the VolmLib version named in its `gradle.properties` from JitPack. A VolmLib checkout in a folder above it, for example beside this one, is used instead when it has the same version, and stops the build when it has another. Set `ORG_GRADLE_PROJECT_useLocalVolmLib=false` to ignore the checkout. Every build script takes the version, the data and the engine from that Iris:

- `IRIS_HOME` selects another Iris checkout.
- `IRIS_DATA` names a finished `iris.zip`, so the data needs no Gradle build.
- `IRIS_ENGINE_LIB` names a finished engine `lib` folder, so only the Java runtime is linked.

`tool/engine.sh` links the engine again when the Iris libraries change. It refuses libraries from another Iris version than the data, and the desktop app refuses to start such an engine. It also runs the engine once on a small pack and keeps what Java learns there in `runtime/lib/studio.aot`, so that the previews start faster. That cache only holds for libraries with their original file times, so copy an engine with `cp -Rp`.

`tool/web.sh` cuts the icon and text fonts down with fontTools. Install it once with `python3 -m pip install fonttools brotli`.

```sh
tool/data.sh
(cd app && dart pub get --enforce-lockfile && dart analyze && dart test)
(cd web && dart pub get --enforce-lockfile && dart analyze)
python3 tool/test_build.py
tool/web.sh
tool/engine.sh
(cd desktop && flutter pub get --offline --enforce-lockfile && dart analyze && dart run tool_check.dart)
```

Open `web/build/index.html` with its sibling `static/` and `packages/` folders. No server is needed. On macOS, use Xcode and run `tool/macos.sh`. The script writes the local, ad hoc signed bundle path to `build/app-path`. For Flutter 3.47.9 it marks macOS window FFI structs as VM entry points in a build-only package copy to avoid a compiler snapshot failure. The installed SDK stays unchanged. The Java runtime targets the build machine's architecture. On Linux and Windows, `tool/desktop.sh` builds the application and its archive. Windows needs Git Bash and Visual Studio with the C++ desktop workload. Separate preview windows are available on macOS and in the browser.

Run `python3 tool/dmg.py` after building to create `build/iris-studio-macos.dmg`. It checks the signed application and embedded engine, stages a copy with a shortcut to Applications and verifies the compressed image. This local build is ad hoc signed and has no Apple notarization.

```sh
app=$(cat build/app-path)
IRIS_STUDIO_CHECK=1 "$app/Contents/MacOS/iris_studio_desktop"
```

The self-check launches the app, draws a frame, generates a chunk and loads an object gallery. Set `IRIS_STUDIO_CHECK=ui` for a disposable visual check, or `IRIS_STUDIO_CHECK=pack` with a pack ZIP on stdin. Both open every page in the sidebar, the first entry of every list and every layer of the map in light and dark at two window sizes, write the pictures and downloads as a tar archive to stdout, and write the time of each picture and every problem to stderr. The web check uses Node with Playwright and Chromium installed. Set `BROWSER` to a Chromium executable if Playwright has no matching installation. It opens the pages in `build/hosting` from the disk, without a network, and saves a test ZIP. Set `IRIS_WEB_ROOT` to check another build.

For a pack with surface water in region (0, 0) at seed 1337, run the packaged check below. It waits for the Rivers plan and all 1,024 chunks of the matching 3D region, then writes `rivers.png` and `world.png` as a tar archive to stdout.

```sh
IRIS_STUDIO_CHECK=water "$app/Contents/MacOS/iris_studio_desktop" < build/browser.zip > build/water.tar
```

```sh
python3 tool/hosting.py
node tool/startup.cjs
node tool/browser.cjs && node tool/compare.cjs
tool/verify-export.sh
node tool/connect.cjs && node tool/server-ids.cjs && node tool/mods.cjs
node tool/landscapes.cjs
node tool/foundations.cjs
node tool/health.cjs
node tool/geography.cjs && node tool/shared.cjs
node tool/defaults.cjs && node tool/webgl.cjs && node tool/spacing.cjs
node tool/properties.cjs && python3 tool/check-properties.py
(cd app && dart run tool/images.dart ../build)
node tool/design.cjs && python3 tool/check-design.py && node tool/handoff.cjs
node tool/recipes.cjs && node tool/layouts.cjs && node tool/doors.cjs
node tool/block-export.cjs
(cd desktop && dart run check_layouts.dart /path/to/pack)
(cd desktop && dart run check_variants.dart /path/to/pack.zip 100 procedural/house structures/vault)
(cd desktop && dart run check_images.dart)
(cd desktop && dart run check_blocks.dart /path/to/pack procedural/key 0 0 96 40 140)
(cd desktop && dart run check_speed.dart /path/to/pack)
(cd app && dart run tool/check_pack.dart /path/to/pack)
(cd app && dart run tool/check_items.dart /path/to/pack)
```

The native variant check accepts a folder or ZIP, a seed count and optional resource paths. Leave out the paths to check every procedural object and generated layout. Seeds start at zero. Each seed of a procedural object builds every variant. Layouts use the same world seed as the layout check and vary the layout seed. Empty or missing variants, incomplete layouts and blocks outside piece bounds fail the check. Separate groups of blocks that share no faces are listed for inspection. They can be intentional in a disassembly. For underground layouts the check looks for connected floor areas with at least one two-by-two square and two blocks of headroom. It reports coordinates for separate regions, allowing one-block steps, ladders and openable doors. Review those cases in a cutaway. This is a geometry check. It cannot confirm that the entrance is accessible in the world or a puzzle can be solved.

## 3D views

The browser draws regions, chunks, caves, objects and walks with WebGL2, and the Mac app draws them with Flutter GPU. The software renderer draws the first picture and takes over when the GPU is missing or lost. The browser also goes back to it when the GPU is slow, while the Mac app draws moving pictures at half the resolution then. Software draws every view on Linux and Windows, and all saved images. For its views the desktop app splits each picture over the processor cores in `desktop/lib/paint_pool.dart`.

A change to block shapes, shading or the camera has to reach all three. The software side is in `region.dart`, `orbit_paint.dart` and `walk.dart` in `app/lib`. Both GPU sides use the meshes of `region_looks.dart`, `region_mesh.dart` and `shape_plane.dart` there. The browser draws them with `region_scene.dart` and `region_shaders.dart` in `web/web`, the Mac app with `lib/region_scene.dart` and `shaders` in `desktop`. `desktop/hook/build.dart` compiles these shaders whenever Flutter builds, runs or tests the app.

`block_joins.dart` in `app/lib` works out how fences, walls, panes, stairs and the like meet the blocks around them, by the rules of the game. Every view draws `RegionVolume.joined` or `Model.joined`, and everything that saves blocks keeps the plain ones.

A camera that went around a block, or that is moved, shows land outside of its frame. `OrbitLens.reach` tells how far the land goes, and `RegionCrop.visible` picks the part that fills the window.

Two checks compare the pictures with the software renderer:

```sh
node tool/webgl.cjs
(cd desktop && flutter test --enable-impeller --enable-flutter-gpu test/region_gpu_test.dart)
```

## Versions

Studio has the version of the Iris it was built from. `tool/data.sh` reads it from `iris/gradle.properties` and writes `app/lib/iris_release.dart`. The home screen, the application files and the MCP adapter show it. A paired server needs the same version for **Apply to server**. Reading a pack, following its changes and controlling a pregeneration work with any version.

To move Studio to another Iris, run

```sh
tool/pin.sh              # Iris master
tool/pin.sh <revision>   # a branch, a tag or a full commit
```

The script moves the submodule, builds the data, reads the texture index of a new Minecraft version and runs the app tests. Review and commit the result yourself. The workflow never moves the submodule.

## Local development

Use `tool/develop.sh` from a Mac development checkout to run Flutter in debug mode with the runtime embedded in the signed app bundle. Press `r` in its terminal after a Dart change. The debugger uses a dynamically assigned loopback port. The DevTools and DDS servers are disabled.

From another terminal in the checkout, use `kill -USR1 "$(cat build/live.pid)"` to hot reload the running app. Use `Projects` to save the open tabs, region coordinates, cuts and camera angle with a local draft. Reopen the draft from **Recent projects**.

In the template and world previews, right-drag a block to orbit around it. Left-drag to pan and scroll to zoom. Drag the endpoints on Z (left), Y (right) and X (bottom) to isolate a volume. Middle-drag a blue range to slide it without resizing. **Frame selection** centers the volume. Choose **Walk around** or **Pick starting block** for first-person inspection. Move with WASD, drag to look, hold Shift to run, press Space to jump and Escape to leave.

Run `tool/web.sh && python3 tool/preview.py` after a successful web change. Open `build/preview/index.html` directly. This separate development copy checks a local build stamp and reloads when input, the current wizard and draft writes finish. An open project resumes its saved resource, tool and map position from IndexedDB. Use `node tool/check-preview.cjs` to exercise refresh in an isolated offline Chromium tab. The public client under `build/hosting` has no refresh script or build stamp.

## Local desktop MCP

`tool/develop.sh` and `tool/macos.sh` build the stdio adapter. Run `tool/mcp.sh` separately after editing the adapter. Open a project in the desktop app and click **Agent access (MCP)** under **Iris** in the sidebar. Enable **Read only** for inspection or **Edit draft** for navigation and undoable changes. Use the command shown in the panel in an MCP client. For Codex CLI from this checkout, run

```sh
codex mcp add iris-studio -- "$PWD/build/iris-studio-mcp"
```

The grant is available to local programs running as your user until you select **Off**, switch projects or close the draft. Use `iris_project` for the current revision, `iris_views` and `iris_viewport` for the pictures on the screen, or `iris_render`, `iris_map` and `iris_region` to generate independent PNGs. Use `dryRun` with `iris_edit` before applying a batch. The adapter has no server Apply, export or deployment commands.

With the Test Valley ZIP from the Blank workflow and a built engine, the following checks run against an isolated draft and the file preview.

```sh
node tool/walk.cjs
node tool/pack-tabs.cjs
node tool/noise-graph.cjs
(cd app && dart run tool/images.dart ../build)
(cd desktop && dart run check_water.dart combined)
node tool/hydrology.cjs
(cd desktop && dart run check_noise_graph.dart ../build/noise-graph.zip)
(cd desktop && dart run check_field.dart ../build/noise-graph.zip)
(cd desktop && dart run check_water_region.dart ../build/browser.zip)
(cd desktop && dart run check_live.dart ../build/browser.zip)
(cd desktop && dart run check_mcp.dart ../build/browser.zip uv run --with 'mcp>=1.20,<2' python ../tool/check_mcp.py)
```

## Verify the Blank export in Paper

Use an isolated Paper instance in the shared ServerMultiplexor workspace, with the Minecraft version from `app/lib/iris_release.dart`. Build the browser client first. With Playwright on the Node path and a small fixed model in `IRIS_MODEL`, run `IRIS_FROM_BLANK=1 node tool/browser.cjs`. Extract `build/browser.zip` into the instance’s `plugins/Iris/packs/` directory before starting it with Iris installed. Run `multiplexor gameplay prepare <instance>` while stopped. Start through Multiplexor and run `iris create name=launchvalley type=test-valley seed=1337` in its console.

After the world is ready, run the following from this checkout with `INSTANCE` set to that server’s name and `MINECRAFT` to the version.

```sh
../ServerMultiplexor/multiplexor gameplay run valley "$INSTANCE" --scenario "$PWD/tool/valley-entry.mjs" --version "$MINECRAFT" --no-viewer --username ValleyEntry --assertion-timeout 30
```

The operator bot enters the dimension and checks the world key, horizontal oak logs, dry east-facing stairs and frozen surface blocks near spawn. The seed and the edited blocks come from the complete Blank browser test. Stop the disposable instance through its console and remove it after the check.

## Check desktop previews in Chromium

Open an authoring ZIP on desktop, click **Connection** in the sidebar, then **Share preview**, and save the one-use code to a private file outside the project. Set `IRIS_PREVIEW_FILE` to that file and `IRIS_PREVIEW_PACK` to the identical ZIP. Run `node tool/preview-link.cjs` against the staged web build. It uses an existing share, verifies origin, revision and replay refusals, generates two chunks, cancels and regenerates a 32 × 32 region across negative coordinates, checks map picks, highlights, region isolation, water sampling and PNG downloads, then disconnects. Set `IRIS_PAIR_FOR_MAP=1` to open the map before the first chunk. The preview listener binds only to IPv4 loopback while sharing. It has no file upload or edit route.

## Linked folders

The desktop app links a draft to a pack folder on disk. `app/lib/folder_sync.dart` compares the last common state, the draft and the folder, and `desktop/lib/pack_folder.dart` reads, watches and writes the folder. What a link has to remember is in `folders/<draft>` of the app data. On macOS that includes a security-scoped bookmark, for which both entitlement files need `com.apple.security.files.bookmarks.app-scope`. `cd desktop && flutter test test/pack_folder_test.dart` runs the file operations on temporary folders.

`app/lib/schema_export.dart` writes the project files of VSCode and Zed: JSON schemas with the keys of the pack and the ids of Minecraft or a paired server. `desktop/lib/code_editors.dart` finds the editors. Both read JSON with the same language server. To check a pack with it, write the files into a copy of the pack and open every document in the server that comes with VSCode:

```sh
(cd app && dart run tool/editor_project.dart /path/to/copy)
node tool/editors.cjs "<VSCode>/resources/app/extensions/json-language-features/server/dist/node/jsonServerMain.js" /path/to/copy
```

## Paired servers

`/iris editor pair` on a server prints a link to `https://iris.volmitsoftware.com/#/pair/<code>`. The page that opens takes the code out of the address, asks once and pairs. Studio desktop takes the same link by pasting it, and on macOS from **Open Studio desktop** on that page, as `iris-studio://pair/<code>`.

The code for this is in `app/lib/server`:

- `server_connection.dart` keeps one connection to a server. It tries the relay and the direct address together, checks the signature of the server before it sends a secret, and connects again after a break. `relay_transport.dart` and `direct_transport.dart` are the two ways. The sockets and requests below them are in `web/web/transports.dart` and `desktop/lib/transports.dart`.
- `server_hub.dart` holds all paired servers. The browser stores them in its local storage, or for one tab in its session storage. The desktop app stores them in `iris-servers.json` in the app data, which only the user can read.
- `pack_transfer.dart` reads the files of a pack and sends changes, in pieces that go on after a break.
- `server_draft.dart` compares the last common state, the draft and the server. `server_follow.dart` takes in what only the server changed, names what both changed and applies.

`cd app && dart test` runs all of it against a server in memory. The browser checks have a server behind a relay in `tool/fake-iris.cjs`, without a port:

```sh
node tool/connect.cjs && node tool/server-ids.cjs && node tool/mods.cjs
(cd desktop && flutter test test/server_pages_test.dart test/server_apply_test.dart test/transports_test.dart test/server_file_test.dart)
```

To try a real server, use a disposable one with Iris and an authoring pack, open the link of `iris editor pair` from its console, and forget the server in Studio when you are done. A server without a relay is reached at its own address, which has to be HTTPS unless it is on the same computer. The [guide](https://github.com/VolmitSoftware/docs/blob/master/iris/studio.md) lists the settings.

## Verify a visual project from Blank

Set `IRIS_MODEL` to a valid local IOB file. This exercise uses the visual controls to build a dimension, save the ZIP, reopen the local draft and generate terrain with Iris. The second check compiles the exported pack and reopens it for generation.

```sh
IRIS_FROM_BLANK=1 IRIS_WEB_ROOT=build/hosting IRIS_MODEL=/path/to/model.iob node tool/browser.cjs
tool/verify-export.sh
(cd desktop && dart run check_export.dart browser)
```

## Rebuild the template library

The bundled `app/lib/assets/landscapes.gz` adapts resources from [IrisDimensions Overworld](https://github.com/IrisDimensions/overworld) at `b6718ee465c3b54d2fae1576cac557c71dd7a305`, [Underworld](https://github.com/IrisDimensions/underworld) at `50d331a2cb547b499803469b0e061f4946bb4ae8` and [End](https://github.com/IrisDimensions/end/tree/e981f17169e8a9e64b1056a22aca96e0dfec081f). All three provide the [same public-domain dedication](IrisDimensions-license.txt). Normal builds use the checked-in archive and need none of the source packs.

To regenerate, put those checkouts under a common directory as `overworld`, `underworld` and `end`. The surface landmarks of the first two come from older commits: Overworld [e7f6758c](https://github.com/IrisDimensions/overworld/tree/e7f6758c961618157935528865403151bc387820) in `landmarks/overworld` and Underworld [12a92ec1](https://github.com/IrisDimensions/underworld/tree/12a92ec113f930f859ad0ee6000bf86dedfcf6d4) in `landmarks/underworld`. The selection in `app/tool/landscapes.dart` lists the climate, surface biomes, sea, shore and cave biomes for each region. Each region also takes the generated structures its climate places in the pack. The compiler follows schema references, selects representative fixed models and includes biome spawners, linked entities and the fallback container loot table. It omits recursive biome pools, fixed structures and deposits that require the full biome catalog. The wizard scales deposit heights to the build limits. It keeps the packs in separate namespaces. The wizard copies selected resources into a self-contained project. The End regions keep the density expressions of their pack, so they need its build limits.

```sh
(cd app && dart run tool/landscapes.dart /path/to/IrisDimensions)
(cd desktop && dart run check_foundations.dart --samples)
(cd app && dart run tool/samples.dart)
(cd desktop && dart run check_regions.dart --write)
(cd app && dart run tool/gallery.dart && dart test test/landscapes_test.dart test/region_test.dart test/gallery_test.dart)
```

The wizard’s optional surface landmarks use separate copies of 47 models in 21 structures, each a `site` layout. The catalog builder expands undersized model bounds while keeping the original block and tile data. Run `cd desktop && dart run check_landmarks.dart` to compile the sets and plan each one. Run `node tool/landmarks.cjs` from the repository root against a staged web build to exercise selection, rotation, mixed sources and export.

The sample builder uses the bundled engine at seed 1337. `app/tool/showcase.dart` lists the chunks whose towns, rivers or sea caves belong in the pictures. Name foundations after `--samples`, `samples.dart` or `--write` to rebuild only those. Each of the 14 foundations has a 32 × 32 chunk region in `app/lib/assets/regions/`. The browser loads a region when someone presses its picture. `app/lib/assets/samples/` holds 119 individual chunk samples in one bundle per foundation. `tool/gallery.dart` draws the resting pictures and thumbnails in `app/lib/assets/stills/` with the region renderer and writes `app/lib/gallery_data.dart`. It needs `cwebp`. These previews stay outside authoring exports. Regenerate all three after changing a foundation, and the pictures after changing the region renderer or its camera. Run `cd desktop && dart run check_regions.dart standard overworld` to compare the engine’s regions with standalone chunks without replacing the bundled files.

## Updating offline data

The pictures of blocks and items come from Mojang. The desktop app and the browser build read only the parts of the Minecraft Java Edition client download that hold their textures, models and item definitions, not the whole JAR. `app/lib/assets/media.gz` lists those byte ranges with their SHA-256 for one Minecraft version. The desktop app caches the ranges in its application support directory. The browser caches them in their own IndexedDB database. Command-line tools and tests cache them in `.cache/mojang`, which is ignored by Git. Studio opens without them and draws plain colors until they arrive. If Mojang is unreachable, Studio tries again by itself, after five seconds at first and every five minutes later. **Textures offline** in the footer tries at once, and the desktop app also accepts a resource pack ZIP there. Never commit or bundle Mojang files. `tool/pin.sh` writes the index for a new Minecraft version with `cd app && dart run tool/mojang_index.dart`. Run `cd desktop && dart run check_textures.dart` to check cache and selection behavior offline.

`app/lib/item_models.dart` draws an item from its definition in `items/`, as the game does in an inventory slot. `cd app && dart run tool/check_items.dart /path/to/pack` lists every item of the game and of the pack’s loot, equipment and drops that has no picture. Add `--sheets=FOLDER` before the pack to save them all as pictures.

`app/lib/assets/land.gz` is for reading mods and datapacks. It lists where the biomes, features, structures and tags of the game lie in the same client download, with their SHA-256, and holds no file of Minecraft. It also holds the block and biome tags that the mod loaders share, such as `c:is_hot`. They come from [NeoForge](https://github.com/neoforged/NeoForge) under the [LGPL 2.1](https://github.com/neoforged/NeoForge/blob/HEAD/LICENSE.txt). `tool/mojang_index.dart` writes this file too. When Minecraft changes, set `neoforgeVersion` in `app/tool/land_index.dart` to a release for it.

Settings, options, registries, defaults, limits and noise come from Iris. `tool/data.sh` runs `:probe:studioData` in the Iris checkout, checks the resulting `iris.zip` and writes files that Git ignores:

- `app/lib/assets/iris/editor.gz` holds the schemas, registries and option lists. `app/lib/assets/iris/shapes.gz` holds the blockstates and models that Iris draws blocks with, the usual state and the tints of each block, and the credits and GPL license of the shapes. It contains no textures. Studio draws a block with the model of the game first and with the shape of Iris when the game has none.
- `app/lib/iris_options.dart` holds the short lists that code needs, such as curve shapes and map tiles.
- `app/lib/iris_values.dart` holds every scalar default and limit as a constant, grouped by Iris class. If Iris renames or removes a setting that Studio uses, Studio no longer compiles.
- `app/lib/iris_tiles.dart` holds the block entity of each block and the number types of its tile data, for schematics.
- `app/lib/iris_release.dart` holds the versions.
- `build/iris/` holds the whole export. The browser build ships the noise code of Iris from `browser/`, and the desktop app asks its Iris process instead. Tests compare the expressions and validation of Studio with the results in `golden/`.

Never copy a list, a default or a limit from Iris into Dart. If something is missing, add it to the `probe` module of Iris. `cd app && dart test` fails when a text setting has neither options nor the `x-free-text` mark, and when Studio does not handle an exported value.

`tool/bundles.py` packs the other app data. It reads a folder or a ZIP and writes one gzip stream. The atlas tests render the usual state of every block with the vanilla textures.

`tool/assemblies.py` packs the structure templates made of saved objects (Sunken vaults, Cloister, Keep over crypts). It reads a folder with their `structures`, `objects` and `doors` and writes `app/lib/assets/assemblies.gz`:

```sh
python3 tool/assemblies.py /path/to/folder
```

The project model preserves original bytes for untouched files. Editing a JSON resource serializes that document again. The web client uses IndexedDB and browser storage limits apply. Export a ZIP for a portable copy. Local validation checks common references and height settings. Test generation with the target Iris version before using an export in a world.

## Documentation

The guide is the section `iris/studio` of the [docs repository](https://github.com/VolmitSoftware/docs). Keep a checkout of it as `docs` in a folder above this one, or name its folder in `IRIS_DOCS`. Change it together with Studio.

`80-settings.md`, `90-controls.md` and everything in `settings/` are generated from the Iris data and the source of the app. Do not edit them by hand. Run `tool/data.sh` first, then

```sh
dart --packages=app/.dart_tool/package_config.json tool/docs/reference.dart
dart --packages=app/.dart_tool/package_config.json tool/docs/reference.dart --check
```

The first command writes the pages, the second only reports pages that are not current. Texts for settings are in `tool/docs/reference.json`, texts for buttons and fields in `tool/docs/reference.controls.json`. The generator lists every setting or control without a text, and every control text that is left over. `tool/pin.sh` runs it after it has moved the submodule.

The scenes in `tool/docs/scenes` film all clips and pictures. Filming needs Node with Playwright and sharp, Chromium, ffmpeg and a web build in `build/hosting`.

```sh
tool/web.sh && python3 tool/hosting.py
node tool/docs/film.cjs first/create   # scenes with this in their name
node tool/docs/film.cjs                # all scenes
```

The results are in `build/film`. Look at them, then copy the `.webm` and `.webp` files to the same paths in `docs/iris-assets/studio`. The README of the docs repository explains how to upload them. A scene with `after` opens the pack that another scene saved, so film that one first. `IRIS_FILM_PLACES` sets how many scenes one computer films at a time, half its threads otherwise.

The `server/` scenes show the desktop app and a paired server. On macOS or Linux, `tool/docs/apps.cjs` prepares both. It needs Flutter, the engine, `unzip` and [ServerMultiplexor](https://github.com/VolmitSoftware/ServerMultiplexor) in a folder above this one or in `IRIS_MULTIPLEXOR`, with this version of Iris as `iris.jar` in its plugin drop-ins, or in the file that `IRIS_JAR` names. Ports 25671 and 25672 must be free.

```sh
tool/engine.sh && node tool/docs/apps.cjs draw   # pictures of the app, or name some: draw live checks
node tool/docs/apps.cjs start                    # creates the server, after draw
node tool/docs/film.cjs server/
node tool/docs/apps.cjs stop                     # stops and deletes the server
```

The town scenes in `wild/` show the desktop app too, and need no server. Save their pack and draw them first. `wild/project` also saves `wild-builds.zip`, the download of the page, in `.cache/film/packs`. Copy it to `docs/iris-assets/packs`.

```sh
node tool/docs/film.cjs wild/project
node tool/docs/apps.cjs draw toadstool-town pagoda-city witch-fort
node tool/docs/film.cjs wild/
```

To add a page, write `docs/iris/studio/NN-name.md`, link it from `iris/studio.md` and add its scenes. A new row in the sidebar also needs its page under `views` in `tool/docs/reference.json`.

```sh
(cd app && dart test test/reference_test.dart test/docs_test.dart)
(cd ../docs && node tools/check-doc-links.mjs && node --test tools/tests/heading-anchors.test.cjs)
```

The tests run with all others and say what to do when a row of the sidebar, a design step, a generated page, a clip or a picture is missing. Without the docs repository, `docs_test.dart` is skipped.

## Build workflow

Every push builds the website and the macOS, Windows and Linux applications. Put `[dont build]` in the commit message to skip it. `[skip build]` and `[no build]` work too. Only the last commit of a push counts.

After the builds, the browser checks and the engine check pass, a draft GitHub release receives all five files. Its tag is `<Iris version>-<run>.<attempt>`. Its notes name the Iris commit and the VolmLib version. Firebase Hosting then deploys the website archive from that release. `master` goes to the live site. Other branches get a preview channel that expires after seven days.

A build of `master` always runs to the end. The next push waits for it, and a later one takes the waiting place. On other branches a push stops the build before it.

The engine job builds the Iris of the submodule with the published VolmLib version that Iris names. The other jobs use its engine and its `iris.zip`. The deployment signs in with the `FIREBASE_SERVICE_ACCOUNT` repository secret. The applications have no platform certificate, so macOS and Windows warn on first launch.

Set `IRIS_MODEL` to a local `.iob` path when running the browser check to import a fixed model and place it as a structure. The ordinary check includes terrain, additional regions and biomes, block states, caves, trees, hydrology, entities, spawners and loot.

## Deploy the website by hand

The default Firebase project is `iris-dimension-studio`. Build the static client with `tool/web.sh` and stage the public files under `build/hosting` with `python3 tool/hosting.py`. Open its `index.html` directly to review it offline. `firebase deploy --only hosting` publishes whatever is staged there and does not rebuild it. Files under `static/` carry a hash of their contents and stay cached for a year. `index.html` and `packages/` are checked on every visit.

Keep `service-account.json` at the ignored repository root with owner-only permissions. The build and browser do not use it.
