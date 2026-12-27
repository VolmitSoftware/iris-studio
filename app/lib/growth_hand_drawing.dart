part of 'recipes.dart';

typedef _HandCell = ({String role, double edge, double along, _Vector middle});

/// How a piece of a hand is painted: its role, where along the whole hand it
/// starts and ends, and how furrowed it is.
class _HandPaint {
  final String role;
  final double from, to, roughness;
  final int seed;
  const _HandPaint(this.role, this.from, this.to, this.roughness, this.seed);
  double along(double t) => (from + (to - from) * t).clamp(0, 1).toDouble();
}

/// What a piece is swept along. The ways across it are the shorter the wider it
/// is there, and its furrows go on from the piece before.
typedef _Tube = ({
  _Bone bone,
  double length,
  _Vector ahead,
  _Vector across,
  _Vector beside,
  double waist,
  double furrows,
});

/// The blocks of hands before they are placed, where later pieces paint over earlier ones.
class _HandCells {
  static const double _furrowWidth = .42, _furrowLength = 3.3, _furrowDepth = .5;
  static const double _mostFurrowed = 1 + _furrowDepth * .45;

  /// An arm is flatter than wide.
  static const double armWidth = 1.1, armDepth = .9;
  static const double _sliceOverlap = .8;

  static const List<_BlockPoint> _around = <_BlockPoint>[
    (1, 0, 0),
    (-1, 0, 0),
    (0, 0, 1),
    (0, 0, -1),
    (0, -1, 0),
    (0, 1, 0),
  ];

  final Growth growth;
  final Map<_BlockPoint, _HandCell> cells = <_BlockPoint, _HandCell>{};
  _HandCells(this.growth);

  void put(_BlockPoint at, String role, double edge, double along, _Vector middle) =>
      cells[at] = (role: role, edge: edge, along: along, middle: middle);

  void line(_Vector from, _Vector to, _HandPaint paint) => _walk(
    from,
    to,
    (_BlockPoint at, double t) => put(at, paint.role, 0, paint.along(t), from + (to - from).times(t)),
  );

  /// The blocks a straight line goes through, so that each shares a side with the one before it.
  static void _walk(_Vector from, _Vector to, void Function(_BlockPoint at, double t) step) {
    final (int x, int y, int z) = from.key;
    final (int endX, int endY, int endZ) = to.key;
    final List<int> block = <int>[x, y, z], end = <int>[endX, endY, endZ];
    final List<double> begin = <double>[from.x, from.y, from.z],
        way = <double>[to.x - from.x, to.y - from.y, to.z - from.z];
    double t = 0;
    while (true) {
      step((block[0], block[1], block[2]), t);
      int? next;
      double nearest = double.infinity;
      for (int axis = 0; axis < 3; axis++) {
        if (block[axis] == end[axis]) continue;
        final double crossing = (block[axis] + .5 * (end[axis] - block[axis]).sign - begin[axis]) / way[axis];
        if (crossing < nearest) {
          nearest = crossing;
          next = axis;
        }
      }
      if (next == null) return;
      block[next] += (end[next] - block[next]).sign;
      t = nearest;
    }
  }

  /// A round piece whose middle is [waist] thinner than its ends, around a line of blocks that never breaks.
  void bone(_Bone bone, double waist, _HandPaint paint) {
    line(bone.from, bone.to, paint);
    final double most = math.max(bone.radiusFrom, bone.radiusTo) * (1 + (_mostFurrowed - 1) * paint.roughness);
    final double length = bone.length;
    if (most < .5 || length < 1e-6) return;
    final _Vector ahead = (bone.to - bone.from).times(1 / length), back = ahead.across(bone.back);
    final _Tube tube = (
      bone: bone,
      length: length,
      ahead: ahead,
      across: ahead.cross(back),
      beside: back,
      waist: waist,
      furrows: 0,
    );
    // Short pieces keep the boxes to look through small.
    final int pieces = math.max(1, (length / (2 * most + 2)).floor());
    for (int piece = 0; piece < pieces; piece++) {
      final double from = piece / pieces, to = (piece + 1) / pieces;
      _sweep(
        tube,
        bone.at(from),
        bone.at(to),
        most,
        piece == 0 ? -most : from * length,
        piece == pieces - 1 ? length + most : to * length,
        paint,
      );
    }
  }

