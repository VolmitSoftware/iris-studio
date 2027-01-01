import 'package:arcane_ui/arcane_ui.dart' show SlotRegistry;
import 'package:arcane_ui_flutter/arcane_ui_flutter.dart';
import 'package:flutter/widgets.dart' show Widget;
import 'package:iris_studio/choice_box.dart';
import 'package:iris_studio/noise_designer_sheet.dart';
import 'package:iris_studio/screen_part.dart';
import 'package:iris_studio/still.dart';
import 'package:iris_studio/surface.dart';

import 'choice_box.dart';
import 'drag_rows.dart';
import 'noise_sheet.dart';
import 'screen_part.dart';
import 'still.dart';
import 'surface.dart';

/// The parts of Studio that the desktop draws in its own way, in a window as in a test.
SlotRegistry<Widget> studioSlots() => nativeSlots()
  ..registerLayout(editorTabSlot, (tab, render) =>
      nativeEditorTab(tab, render(tab.child)))
  ..registerLayout(previewCanvasSlot, (canvas, render) =>
      NativePreviewCanvas(canvas.label, child: render(canvas.child)))
  ..registerLayout(choiceSlot, nativeChoices)
  ..registerLayout(settingsSlot, (settings, render) =>
      KeyArea(KeyArea.plain, render(settings)))
  ..registerLayout(startSlot, (start, render) => StartFocus(render(start.child), takes: start.takes))
  ..register(shadeSlot, NativeShade.new)
  ..registerLayout(partSlot, NativePart.new)
  ..registerLayout(noiseSheetSlot, (sheet, render) => nativeNoiseSheet(sheet, render(sheet.child)))
  ..registerLayout(dragRowsSlot, (rows, render) => NativeDragRows(rows, render(rows.child)))
  ..register(surfaceSlot, desktopSurface)
  ..register(pictureSlot, nativePicture)
  ..register(stillSlot, NativeStill.new)
  ..register(terrainSlot, NativeTerrain.new);