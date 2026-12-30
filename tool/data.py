"""Check the archive that Iris builds for Studio and write what Studio reads.

    python3 tool/data.py <iris.zip>
"""
from hashlib import sha256
import json
from pathlib import Path
import re
import sys

from bundles import pack, read_source

root = Path(__file__).resolve().parents[1]
WRITTEN = "Written by tool/data.py."
RESERVED = {"abstract", "assert", "break", "case", "catch", "class", "const", "continue", "default", "do", "else",
            "enum", "extends", "false", "final", "finally", "for", "if", "in", "is", "new", "null", "rethrow",
            "return", "static", "super", "switch", "this", "throw", "true", "try", "var", "void", "while", "with"}


def load(source):
    files = read_source(source)
    manifest = json.loads(files.pop("manifest.json"))
    listed = manifest["entries"]
    if listed != {name: sha256(data).hexdigest() for name, data in files.items()}:
        raise SystemExit(f"Damaged Iris data: {source}")
    return manifest, files


def write(path, data):
    """Leave an equal file alone, so that nothing is built again for it."""
    if not path.is_file() or path.read_bytes() != data:
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_bytes(data)


def compact(value):
    return json.dumps(value, ensure_ascii=False, separators=(",", ":")).encode()


def slim(node):
    """Drop what x-doc and x-options already say, and what only a schema validator reads."""
    if isinstance(node, list):
        return [slim(value) for value in node]
    if not isinstance(node, dict):
        return node
    drop = {"$schema", "$id"}
    if "x-doc" in node:
        drop.add("description")
    if "x-options" in node:
        drop.add("enum")
        if not node.get("$ref", "").startswith("#/definitions/oneof-enum-"):
            drop.add("$ref")
    return {key: value if key == "default" else
            {name: slim(setting) for name, setting in value.items()} if key == "properties" else slim(value)
            for key, value in node.items() if key not in drop}


def schemas(document):
    document = slim(document)
    used, waiting = set(), [document["types"]]
    while waiting:
        node = waiting.pop()
        if isinstance(node, dict):
            if isinstance(node.get("$ref"), str):
                name = node["$ref"].removeprefix("#/definitions/")
                if name not in used:
                    used.add(name)
                    waiting.append(document["definitions"][name])
            waiting.extend(node.values())
        elif isinstance(node, list):
            waiting.extend(node)
    definitions = document["definitions"]
    return {"types": document["types"], "definitions": {name: definitions[name] for name in definitions if name in used}}


def dart(value):
    if isinstance(value, bool):
        return "true" if value else "false"
    if isinstance(value, str):
        return "'" + re.sub(r"(['$\\])", r"\\\1", value).replace("\n", "\\n") + "'"
    if isinstance(value, list):
        return f"<dynamic>[{', '.join(map(dart, value))}]"
    if isinstance(value, dict):
        return "<String, dynamic>{" + ", ".join(f"{dart(name)}: {dart(item)}" for name, item in value.items()) + "}"
    return repr(value)


def short(value):
    """Write whole numbers of nested values as a pack does, 24 and not 24.0."""
    if isinstance(value, dict):
        return {name: short(item) for name, item in value.items()}
    if isinstance(value, list):
        return [short(item) for item in value]
    return int(value) if isinstance(value, float) and value.is_integer() else value


def constant(name, value):
    if not re.fullmatch(r"[A-Za-z][A-Za-z0-9_]*", name) or name in RESERVED:
        raise SystemExit(f"Unusable constant: {name}")
    kinds = {bool: "bool", int: "int", float: "double", str: "String", dict: "Map<String, dynamic>"}
    if isinstance(value, list):
        entries = {kinds[type(item)] for item in value}
        entry = "num" if entries <= {"int", "double"} else entries.pop() if len(entries) == 1 else "dynamic"
        return f"const List<{entry}> {name} = <{entry}>[{', '.join(map(dart, short(value)))}];"
    return f"const {kinds[type(value)]} {name} = {dart(short(value) if isinstance(value, dict) else value)};"