  /// One piece of an arm that goes on before and after it, wider toward [side]
  /// than toward the bone's back. The arm is [before] blocks long up to there.
  void slice(_Bone bone, _Vector side, double before, _HandPaint paint) {
    line(bone.from, bone.to, paint);
    final double most =
        math.max(bone.radiusFrom, bone.radiusTo) * armWidth * (1 + (_mostFurrowed - 1) * paint.roughness);
    final double length = bone.length;
    if (length < 1e-6 || most < .5) return;
    final _Tube tube = (
      bone: bone,
      length: length,
      ahead: (bone.to - bone.from).times(1 / length),
      across: side.times(1 / armWidth),
      beside: bone.back.times(1 / armDepth),
      waist: 0,
      furrows: before,
    );
    _sweep(tube, bone.from, bone.to, most, -_sliceOverlap, length + _sliceOverlap, paint);
  }

  void _sweep(_Tube tube, _Vector boxFrom, _Vector boxTo, double most, double start, double end, _HandPaint paint) {
    final _Bone bone = tube.bone;
    final double wider = bone.radiusTo - bone.radiusFrom;
    final _Vector ahead = tube.ahead;
    final double lastX = math.max(boxFrom.x, boxTo.x) + most;
    final double lastY = math.max(boxFrom.y, boxTo.y) + most;
    final int firstZ = (math.min(boxFrom.z, boxTo.z) - most).ceil();
    final int lastZ = (math.max(boxFrom.z, boxTo.z) + most).floor();
    for (int x = (math.min(boxFrom.x, boxTo.x) - most).ceil(); x <= lastX; x++) {
      for (int y = (math.min(boxFrom.y, boxTo.y) - most).ceil(); y <= lastY; y++) {
        final double level = (x - bone.from.x) * ahead.x + (y - bone.from.y) * ahead.y;
        double one = level + (firstZ - bone.from.z) * ahead.z, other = level + (lastZ - bone.from.z) * ahead.z;
        if (math.max(one, other) < start || math.min(one, other) > end) continue;
        int fromZ = firstZ, toZ = lastZ;
        if (ahead.z.abs() > .01) {
          one = bone.from.z + (start - level) / ahead.z;
          other = bone.from.z + (end - level) / ahead.z;
          fromZ = math.max(fromZ, math.min(one, other).floor());
          toZ = math.min(toZ, math.max(one, other).ceil());
        }
        for (int z = fromZ; z <= toZ; z++) {
          final _Vector from = _Vector(x - bone.from.x, y - bone.from.y, z - bone.from.z);
          final double along = from.dot(ahead);
          if (along < start || along > end) continue;
          growth._samples++;
          final double on = along.clamp(0, tube.length).toDouble(), past = along - on, t = on / tube.length;
          final double u = from.dot(tube.across), w = from.dot(tube.beside);
          final double out = math.sqrt(u * u + w * w + past * past);
          final double radius =
              (bone.radiusFrom + wider * t) * (tube.waist == 0 ? 1 : 1 - tube.waist * math.sin(math.pi * t));
          if (!_isInside(out, radius, tube.furrows + along, u, w, paint)) continue;
          put((x, y, z), paint.role, out / (radius + 1), paint.along(t), bone.from + ahead.times(on));
        }
      }
    }
  }

  /// Whether a point [out] from the middle of a furrowed bone is still inside.
  static bool _isInside(double out, double radius, double along, double u, double w, _HandPaint paint) {
    final double roughness = paint.roughness;
    if (roughness <= 0 || radius < .9) return out <= radius;
    if (out > radius * _mostFurrowed) return false;
    return out <= radius * (1 - _furrowDepth * .55 * roughness) ||
        out <=
            radius *
                (1 +
                    roughness *
                        _furrowDepth *
                        (_patches(along / _furrowLength, u, w, radius * _furrowWidth, paint.seed) - .55));
  }

  /// A pitted ball.
  void ball(_Vector middle, double radius, _HandPaint paint) {
    if (radius < .8) return;
    for (int x = (middle.x - radius).ceil(); x <= middle.x + radius; x++) {
      for (int y = (middle.y - radius).ceil(); y <= middle.y + radius; y++) {
        for (int z = (middle.z - radius).ceil(); z <= middle.z + radius; z++) {
          growth._samples++;
          final double out = _Vector(x - middle.x, y - middle.y, z - middle.z).length;
          if (out <= radius * (1 - .3 * paint.roughness * _hash(x, y, z, paint.seed))) {
            put((x, y, z), paint.role, out / (radius + 1), paint.along(0), middle);
          }
        }
      }
    }
  }

