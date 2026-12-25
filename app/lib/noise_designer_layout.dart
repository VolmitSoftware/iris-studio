import 'dart:math' as math;

import 'noise_designer.dart';

typedef Spot = ({double x, double y});

/// The measures of a node at zoom 1.
abstract final class NodeBox {
  static const double width = 172, header = 24, row = 20, picture = 60, pad = 7;

  static int rows(Design design, int id) => id == Design.output ? 1 : design[id].kind.ports.length;
  static double heightOf(Design design, int id) =>
      header + pad + math.max(rows(design, id) * row, picture) + pad;

  /// Where a wire enters [port], from the top left corner of the node.
  static Spot input(int port) => (x: 0, y: header + pad + row * (port + .5));
  static const Spot output = (x: width, y: header / 2);
}

const double _across = 48, _below = 18;

/// Places for all nodes: the result on the right, the noises on the left, and
/// what the result does not use below them.
Map<int, Spot> arrange(Design design) {
  final Map<int, int> columns = <int, int>{Design.output: 0};
  // A node stands left of everything that uses it.
  int column(int id) => columns[id] ??= design
      .usesOf(id)
      .fold(-1, (int most, (int, int) use) => math.max(most, column(use.$1))) + 1;
  design.nodes.keys.forEach(column);
  final Map<int, Spot> used = _place(design, columns, <int>{Design.output, ...design.used});
  final Map<int, Spot> loose = _place(design, columns, design.nodes.keys.toSet().difference(design.used));
  double bottom = 0;
  for (final MapEntry<int, Spot> place in used.entries) {
    bottom = math.max(bottom, place.value.y + NodeBox.heightOf(design, place.key) + 2 * _below);
  }
  final double above = loose.values.fold(0, (double least, Spot spot) => math.min(least, spot.y));
  final Map<int, Spot> places = <int, Spot>{
    ...used,
    for (final MapEntry<int, Spot> place in loose.entries)
      place.key: (x: place.value.x, y: place.value.y - above + bottom),
  };
  final double left = places.values.map((Spot spot) => spot.x).reduce(math.min);
  final double top = places.values.map((Spot spot) => spot.y).reduce(math.min);
  return places.map((int id, Spot spot) => MapEntry<int, Spot>(id, (x: spot.x - left, y: spot.y - top)));
}

/// Places [ids] in their columns, each next to what uses it.
Map<int, Spot> _place(Design design, Map<int, int> columns, Set<int> ids) {
  final Map<int, Spot> places = <int, Spot>{};
  final List<int> filled = <int>{for (final int id in ids) columns[id]!}.toList()..sort();
  for (final int at in filled) {
    final List<({int id, double wish})> nodes = <({int id, double wish})>[];
    for (final int id in ids.where((int id) => columns[id] == at)) {
      double sum = 0;
      int count = 0;
      for (final (int user, int port) in design.usesOf(id)) {
        final Spot? place = places[user];
        if (place == null) continue;
        sum += place.y + NodeBox.input(port).y - NodeBox.output.y;
        count++;
      }
      nodes.add((id: id, wish: count == 0 ? 0 : sum / count));
    }
    nodes.sort((({int id, double wish}) a, ({int id, double wish}) b) => a.wish == b.wish ? a.id - b.id : a.wish.compareTo(b.wish));
    final List<double> tops = _spread(<double>[for (final ({int id, double wish}) node in nodes) node.wish], <double>[
      for (final ({int id, double wish}) node in nodes) NodeBox.heightOf(design, node.id) + _below,
    ]);
    for (final (int i, ({int id, double wish}) node) in nodes.indexed) {
      places[node.id] = (x: -at * (NodeBox.width + _across), y: tops[i]);
    }
  }
  return places;
}

/// Moves boxes apart, each as little as possible from where it wants to be.
List<double> _spread(List<double> wishes, List<double> heights) {
  final List<({int first, double sum, double height, int count})> groups = <({int first, double sum, double height, int count})>[];
  double top(({int first, double sum, double height, int count}) group) => group.sum / group.count;
  for (int i = 0; i < wishes.length; i++) {
    ({int first, double sum, double height, int count}) group = (first: i, sum: wishes[i], height: heights[i], count: 1);
    while (groups.isNotEmpty && top(groups.last) + groups.last.height > top(group)) {
      final ({int first, double sum, double height, int count}) before = groups.removeLast();
      group = (
        first: before.first,
        sum: before.sum + group.sum - before.height * group.count,
        height: before.height + group.height,
        count: before.count + group.count,
      );
    }
    groups.add(group);
  }
  final List<double> tops = <double>[];
  for (final ({int first, double sum, double height, int count}) group in groups) {
    double at = top(group);
    for (int i = 0; i < group.count; i++) {
      tops.add(at);
      at += heights[group.first + i];
    }
  }
  return tops;
}