def release(manifest):
    """Constants, because the version is needed before any app data loads."""
    lines = [f"/// The Iris that this Studio was built from. {WRITTEN}"]
    for name in ("irisVersion", "minecraftVersion", "irisCommit"):
        value = manifest[name]
        if not re.fullmatch(r"[0-9A-Za-z.+-]+", value):
            raise SystemExit(f"Unusable {name}: {value}")
        lines.append(constant(name, value))
    version = manifest["dataVersion"]
    if not isinstance(version, int) or version < 1:
        raise SystemExit(f"Unusable dataVersion: {version}")
    lines += ["", "/// The world data version of that Minecraft.", constant("dataVersion", version)]
    return ("\n".join(lines) + "\n").encode()


def fields_of(node):
    """The settings of an object, also where a snippet or a plain value can stand for it."""
    found = dict(node.get("properties", {}))
    for form in node.get("anyOf", []):
        found |= {name: setting for name, setting in fields_of(form).items() if name not in found}
    return found


def settings_of(document, owners):
    """Each setting of each class with its rule."""
    short_names = {owner.lower(): owner for owner in owners}
    roots = [(node["$id"].rsplit("/", 1)[-1].removesuffix(".json"), node) for node in document["types"].values()]
    roots += [(name.rsplit("-", 1)[-1], node) for name, node in document["definitions"].items()
              if name.startswith("obj-")]
    for name, node in roots:
        if name in short_names:
            for setting, rule in fields_of(node).items():
                yield short_names[name], setting, rule


def ranges_of(document, owners):
    """The numbers that each setting takes, by class: the ends, and each one where only some are allowed."""
    found = {}
    for owner, setting, rule in settings_of(document, owners):
        rule = next((form for form in (rule, *rule.get("anyOf", []), *rule.get("oneOf", [])) if "minimum" in form or "maximum" in form), {})
        if rule:
            low, high = (dart(short(rule[end])) if end in rule else f"double.{other}"
                         for end, other in (("minimum", "negativeInfinity"), ("maximum", "infinity")))
            numbers = found.setdefault(owner, {})
            numbers[f"{setting}Range"] = f"const ({{num min, num max}}) {setting}Range = (min: {low}, max: {high});"
            if "enum" in rule:
                numbers[f"{setting}Values"] = constant(f"{setting}Values", rule["enum"])
    return found


def values(defaults, limits, schemas, curves):
    """A property that Iris renames or removes breaks the build here. An object or list that is empty has no constant."""
    limits = dict(limits)
    ranges = limits.pop("hydrologyRanges")
    numbers = ranges_of(schemas, defaults)
    # A setting without a default can still stand for a number when it is left out.
    for owner, setting, rule in settings_of(schemas, defaults):
        if isinstance(rule.get("x-unset"), (int, float)):
            defaults[owner][setting] = float(rule["x-unset"])
    defaults = defaults | {f"Curve{shape['id'].title()}": {value["name"]: float(value["default"])
                                                          for value in shape["parameters"]} for shape in curves}
    curve = next(form for form in schemas["definitions"]["procedural-value"]["anyOf"] if "shape" in form.get("required", []))
    defaults["CurveValue"] = {name: rule["default"] for name, rule in curve["properties"].items() if "default" in rule}
    lines = [f"// {WRITTEN}", "// ignore_for_file: constant_identifier_names"]
    for owner in sorted(defaults.keys() | limits.keys()):
        fields = [*defaults.get(owner, {}).items(), *limits.get(owner, {}).items()]
        fields = [(name, value) for name, value in fields if value not in ({}, [])]
        if len(fields) != len(dict(fields)):
            raise SystemExit(f"{owner} has a default and a limit with one name")
        if fields:
            lines += ["", f"abstract final class {owner} {{"]
            lines += [f"  static {constant(name, value)}" for name, value in fields]
            lines += [f"  static {line}" for line in numbers.get(owner, {}).values()]
            lines.append("}")
    record = "({bool whole, bool allowsZero, num minimum, num maximum})"
    lines += ["", "/// The number pairs of a dimension's hydrology, with their defaults.",
              f"const Map<String, {record}> hydrologyRanges = <String, {record}>{{"]
    for path, rule in ranges.items():
        pair = defaults["IrisHydrology"]
        for key in path.split("."):
            pair = pair[key]
        minimum, maximum = pair
        lines.append(f"  {dart(path)}: (whole: {dart(rule['whole'])}, allowsZero: {dart(rule['allowsZero'])},"
                     f" minimum: {dart(minimum)}, maximum: {dart(maximum)}),")
    lines.append("};")
    return ("\n".join(lines) + "\n").encode()