  /// Takes away what is not joined to one of the points by the sides of its blocks.
  void keepJoined(Iterable<_Vector> points) {
    final Set<_BlockPoint> joined = <_BlockPoint>{
      for (final _Vector point in points)
        if (cells.containsKey(point.key)) point.key,
    };
    final List<_BlockPoint> open = joined.toList();
    while (open.isNotEmpty) {
      final _BlockPoint from = open.removeLast();
      for (final _BlockPoint side in _around) {
        final _BlockPoint next = _moved(from, side);
        if (cells.containsKey(next) && joined.add(next)) open.add(next);
      }
    }
    if (joined.length < cells.length) cells.removeWhere((_BlockPoint at, _HandCell _) => !joined.contains(at));
  }
}

/// Where the edge of a cupped palm swells, as multiples of the palm's width and
/// length, the height of the edge and the palm's thickness.
typedef _Swelling = ({double thumbward, double onward, double high, double thick});

/// The palm: the bones to the knuckles, the pads and the skin between the
/// fingers, grown together to one body.
class _PalmBody {
  /// What lies this many times the softness off no longer matters.
  static const double _farthestFlow = 6;

  /// A palm that is cupped no more than this holds nothing.
  static const double _flat = .25;

  /// The edge of a small bowl still stands this many blocks over the palm.
  static const double _lowestRim = 1.6;

  /// How far the middle of a bowl lies lower, as a multiple of the palm's length.
  static const double _sag = .1;

  /// How high the fingers' roots close a bowl, as a share of its edge.
  static const double _roots = .75;

  /// The edge of a bowl from the first finger around the ball of the thumb and
  /// the heel of the hand to the last finger. It is lowest beside the first finger.
  static const List<_Swelling> _swellings = <_Swelling>[
    (thumbward: .48, onward: .74, high: .55, thick: .85),
    (thumbward: .47, onward: .5, high: .9, thick: 1.15),
    (thumbward: .4, onward: .26, high: 1.15, thick: 1.35),
    (thumbward: .22, onward: .08, high: .8, thick: 1.1),
    (thumbward: -.04, onward: .03, high: .65, thick: .95),
    (thumbward: -.28, onward: .1, high: .8, thick: 1.1),
    (thumbward: -.45, onward: .34, high: 1.05, thick: 1.3),
    (thumbward: -.5, onward: .64, high: .65, thick: .95),
  ];
  final _Skeleton hand;
  final double halfThickness, softness;

  /// From 0 for a flat palm to 1 for a bowl.
  final double deep;
  final List<_Bone> bones = <_Bone>[];

  _PalmBody(this.hand, double armRadius)
    : halfThickness = hand.form.size * .05 * hand.form.palmThickness * (.72 + .56 * hand.form.flesh),
      softness = hand.form.size * .042 * hand.form.flesh,
      deep = ((hand.form.cup - _flat) / (1 - _flat)).clamp(0, 1).toDouble() {
    final _HandForm form = hand.form;
    final _Joint wrist = hand.wrist;
    final _Vector back = wrist.palm.times(-1);
    final double length = hand.palmLength, radius = isBare(form) ? hand.fingerRadius * .8 : halfThickness;
    for (int finger = 1; finger <= form.fingers; finger++) {
      final _Vector knuckle = hand.knuckle(finger).at;
      final double thumbward = (knuckle - wrist.at).dot(wrist.side);
      final _Vector from = wrist.point(thumbward * .5, length * .1, 0);
      final double thin = math.min(radius, hand.fingerRadius);
      if (deep > 0) {
        final _Vector middle = wrist.point(thumbward * .85, length * .55, -length * _sag * deep);
        bones
          ..add(_Bone(from, middle, radius, radius, back))
          ..add(_Bone(middle, knuckle, radius, thin, back));
      } else {
        bones.add(_Bone(from, knuckle, radius, thin, back));
      }
    }
    if (bones.isEmpty) bones.add(_Bone(wrist.at, wrist.on(length).at, radius, radius, back));
    if (!isBare(form)) _pads(armRadius, back);
  }

  static bool isBare(_HandForm form) => form.flesh < .15;