/// What is under the pointer: a node, one of its sockets, or the wire that
/// ends in [port] of [node]. The socket of an output has no port.
typedef NodeHit = ({int node, int? port, bool socket});

NodeHit? nodeAt(Design design, Map<int, Spot> places, Map<(int, int), List<Spot>> wires, Spot at, double reach) {
  NodeHit? socket;
  double nearest = reach * reach;
  void near(Spot place, Spot offset, NodeHit hit) {
    final double dx = place.x + offset.x - at.x, dy = place.y + offset.y - at.y;
    if (dx * dx + dy * dy > nearest) return;
    nearest = dx * dx + dy * dy;
    socket = hit;
  }

  NodeHit? body;
  for (final MapEntry<int, Spot>(key: int id, value: Spot place) in places.entries) {
    if (id != Design.output) near(place, NodeBox.output, (node: id, port: null, socket: true));
    for (int port = 0; port < NodeBox.rows(design, id); port++) {
      near(place, NodeBox.input(port), (node: id, port: port, socket: true));
    }
    if (at.x >= place.x && at.x <= place.x + NodeBox.width && at.y >= place.y && at.y <= place.y + NodeBox.heightOf(design, id)) {
      body = (node: id, port: null, socket: false);
    }
  }
  if (socket ?? body case final NodeHit hit) return hit;
  for (final MapEntry<(int, int), List<Spot>>(key: (int node, int port), value: List<Spot> points) in wires.entries) {
    for (int i = 1; i < points.length; i++) {
      final Spot a = points[i - 1], b = points[i];
      if (at.x >= math.min(a.x, b.x) - reach && at.x <= math.max(a.x, b.x) + reach &&
          at.y >= math.min(a.y, b.y) - reach && at.y <= math.max(a.y, b.y) + reach) {
        return (node: node, port: port, socket: false);
      }
    }
  }
  return null;
}

typedef Box = ({double left, double top, double right, double bottom});

/// The corners of a wire that goes around the boxes in its way.
List<Spot> route(Spot from, Spot to, List<Box> boxes, {int lane = 0}) {
  final double out = from.x + 14, into = to.x - 14 - lane * 7;
  bool free(double x0, double y0, double x1, double y1) {
    final double left = math.min(x0, x1), right = math.max(x0, x1), top = math.min(y0, y1), bottom = math.max(y0, y1);
    return boxes.every((Box box) => right <= box.left || left >= box.right || bottom <= box.top || top >= box.bottom);
  }

  if (into >= out) {
    if (free(from.x + 1, from.y, into, from.y) && free(into, from.y, into, to.y)) {
      return _corners(<Spot>[from, (x: into, y: from.y), (x: into, y: to.y), to]);
    }
    if (free(out, from.y, out, to.y) && free(out, to.y, to.x - 1, to.y)) {
      return _corners(<Spot>[from, (x: out, y: from.y), (x: out, y: to.y), to]);
    }
  }
  double? best;
  double cost(double y) => (y - from.y).abs() + (y - to.y).abs();
  for (final Box box in boxes) {
    for (final double y in <double>[box.top - 9 - lane * 3, box.bottom + 9 + lane * 3]) {
      if (best != null && cost(y) >= cost(best)) continue;
      if (free(math.min(out, into), y, math.max(out, into), y) && free(out, from.y, out, y) && free(into, y, into, to.y)) {
        best = y;
      }
    }
  }
  final double y = best ?? (into >= out ? from.y : (from.y + to.y) / 2);
  return _corners(<Spot>[from, (x: out, y: from.y), (x: out, y: y), (x: into, y: y), (x: into, y: to.y), to]);
}

/// Leaves out the points where a line goes straight on.
List<Spot> _corners(List<Spot> points) {
  final List<Spot> corners = <Spot>[points.first];
  for (int i = 1; i < points.length; i++) {
    final Spot point = points[i], before = corners.last;
    if (point == before) continue;
    if (i < points.length - 1) {
      final Spot after = points.skip(i + 1).firstWhere((Spot next) => next != point, orElse: () => point);
      if (before.x == point.x && point.x == after.x || before.y == point.y && point.y == after.y) continue;
    }
    corners.add(point);
  }
  return corners;
}