def color(text):
    return f"0x{int(text[1:], 16):06x}"


def resting(blocks):
    """The blocks that turn toward what they rest on, by the states they can take for it."""
    kinds = {}
    for name, states in blocks.items():
        taken = [side for side in ("up", "down", "east", "west", "south", "north") if "false" in states.get(side, [])]
        taken += [state for state in ("hanging", "tip") if state in states]
        taken += [f"facing={side}" for side in states.get("facing", [])]
        if taken:
            kinds.setdefault(tuple(taken), []).append(name)
    return kinds


def options(document, blocks):
    """The short lists that Studio needs before its app data and in its workers."""
    lines = [f"// {WRITTEN}", "// ignore_for_file: constant_identifier_names", "import 'iris_data.dart';",
             "", "/// The values of each choice, in the order of Iris.", "abstract final class IrisEnums {"]
    lines += [f"  static {constant(name, [value['id'] for value in choices])}"
              for name, choices in document["enums"].items()]
    lines.append("}")

    def add(doc, kind, name, rows):
        lines.extend(["", f"/// {doc}", f"const List<{kind}> {name} = <{kind}>[", *(f"  {row}," for row in rows), "];"])

    # A tile type without a label is not offered by Iris either.
    add("The maps that Iris draws.", "MapTile", "mapTiles", (
        f"MapTile({dart(tile['id'])}, {dart(tile['label'])}, {dart(tile['description'])}, {dart(tile['group'])})"
        for tile in document["mapTileTypes"] if "label" in tile))

    def group(doc, name, kind, entries):
        names = [re.sub("_([a-z])", lambda match: match[1].upper(), entry.lower()) for entry, _ in entries]
        if (RESERVED | {"values"}) & set(names) or not all(re.fullmatch("[a-z][a-zA-Z]*", name) for name in names):
            raise SystemExit(f"Unusable constants: {names}")
        lines.extend(["", f"/// {doc}", f"abstract final class {name} {{",
                      *(f"  static const {kind} {name} = {kind}({value});" for name, (_, value) in zip(names, entries)),
                      f"  static const List<{kind}> values = <{kind}>[{', '.join(names)}];", "}"])

    group("The water on the river map, with the colours of Iris.", "HydrologyFeatures", "HydrologyFeature", [
        (kind["id"], f"{dart(kind['id'])}, {kind['code']}, {color(kind['color'])}")
        for kind in document["hydrologyFeatures"] if kind["mapped"]])
    group("The colours of a noise picture.", "NoisePalettes", "NoisePalette", [
        (palette["id"], f"{dart(palette['label'])}, {palette['minimum']!r}, {palette['maximum']!r},"
                        f" <int>[{', '.join(map(color, palette['stops']))}], {color(palette['invalid'])}")
        for palette in document["noisePalettes"]])
    add("The sides of a block.", "IrisDirection", "irisDirections", (
        f"IrisDirection({dart(side['id'])}, {side['x']}, {side['y']}, {side['z']})" for side in document["directions"]))
    add("The curves of a procedural value.", "CurveShape", "curveShapes", (
        "CurveShape({}, <String, double>{{{}}})".format(dart(shape["id"]), ", ".join(
            f"{dart(value['name'])}: {float(value['default'])!r}" for value in shape["parameters"]))
        for shape in document["curveShapes"]))
    add("The shapes of a procedural part.", "PartShape", "partShapes", (
        f"PartShape({dart(shape['id'])}, built: {dart(shape['built'])}, copies: {dart(shape['copy'] is not None)},"
        f" needsCopy: {dart(shape['copy'] == 'required')}, roles: <String>[{', '.join(map(dart, shape['roles']))}])"
        for shape in document["partShapes"]))
    add("The ways to hold a hand.", "HandPose", "handPoses", (
        "HandPose({}, pair: {}, partner: {}, numbers: <String, List<num>>{{{}}})".format(
            dart(pose["id"]), dart(pose["pair"]), dart(pose["partner"]), ", ".join(
                f"{dart(name)}: <num>[{', '.join(map(dart, short(value if isinstance(value, list) else [value])))}]"
                for name, value in pose["numbers"].items()))
        for pose in document["handPoses"]))
    add("The roles that built parts paint with.", "BuildRole", "buildRoles", (
        "BuildRole({}{})".format(dart(role["id"]), "".join(
            f", {name}: {dart(role[name])}" for name in ("next", "block", "protectsAccess") if role[name] is not None))
        for role in document["buildRoles"]))
    add("The roles that layouts paint with themselves.", "LayoutRoles", "layoutRoles", (
        f"LayoutRoles({dart(entry['setting'])}, <String>[{', '.join(map(dart, entry['roles']))}])"
        for entry in document["layoutRoles"]))
    for doc, name in (
            ("The blocks that carry others on every side.", "wholeBlocks"),
            ("The blocks that need something to hold on to.", "fastenedBlocks"),
            ("Those of them that leaves carry.", "clingingBlocks"),
            ("Those of them that the end of a post carries.", "standingBlocks"),
            ("The posts.", "postBlocks"),
            ("The blocks that stand or lie along an axis.", "axisBlocks"),
            ("The whole blocks that fences, walls and panes do not join.", "joinRefusingBlocks"),
            ("The blocks that a wall keeps its post under.", "wallPostBlocks"),
            ("The blocks that raise the sides of a wall by their looks.", "wallSideBlocks"),
            ("The ground of a chorus plant.", "chorusSoilBlocks"),
            ("The fences that join each other. The rest join their own kind.", "woodenFences")):
        if name not in document:
            raise SystemExit(f"The Iris data has no {name}. Build it with an Iris that exports it: ./gradlew :probe:studioData")
        add(doc, "String", name, map(dart, document[name]))

    def words(names):
        return f"<String>[{', '.join(map(dart, names))}]"

    add("The blocks that carry others on some sides.", "PartlyWhole", "partlyWhole", (
        "PartlyWhole(<String, String>{{{}}}, <String, List<String>>{{{}}}, {})".format(
            ", ".join(f"{dart(name)}: {dart(value)}" for name, value in kind["usual"].items()),
            ", ".join(f"{dart(state)}: {words(sides)}" for state, sides in kind["sides"].items()), words(kind["blocks"]))
        for kind in document["partlyWhole"]))
    add("The blocks that Iris does not join to others.", "String", "unjoinedBlocks", map(dart, document["looseBlocks"]))
    add("The blocks that turn toward what they rest on.", "RestingBlocks", "restingBlocks", (
        f"RestingBlocks(<String>{{{', '.join(map(dart, states))}}}, <String>[{', '.join(map(dart, names))}])"
        for states, names in resting(blocks).items()))
    add("The folders of a pack and the files in them.", "ResourceType", "resourceTypes", (
        f"ResourceType({dart(kind['folder'])}, {dart(kind['extension'])})" for kind in document["resourceTypes"]))
    lines += ["", "/// The settings of a region that have to be empty once it takes its land from elsewhere.",
              f"const Set<String> replacedByLand = <String>{{{', '.join(map(dart, document['replacedByLand']))}}};",
              "", "/// The settings of a dimension that no region with land from elsewhere goes with, also not in one of its layers.",
              f"const Set<String> refusedBesideLand = <String>{{{', '.join(map(dart, document['refusedBesideLand']))}}};",
              "", "/// The settings of a site that a ground which stays as it is refuses.",
              f"const Set<String> laidOnLand = <String>{{{', '.join(map(dart, document['laidOnLand']))}}};"]
    add("The Minecraft versions that Iris exports for.", "String", "exportTargets", map(dart, document["exportTargets"]))
    add("What Iris exports.", "String", "exportModes", map(dart, document["exportModes"]))
    lines += ["", "/// How Iris exports unless told otherwise.",
              constant("defaultExportMode", document["exportMode"]),
              constant("defaultExportNamespace", document["exportNamespace"])]
    lines += ["", "/// The kind that a door leads to when nothing goes on from it.",
              constant("nowhereKind", document["nowhereKind"])]
    lines += ["", "/// The blocks that Minecraft renamed, with the name that Iris tries instead.",
              "const Map<String, String> renamedBlocks = <String, String>{"]
    lines += [f"  {dart(name)}: {dart(other)}," for name, other in document["renamedBlocks"].items()]
    lines.append("};")
    return ("\n".join(lines) + "\n").encode()