  void _pads(double armRadius, _Vector back) {
    final _HandForm form = hand.form;
    final _Joint wrist = hand.wrist;
    final double size = form.size, length = hand.palmLength, width = hand.palmWidth, half = halfThickness;
    bones.add(
      _Bone(wrist.on(-armRadius * .4).at, wrist.point(0, length * .22, 0), math.max(half, armRadius * .92), half, back),
    );
    if (hand.digits.first?.bones.first case final _Bone first) {
      bones
        ..add(_Bone(wrist.point(width * .1, length * .12, 0), first.from, half, half, first.back))
        ..add(_Bone(first.from, first.at(.55), half * (1 + .35 * form.flesh), first.radiusFrom * .9, first.back));
      if (form.fingers > 0) {
        final _Vector near = wrist.at + (hand.knuckle(1).at - wrist.at).times(.8);
        bones.add(_Bone(first.at(.5), near, half * .5, half * .6, first.back));
      }
    }
    bones.add(
      _Bone(
        wrist.point(-width * .26, length * .18, size * .02),
        wrist.point(-width * .33, length * .55, size * .025),
        half * 1.1,
        half * .8,
        back,
      ),
    );
    if (deep > 0) _rim(half, back);
    if (form.web > 0) bones.addAll(_skin(math.min(form.web, .1)));
  }

  /// The raised edge of a bowl: the ball of the thumb and the outer edge of the
  /// hand swell the most, and the roots of the fingers close its front.
  void _rim(double half, _Vector back) {
    final _HandForm form = hand.form;
    final _Joint wrist = hand.wrist;
    final double height = math.max(_lowestRim, hand.palmLength * .24) * deep, thin = hand.fingerRadius * .8;
    _Vector root(int finger, double up) => hand.knuckle(finger).at + wrist.palm.times(up);
    final List<(_Vector, double)> edge = <(_Vector, double)>[
      if (form.fingers > 0) (root(1, height * _roots), thin),
      for (final (int i, _Swelling swelling) in _swellings.indexed)
        if (1 + form.gnarl * (_patches(i * 3, 5, 7, 1, form.seed + 81) - .5) case final double uneven)
          (
            wrist.point(
              hand.palmWidth * swelling.thumbward,
              hand.palmLength * swelling.onward,
              height * swelling.high * uneven,
            ),
            half * swelling.thick * uneven,
          ),
      if (form.fingers > 0) (root(form.fingers, height * _roots), thin),
    ];
    for (int i = 1; i < edge.length; i++) {
      bones.add(_Bone(edge[i - 1].$1, edge[i].$1, edge[i - 1].$2, edge[i].$2, back));
    }
    for (int finger = 1; finger < form.fingers; finger++) {
      for (double up = thin - hand.fingerRadius; up <= height * _roots; up += thin) {
        bones.add(_Bone(root(finger, up), root(finger + 1, up), thin, thin, back));
      }
    }
  }

  /// What joins the fingers this far up.
  List<_Bone> _skin(double t) => <_Bone>[
    for (int finger = 1; finger < hand.form.fingers; finger++)
      if ((hand.digits[finger], hand.digits[finger + 1]) case (final _Digit one, final _Digit next))
        if (math.max(.5, hand.fingerRadius * .6 * (1 - t)) case final double thin)
          _Bone(one.upTo(t).to, next.upTo(t).to, thin, thin, one.bones.first.back),
  ];

  /// The middle of the palm's surface and the way out of it.
  _Joint get surface {
    final _Joint wrist = hand.wrist, middle = wrist.to(wrist.point(0, hand.palmLength * .55, 0));
    double out = 0;
    while (out < hand.form.size && _distance(middle.point(0, 0, out)) < 0) {
      out += .1;
    }
    return _Joint(middle.point(0, 0, out), wrist.palm, wrist.ahead, wrist.side);
  }

  /// Points close over the palm, where water would lie.
  List<_Vector> get hollow {
    final _Joint wrist = hand.wrist;
    final double over = (surface.at - wrist.at).dot(wrist.palm) + math.max(1, hand.form.size * .04);
    return <_Vector>[
      for (int onward = 3; onward <= 11; onward++)
        for (int thumbward = -3; thumbward <= 3; thumbward++)
          wrist.point(hand.palmWidth * thumbward / 10, hand.palmLength * onward / 10, over),
    ];
  }

  void draw(_HandCells cells, String Function(String region) roles, double from, double to) {
    final _HandForm form = hand.form;
    final _Joint wrist = hand.wrist;
    final _HandPaint paint = _HandPaint(roles('palm'), from, to, form.roughness, form.seed + 80);
    if (!isBare(form)) _blend(cells, roles('hand'), paint);
    for (final _Bone bone in bones) {
      cells.line(wrist.at, bone.from, paint);
      isBare(form) ? cells.bone(bone, .25, paint) : cells.line(bone.from, bone.to, paint);
    }
    if (hand.digits.first case final _Digit thumb) cells.line(wrist.at, thumb.bones.first.from, paint);
    final double step = hand.fingerRadius * .7 / (form.size * .55);
    for (double t = .1 + step; t <= form.web; t += step) {
      for (final _Bone bone in _skin(t)) {
        cells.bone(bone, 0, paint);
      }
    }
  }