def engine(source):
    """The parts of the engine that Iris itself rewrites as Dart."""
    ignored = "constant_identifier_names, non_constant_identifier_names, prefer_initializing_formals, prefer_is_empty, unnecessary_this"
    return f"// {WRITTEN}\n// ignore_for_file: {ignored}\n".encode() + source


def tiles(document):
    """What turns the tile data of an object file into block entities."""
    entities = sorted((block, entity) for entity, blocks in document["blockEntities"].items() for block in blocks)
    lines = [f"// {WRITTEN}"]
    for name, about, rows in (("tileEntities", "The block entity of every block that has one.", entities),
                              ("tileNumbers", "The number type of the fields that have a fixed one.", document["numbers"].items())):
        lines += ["", f"/// {about}", f"const Map<String, String> {name} = <String, String>{{"]
        lines += [f"  {dart(key)}: {dart(value)}," for key, value in rows]
        lines.append("};")
    return ("\n".join(lines) + "\n").encode()


def placed_blocks(placed):
    """What Iris does to the blocks its decorators place."""
    groups = placed["walls"]
    record = "({bool manySided, Map<String, Map<String, String>> sides})"
    lines = ["", "/// The properties that Iris sets on a block that hangs on a wall, by the side of the wall.",
             f"const List<{record}> wallTurns = <{record}>["]
    for group in groups:
        sides = ", ".join(f"{dart(side)}: <String, String>{{{', '.join(f'{dart(name)}: {dart(value)}' for name, value in turned.items())}}}"
                          for side, turned in group["sides"].items())
        lines.append(f"  (manySided: {dart(group['manySided'])}, sides: <String, Map<String, String>>{{{sides}}}),")
    lines += ["];", "", "/// The entry of [wallTurns] for every block that a wall holds.",
              "const Map<String, int> wallBlocks = <String, int>{"]
    lines += [f"  {dart(block)}: {index}," for index, group in enumerate(groups) for block in group["blocks"]]
    lines.append("};")
    for name, key, about in (
            ("spikeBlocks", "spikes", "The blocks that Iris shapes along a stack."),
            ("doubleBlocks", "doubles", "The plants two blocks high."),
            ("looseBlocks", "loose", "The blocks and block states that hold neither rock nor water."),
            ("flowingBlocks", "flowing", "The fluids and the blocks that fall."),
            ("seatRock", "seatRock", "The rock that Iris fills in below the foot of an object."),
            ("seatTrunks", "seatTrunks", "The trunks that seat an object without rock at its foot."),
            ("seatOthers", "seatOthers", "The other blocks that seat an object on the rock.")):
        lines += ["", f"/// {about}", f"const Set<String> {name} = <String>{{"]
        lines += [f"  {dart(block)}," for block in placed[key]]
        lines.append("};")
    for name, key, about in (
            ("stemBlocks", "stems", "The block that Iris puts between the tip of a stack and its support."),
            ("underBlocks", "under", "The rock below the blocks that do not fill in themselves.")):
        lines += ["", f"/// {about}", f"const Map<String, String> {name} = <String, String>{{"]
        lines += [f"  {dart(block)}: {dart(other)}," for block, other in placed[key].items()]
        lines.append("};")
    return ("\n".join(lines) + "\n").encode()