  void _blend(_HandCells cells, String back, _HandPaint paint) {
    final _HandForm form = hand.form;
    final _Joint wrist = hand.wrist;
    final double swelling = softness * math.log(bones.length) + form.roughness * hand.fingerRadius * .3;
    double low(double Function(_Vector at) side) =>
        bones
            .map((_Bone bone) => math.min(side(bone.from) - bone.radiusFrom, side(bone.to) - bone.radiusTo))
            .reduce(math.min) -
        swelling;
    double high(double Function(_Vector at) side) =>
        bones
            .map((_Bone bone) => math.max(side(bone.from) + bone.radiusFrom, side(bone.to) + bone.radiusTo))
            .reduce(math.max) +
        swelling;
    double x(_Vector at) => at.x;
    double y(_Vector at) => at.y;
    double z(_Vector at) => at.z;
    final double lastX = high(x), lastY = high(y), lastZ = high(z);
    final int firstY = low(y).ceil(), firstZ = low(z).ceil();
    // The most the distance changes from one block to the next.
    final double steepest =
        1 +
        bones
            .map((_Bone bone) => (bone.radiusTo - bone.radiusFrom).abs() / math.max(1e-4, bone.length))
            .reduce(math.max);
    for (int atX = low(x).ceil(); atX <= lastX; atX++) {
      for (int atY = firstY; atY <= lastY; atY++) {
        for (int atZ = firstZ; atZ <= lastZ; atZ++) {
          final _Vector point = _Vector(atX.toDouble(), atY.toDouble(), atZ.toDouble());
          double distance = _distance(point);
          if (distance > swelling) {
            // As far as it is from the body, nothing of it can lie closer along the row.
            atZ += math.max(0, ((distance - swelling) / steepest).floor() - 1);
            continue;
          }
          cells.growth._samples++;
          final _Vector fromWrist = point - wrist.at;
          final double onward = fromWrist.dot(wrist.ahead), palmward = fromWrist.dot(wrist.palm);
          if (form.roughness > 0) {
            final double furrow = _patches(
              onward * .35,
              fromWrist.dot(wrist.side),
              palmward,
              hand.fingerRadius * .5,
              paint.seed,
            );
            distance -= form.roughness * hand.fingerRadius * .5 * (furrow - .55);
          }
          if (distance > 0) continue;
          cells.put(
            (atX, atY, atZ),
            palmward > 0 ? paint.role : back,
            1 / (1 - distance),
            paint.along(onward / hand.palmLength),
            wrist.on(onward).at,
          );
        }
      }
    }
  }

  /// How far a point is outside the body, below 0 inside.
  double _distance(_Vector point) {
    double nearest = double.infinity, flow = 0;
    for (final _Bone bone in bones) {
      final _Vector way = bone.to - bone.from, from = point - bone.from;
      final double t = (from.dot(way) / math.max(1e-9, way.dot(way))).clamp(0, 1).toDouble();
      final double gap = (from - way.times(t)).length - bone.radiusFrom - (bone.radiusTo - bone.radiusFrom) * t;
      nearest = math.min(nearest, gap);
      if (gap < softness * _farthestFlow) flow += math.exp(-gap / softness);
    }
    return flow == 0 || softness <= 0 ? nearest : math.min(nearest, -softness * math.log(flow));
  }
}

/// Draws an arm with its hand: the arm, the palm and the fingers, and over them the joints, sinews and nails.
class _HandDrawing {
  static const double _thinnest = .45, _sinewsAtWrist = 110, _foot = .14, _leastBend = 12, _crooked = .3;
  final _Skeleton hand;
  final _HandCells cells;
  final String Function(String region) roles;
  final double armRadius;
  final int last;
  late final _PalmBody palm = _PalmBody(hand, armRadius);

  /// The first piece of the arm that is drawn. Not all of what is buried has to be there.
  late final int first;

  _HandDrawing(this.hand, this.cells, this.roles)
    : armRadius = math.max(.5, hand.form.size * .083 * hand.form.thickness),
      last = hand.arm.length - 1 {
    final _HandForm form = hand.form;
    final double spare = 2 + form.size * .15;
    first = form.buried <= 0 || form.reach <= 0
        ? 0
        : math.max(0, ((math.min(1, form.buried) * form.reach - spare) / form.reach * last).floor());
  }

  _HandForm get form => hand.form;