def reads(document):
    """The properties that can change the ground of a world, by the folder of their files, and those that can change a cave."""
    def names(properties):
        return f"<String>{{{', '.join(map(dart, properties))}}}"

    lines = ["", "/// The properties of a file that the ground of a world comes from. Of other folders the whole file counts.",
             "const Map<String, Set<String>> worldReads = <String, Set<String>>{"]
    lines += [f"  {dart(folder)}: {names(properties)}," for folder, properties in document["world"].items()]
    lines += ["};", "", "/// The properties of a dimension that a cave on its own comes from.",
              f"const Set<String> caveReads = {names(document['cave'])};"]
    return ("\n".join(lines) + "\n").encode()


def shapes(files, states, tints):
    """The files that draw a block, by their path in a resource pack, with the credits and the license they need."""
    named = {name: compact(content) for name, content in files.items()}
    states = {name.removeprefix("minecraft:"): state for name, state in states.items()}
    return pack(dict(sorted((named | {
        "states.json": compact(states),
        "tints.json": tints,
        "CREDITS.txt": (root / "tool/shape-credits.txt").read_bytes(),
        "LICENSE.txt": (root / "LICENSE").read_bytes(),
    }).items())))


def main(source):
    manifest, files = load(source)
    parts = {name: json.loads(files[f"{name}.json"]) for name in ("schemas", "options", "defaults", "limits")}
    registries = json.loads(files["registries.json"])
    states = registries.pop("default_state")
    stacks = registries.pop("stack_size")
    outputs = {
        "app/lib/iris_release.dart": release(manifest),
        "app/lib/iris_values.dart": values(
            parts["defaults"], parts["limits"], parts["schemas"], parts["options"]["curveShapes"]),
        "app/lib/iris_options.dart": options(parts["options"], registries["block"])
        + placed_blocks(json.loads(files["placed-blocks.json"])) + reads(json.loads(files["browser/reads.json"])),
        "app/lib/iris_engine.dart": engine(files["engine.dart"]),
        "app/lib/iris_tiles.dart": tiles(json.loads(files["tiles.json"])),
        "app/lib/assets/iris/editor.gz": pack({
            "options.json": compact({"noiseStyles": parts["options"]["noiseStyles"]}),
            "registries.json": compact(registries),
            "schemas.json": compact(schemas(parts["schemas"])),
            "stacks.json": compact(stacks),
        }),
        "app/lib/assets/iris/shapes.gz": shapes(json.loads(files["shapes.json"]), states, files["tints.json"]),
    }
    # The tests compare Studio with these. tool/site.py takes the browser module from here.
    raw = {f"build/iris/{name}": data for name, data in files.items() if not name.startswith("noise/")}
    for path, data in (outputs | raw).items():
        write(root / path, data)
    for file in (root / "build/iris").rglob("*"):
        if file.is_file() and file.relative_to(root).as_posix() not in raw:
            file.unlink()
    print(f"Iris {manifest['irisVersion']}   Minecraft {manifest['minecraftVersion']}   {manifest['irisCommit'][:9]}")


if __name__ == "__main__":
    if len(sys.argv) != 2:
        raise SystemExit(__doc__)
    main(sys.argv[1])