  void draw() {
    final bool hasArm = form.reach >= 1, isBare = _PalmBody.isBare(form);
    if (hasArm) {
      isBare ? _armBones() : _arm();
      _elbows();
    }
    palm.draw(cells, roles, _along(form.reach), _along(form.reach + hand.palmLength));
    for (final (int i, _Digit? digit) in hand.digits.indexed) {
      if (digit != null) _digit(digit, i);
    }
    if (form.sinews > 0 && !isBare) _sinews(hasArm);
    for (final _Digit digit in hand.digits.nonNulls) {
      if (digit.nail case final _Bone nail) cells.bone(nail, 0, _HandPaint(roles('nail'), 1, 1, 0, 0));
    }
  }

  /// The part of the whole length that is reached after so many blocks.
  double _along(double blocks) => math.min(1, blocks / hand.length);
  double _alongArm(int piece) => _along(form.reach * piece / last);

  /// How thick the arm is there. It swells below the elbow, narrows to the wrist and widens where it starts from the ground.
  double _radius(int piece) {
    final double t = piece / last;
    final int parts = form.elbows.length + 1, part = math.min(parts - 1, (t * parts).floor());
    final double v = t * parts - part, muscle = .35 + form.flesh;
    final double foot = form.buried > 0 ? 0 : math.pow(math.max(0, 1 - t / _foot), 2) * .55;
    final double swelling = part < parts - 1
        ? .32 + .22 * math.sin(math.pi * v)
        : v < .3
        ? .32 + .18 * _eased(v / .3)
        : .5 * (1 - _eased((v - .3) / .6));
    return armRadius * (1 + muscle * swelling + foot);
  }

  void _arm() {
    final List<_Joint> arm = hand.arm;
    for (int piece = first + 1; piece <= last; piece++) {
      final _Joint from = arm[piece - 1];
      cells.slice(
        _Bone(from.at, arm[piece].at, _radius(piece - 1), _radius(piece), from.palm),
        from.side,
        form.reach * (piece - 1) / last,
        _HandPaint(roles('arm'), _alongArm(piece - 1), _alongArm(piece), form.roughness, form.seed + 40),
      );
    }
    if (form.joints > 0 && armRadius > 1.4) {
      // The end of the arm bone that shows on the back of a wrist, on the side of the last finger.
      cells.ball(
        arm[last].point(-armRadius * .75, -armRadius * .5, -armRadius * .5),
        armRadius * .5 * math.min(1.4, form.joints),
        _joint(_alongArm(last), 61),
      );
    }
  }

  /// Two thin bones side by side, thicker at their ends.
  void _armBones() {
    final List<_Joint> arm = hand.arm;
    for (int side = -1; side <= 1; side += 2) {
      _Vector? before;
      for (int piece = first; piece <= last; piece++) {
        final double t = piece / last, turn = (t - 1) * form.winding * 2 * math.pi;
        final double apart = side * armRadius * (.55 + .3 * math.sin(math.pi * t));
        final _Vector at = arm[piece].point(math.cos(turn) * apart, 0, math.sin(turn) * apart);
        final double end = math.pow(1 - math.min(1, math.min(t, 1 - t) / .12), 2).toDouble();
        final double radius = math.max(.5, armRadius * (.4 + .22 * end));
        if (before != null) {
          cells.bone(
            _Bone(before, at, radius, radius, arm[piece].palm),
            0,
            _HandPaint(
              roles('arm'),
              _alongArm(piece - 1),
              _alongArm(piece),
              form.roughness * .5,
              form.seed + 50 + side,
            ),
          );
        }
        before = at;
      }
      cells.line(before!, hand.wrist.at, _HandPaint(roles('arm'), _alongArm(last), _alongArm(last), 0, 0));
    }
    for (int piece = first + 1; piece <= last; piece++) {
      cells.line(arm[piece - 1].at, arm[piece].at, _HandPaint(roles('arm'), _alongArm(piece), _alongArm(piece), 0, 0));
    }
  }

  void _elbows() {
    for (final (int i, double elbow) in form.elbows.indexed) {
      final int piece = _nearest((i + 1) / (form.elbows.length + 1) * last);
      if (elbow.abs() < _leastBend || piece <= first) continue;
      final double radius = _PalmBody.isBare(form) ? armRadius : _radius(piece);
      cells.ball(
        hand.arm[piece].point(0, 0, -elbow.sign * radius * .3 * form.joints),
        radius * (.78 + .12 * form.joints),
        _joint(_alongArm(piece), 60),
      );
    }
  }

  _HandPaint _joint(double along, int salt) =>
      _HandPaint(roles('joint'), along, along, form.roughness, form.seed + salt);

  void _digit(_Digit digit, int index) {
    final double start = form.reach + hand.palmLength * (index == 0 ? .2 : 1);
    final double waist = .1 + .12 * form.joints * (1.3 - form.flesh);
    int seed = form.seed + 100 + index * 10;
    double done = 0;
    for (final _Bone bone in digit.bones) {
      final double length = bone.length;
      cells.bone(
        bone,
        waist,
        _HandPaint(roles('finger'), _along(start + done), _along(start + done + length), form.roughness, seed++),
      );
      done += length;
    }
    done = 0;
    for (final _Bone bone in digit.bones) {
      cells.ball(
        bone.from + bone.back.times(bone.radiusFrom * .2 * form.joints),
        bone.radiusFrom * (1.02 + .16 * form.joints),
        _joint(_along(start + done), 7),
      );
      done += bone.length;
    }
    if (digit.stump case final _Bone stump) cells.bone(stump, 0, _joint(_along(start + done), 9));
  }

  /// Strands from the foot, winding up the arm and side by side over the back of the hand to the knuckles.
  void _sinews(bool hasArm) {
    final int count = math.max(3, form.fingers);
    final double onHand = form.size * (.012 + .022 * form.sinews);
    final _Joint wrist = hand.wrist;
    final _Vector back = wrist.palm.times(-1);
    for (int sinew = 0; sinew < count; sinew++) {
      final double share = sinew / (count - 1);
      final _Vector? at = hasArm ? _sinewOnArm(sinew, share, count) : null;
      if (sinew >= form.fingers || onHand < _thinnest) continue;
      final _Vector knuckle = hand.knuckle(sinew + 1).at;
      final _Vector middle =
          wrist.at + (knuckle - wrist.at).times(.45) + back.times(form.size * .056 * form.palmThickness);
      final _HandPaint paint = _HandPaint(
        roles('sinew'),
        _along(form.reach),
        _along(form.reach + hand.palmLength),
        form.roughness,
        form.seed + 72,
      );
      if (at != null) cells.bone(_Bone(at, middle, onHand, onHand, back), 0, paint);
      cells.bone(_Bone(middle, knuckle + back.times(hand.fingerRadius * .85), onHand, onHand * .9, back), 0, paint);
    }
  }

  /// Gives where it ends at the wrist.
  _Vector _sinewOnArm(int sinew, double share, int count) {
    _Vector? before;
    double thickBefore = 0;
    final double uneven = math.min(1, form.gnarl / _crooked);
    for (int piece = first; piece <= last; piece++) {
      final double t = piece / last, loose = 1 - _eased((t - .5) / .5);
      final double strays = 60 * uneven * (_patches(t * 5, sinew * 9, 0, 1, form.seed + 70) - .5);
      final double allAround = (.5 - share) * 360 * (count - 1) / count + strays;
      final double atWrist = (.5 - share) * _sinewsAtWrist;
      final double angle = atWrist + (allAround - atWrist) * loose + 360 * form.winding * (1 - t);
      final double radius = _radius(piece);
      final double thick =
          form.size *
          (.012 + .026 * form.sinews) *
          (1 + 1.2 * math.max(0, 1 - t / _foot)) *
          (1 + .5 * uneven * (_patches(t * 9, sinew * 5, 7, 1, form.seed + 71) - .5));
      final _Vector at = hand.arm[piece].point(
        _sinOf(angle) * radius * _HandCells.armWidth,
        0,
        -_cosOf(angle) * radius * _HandCells.armDepth,
      );
      if (before != null && thick >= _thinnest) {
        cells.bone(
          _Bone(before, at, thickBefore, thick, hand.arm[piece].palm),
          0,
          _HandPaint(roles('sinew'), _alongArm(piece - 1), _alongArm(piece), form.roughness, form.seed + 72),
        );
      }
      before = at;
      thickBefore = thick;
    }
    return before!;
  }
}

extension _GrownHands on Growth {
  _Host _hand(_Brush brush, int depth) {
    final Json shape = brush.shape;
    final _Spot from = brush.from;
    final double facing = brush.facing;
    final _Vector heading = brush.turned(facing);
    final double scale = brush.read('sizeScale', PartHand.sizeScale);
    final double size = (scale > 0 && from.length > 0 ? from.length * scale : brush.read('size', PartHand.size))
        .clamp(PackLimits.MIN_PROCEDURAL_HAND_SIZE, PackLimits.MAX_PROCEDURAL_HAND_SIZE)
        .toDouble();
    final bool isRight = switch (shape['side']) {
      'LEFT' => false,
      'RIGHT' => true,
      'EITHER' || _ => _random.nextBool(),
    };
    final _Joint base = _Joint.of(from.at, heading, heading.across(_Vector.heading(0, facing)), isRight: isRight);
    final HandPose pose = _handPoses[shape['pose'] ?? PartHand.pose] ?? handPoses.first;
    final String pair = shape['pair'] as String? ?? pose.pair;
    final _HandForm form = _HandForm(brush, pose.id, size, isRight: isRight);
    final List<_Skeleton> hands;
    if (pair == 'NONE') {
      hands = <_Skeleton>[_handOn(form, base)];
    } else {
      final _HandForm other = _HandForm(brush, shape['otherPose'] as String? ?? pose.partner, size, isRight: !isRight);
      final double gap = brush.given('gap') ?? (pair == 'TIPS' ? math.max(1, size * .06) : 0);
      final double? apart = brush.given('apart');
      hands = _pairOfHands(form, other, base, pair, math.max(0, gap), apart == null ? null : apart * size);
    }
    String roles(String region) => switch (shape['${region}Role']) {
      final String role when role.isNotEmpty => role,
      _ => brush.handed.role,
    };
    final _HandCells cells = _HandCells(this);
    final List<_HandDrawing> drawings = <_HandDrawing>[
      for (final _Skeleton hand in hands) _HandDrawing(hand, cells, roles),
    ];
    for (final _HandDrawing drawing in drawings) {
      drawing.draw();
    }
    cells.keepJoined(<_Vector>[for (final _Skeleton hand in hands) hand.wrist.at]);
    final List<_Joint> palms = <_Joint>[for (final _HandDrawing drawing in drawings) drawing.palm.surface];
    if (shape['poolRole'] case final String role when role.isNotEmpty) {
      for (final _HandDrawing drawing in drawings) {
        _HandPool(cells, size).fill(drawing.palm.hollow, role, shape['fallRole'] as String? ?? '');
      }
    }
    cells.cells.forEach((_BlockPoint at, _HandCell cell) {
      _place(brush, at, cell.along, math.min(1, cell.edge), middle: cell.middle, as: cell.role);
    });
    for (final _Skeleton hand in hands) {
      for (final _Digit digit in hand.digits.nonNulls) {
        final _Bone end = digit.end;
        final String region = digit.nail != null
            ? 'nail'
            : digit.stump != null
            ? 'joint'
            : 'finger';
        _tips.add((end.to.key, (end.to - end.from).unitOr(base.ahead), roles(region)));
      }
    }
    if (_part(shape['part']) case final Json tip) {
      for (final _Skeleton hand in hands) {
        for (final (int i, _Digit? digit) in hand.digits.indexed) {
          if (digit == null || _full) continue;
          final _Host on = digit.host(i / math.max(1, hand.form.fingers));
          _growPlaced(tip, '${brush.key}.hand.part', _Place.on(on, on.spotAt(1)), brush.handed, depth + 1);
        }
      }
    }
    return _armHost(hands, palms, pair, base, facing);
  }

  /// Along the first arm from where it leaves the ground to the wrist, and at 1 in the palm or between the hands of a pair.
  _Host _armHost(List<_Skeleton> hands, List<_Joint> palms, String pair, _Joint base, double facing) {
    final _Skeleton first = hands.first;
    final double start = math.min(1, first.form.buried), length = first.length - start * first.form.reach;
    final _Spot held;
    if (pair == 'NONE' || pair == 'CROSSED') {
      final _Vector way = palms.first.ahead;
      held = _Spot(palms.first.on(-.5).at, way, outward: way.isUpright ? facing : way.azimuth, t: 1, length: length);
    } else {
      final _Vector between = pair == 'TIPS'
          ? first.firstTip + hands.last.firstTip
          : palms.first.on(-.5).at + palms.last.on(-.5).at;
      held = _Spot(between.times(.5), base.ahead, outward: facing, t: 1, length: length);
    }
    return _Host((double t) {
      if (t >= 1) return held;
      final double position = (start + math.max(0, t) * (1 - start)) * (first.arm.length - 1);
      final int index = position.floor();
      final _Joint from = first.arm[index];
      final _Vector next = first.arm[math.min(first.arm.length - 1, index + 1)].at;
      return _Spot(
        from.at + (next - from.at).times(position - index),
        from.ahead,
        outward: from.ahead.isUpright ? facing : from.ahead.azimuth,
        t: t,
        length: length,
      );
    }, length);
  }
}
