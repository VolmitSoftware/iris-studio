part of 'recipes.dart';

final Map<String, HandPose> _handPoses = <String, HandPose>{for (final HandPose pose in handPoses) pose.id: pose};

double _sinOf(double degrees) => math.sin(degrees * math.pi / 180);
double _cosOf(double degrees) => math.cos(degrees * math.pi / 180);
double _eased(double t) => _fade(t.clamp(0, 1).toDouble());

/// What four fingers have, for the one [t] of the way from the first to the last.
double _alongFingers(double t, List<num> fingers) {
  if (fingers.length < 2) return fingers.first.toDouble();
  final double position = t * (fingers.length - 1);
  final int index = math.min(fingers.length - 2, position.floor());
  return fingers[index] + (fingers[index + 1] - fingers[index]) * (position - index);
}

/// The way a hand is held: a pose, or somewhere between two.
class _Hold {
  final HandPose pose;
  final HandPose? into;
  final double blend;
  const _Hold(this.pose, this.into, this.blend);

  double of(String number, [double t = 0]) {
    final double from = _alongFingers(t, pose.numbers[number]!);
    final HandPose? other = into;
    return other == null || blend == 0 ? from : from + (_alongFingers(t, other.numbers[number]!) - from) * blend;
  }
}

/// A point on an arm or finger with the ways to the fingertip, to the side it
/// bends to and to the thumb, each at a right angle to the others.
class _Joint {
  final _Vector at, ahead, palm, side;
  const _Joint(this.at, this.ahead, this.palm, this.side);
  _Joint.of(this.at, this.ahead, this.palm, {required bool isRight}) : side = ahead.cross(palm).times(isRight ? 1 : -1);

  /// Bent toward the palm.
  _Joint flexed(double degrees) {
    final double cos = _cosOf(degrees), sin = _sinOf(degrees);
    return _Joint(at, ahead.times(cos) + palm.times(sin), palm.times(cos) - ahead.times(sin), side);
  }

  /// Bent toward the thumb.
  _Joint splayed(double degrees) {
    final double cos = _cosOf(degrees), sin = _sinOf(degrees);
    return _Joint(at, ahead.times(cos) + side.times(sin), palm, side.times(cos) - ahead.times(sin));
  }

  /// Turned about the way it goes.
  _Joint twisted(double degrees) {
    final double cos = _cosOf(degrees), sin = _sinOf(degrees);
    return _Joint(at, ahead, palm.times(cos) + side.times(sin), side.times(cos) - palm.times(sin));
  }

  _Joint turned(_Vector axis, double degrees) {
    final double cos = _cosOf(degrees), sin = _sinOf(degrees);
    _Vector turn(_Vector way) => way.times(cos) + axis.cross(way).times(sin) + axis.times(axis.dot(way) * (1 - cos));
    return _Joint(at, turn(ahead), turn(palm), turn(side));
  }

  _Joint to(_Vector point) => _Joint(point, ahead, palm, side);
  _Joint on(double blocks) => to(at + ahead.times(blocks));
  _Joint movedBy(_Vector step) => to(at + step);

  /// So far toward the thumb, ahead and out of the palm.
  _Vector point(double thumbward, double onward, double palmward) =>
      at + side.times(thumbward) + ahead.times(onward) + palm.times(palmward);
}

/// A round piece between two points, with [back] pointing away from the palm.
class _Bone {
  final _Vector from, to, back;
  final double radiusFrom, radiusTo;
  const _Bone(this.from, this.to, this.radiusFrom, this.radiusTo, this.back);
  _Bone movedBy(_Vector step) => _Bone(from + step, to + step, radiusFrom, radiusTo, back);
  double get length => (to - from).length;
  _Vector at(double t) => from + (to - from).times(t);

  /// How far it goes along [way], from the origin.
  double farthest(_Vector way) => math.max(from.dot(way) + radiusFrom, to.dot(way) + radiusTo);

  /// Whether the two come closer than [share] of what both are thick.
  bool touches(_Bone other, double share) =>
      distance(other) < (radiusFrom + radiusTo + other.radiusFrom + other.radiusTo) * .5 * share;

  /// From middle line to middle line, where they are nearest.
  double distance(_Bone other) {
    final _Vector way = to - from, otherWay = other.to - other.from, between = from - other.from;
    final double length = math.max(1e-9, way.dot(way)), otherLength = math.max(1e-9, otherWay.dot(otherWay));
    final double inLine = way.dot(otherWay), along = way.dot(between), otherAlong = otherWay.dot(between);
    final double flat = length * otherLength - inLine * inLine;
    double t = flat > 1e-9 ? ((inLine * otherAlong - along * otherLength) / flat).clamp(0, 1).toDouble() : 0;
    double otherT = (inLine * t + otherAlong) / otherLength;
    if (otherT < 0 || otherT > 1) {
      otherT = otherT.clamp(0, 1).toDouble();
      t = ((inLine * otherT - along) / length).clamp(0, 1).toDouble();
    }
    return (at(t) - other.at(otherT)).length;
  }
}

/// A finger or thumb from its knuckle on. A broken one ends in a [stump].
class _Digit {
  final List<_Bone> bones;
  final _Bone? nail, stump;
  const _Digit(this.bones, this.nail, this.stump);
  _Digit movedBy(_Vector step) =>
      _Digit(<_Bone>[for (final _Bone bone in bones) bone.movedBy(step)], nail?.movedBy(step), stump?.movedBy(step));

  /// What sticks out farthest.
  _Bone get end => nail ?? stump ?? bones.last;
  _Vector get tip => end.to;
  double get length => bones.fold(0, (double sum, _Bone bone) => sum + bone.length);

  /// The bone [t] of the way from the knuckle to the tip, as long as it is up to there.
  _Bone upTo(double t) {
    double left = t.clamp(0, 1) * length;
    for (final _Bone bone in bones) {
      final double length = bone.length;
      if (left <= length || identical(bone, bones.last)) {
        final double share = length <= 0 ? 0 : math.min(1, left / length);
        return _Bone(bone.from, bone.at(share), bone.radiusFrom, bone.radiusFrom + (bone.radiusTo - bone.radiusFrom) * share, bone.back);
      }
      left -= length;
    }
    return bones.last;
  }

  double farthest(_Vector way) =>
      bones.fold(end.farthest(way), (double most, _Bone bone) => math.max(most, bone.farthest(way)));
  bool touches(_Digit other, double share) =>
      bones.any((_Bone bone) => other.bones.any((_Bone near) => bone.touches(near, share)));

  _Host host(double share) => _Host((double t) {
    final _Bone bone = upTo(math.max(1e-3, t));
    final _Vector heading = (bone.to - bone.from).unitOr(_up);
    final _Vector outward = heading.isUpright ? bone.back : heading;
    return _Spot(bone.to, heading, outward: outward.azimuth, t: share, length: length);
  }, length);
}

/// The numbers of one digit. [whole] is how much of it there is.
typedef _DigitForm = ({double length, double width, double spread, double bend, double curl, double whole});

/// The numbers of one hand. The [digits] start with the thumb.
class _HandForm {
  /// The part of an arm bend that the next elbow of several takes back.
  static const double _takenBack = .85;

  /// How far an arm with several elbows bends at least, unless it says how far.
  static const double _leastZigzag = 40;

  /// How much of its crookedness an arm keeps that holds a bowl, which has to be level.
  static double _loose(double cup) => 1 - .8 * cup.clamp(0, 1);

  final double size, thickness, arm, lean, wrist, tilt, twist, sway, winding, buried;
  final double palmWidth, palmLength, palmThickness, web, cup, flesh, joints, sinews, gnarl, claws, roughness;
  final bool isRight, isPlanted;
  final List<double> elbows;
  final List<_DigitForm> digits;
  final int seed;

  _HandForm._(
    _Brush brush,
    _Hold hold,
    this.size, {
    required this.isRight,
    required this.gnarl,
    required this.cup,
    required this.elbows,
    required this.digits,
    required double Function(double most) strays,
  }) : thickness = math.max(0, brush.of('arm', 'thickness', HandArm.thickness) * brush.read('thickness', PartHand.thickness)),
       arm = math.max(0, brush.of('arm', 'length', HandArm.length)),
       lean = (brush.given('lean') ?? hold.of('lean')) + strays(6),
       wrist = (brush.given('wrist') ?? hold.of('wrist')) +
           (brush.shape['elbow'] == null && elbows.length != 1
               ? elbows.fold<double>(hold.of('elbow'), (double left, double elbow) => left - elbow)
               : 0) +
           strays(10),
       tilt = (brush.given('tilt') ?? hold.of('tilt')) + strays(10),
       twist = brush.given('twist') ?? hold.of('twist'),
       sway = brush.of('arm', 'sway', HandArm.sway),
       winding = brush.of('arm', 'winding', HandArm.winding),
       buried = math.max(0, brush.given('buried') ?? hold.of('buried')),
       isPlanted = hold.of('planted') >= .5,
       palmWidth = brush.of('palm', 'width', HandPalm.width),
       palmLength = brush.of('palm', 'length', HandPalm.length),
       palmThickness = brush.of('palm', 'thickness', HandPalm.thickness),
       web = brush.of('palm', 'web', HandPalm.web).clamp(0, 1).toDouble(),
       flesh = brush.portion('flesh', PartHand.flesh),
       joints = math.max(0, brush.read('joints', PartHand.joints)),
       sinews = math.max(0, brush.read('sinews', PartHand.sinews)),
       claws = math.max(0, brush.given('claws') ?? hold.of('claws')),
       roughness = brush.portion('roughness', PartHand.roughness),
       seed = brush.growth._random.nextInt(_seeds);

  factory _HandForm(_Brush brush, String pose, double size, {required bool isRight}) {
    final HandPose? into = _handPoses[brush.shape['into']];
    final _Hold hold = _Hold(_handPoses[pose] ?? handPoses.first, into, into == null ? 0 : brush.portion('blend', PartHand.blend));
    final math.Random random = brush.growth._random;
    final double gnarl = brush.portion('gnarl', PartHand.gnarl);
    double strays(double most) => (random.nextDouble() * 2 - 1) * most * gnarl;
    final double cup = brush.given('cup') ?? hold.of('cup'), loose = _loose(cup);
    final int elbows = brush.of('arm', 'elbows', HandArm.elbows).round().clamp(0, PackLimits.MAX_PROCEDURAL_HAND_ELBOWS);
    final double usual = hold.of('elbow');
    final double zigzag = usual < 0 ? math.min(usual, -_leastZigzag) : math.max(usual, _leastZigzag);
    return _HandForm._(
      brush,
      hold,
      size,
      isRight: isRight,
      gnarl: gnarl,
      cup: cup,
      strays: (double most) => strays(most) * loose,
      elbows: <double>[
        for (int i = 0; i < elbows; i++)
          (brush.given('elbow', elbows == 1 ? 0 : i / (elbows - 1)) ??
                  (elbows == 1
                      ? usual
                      : i.isEven
                      ? zigzag
                      : -zigzag * _takenBack)) +
              strays(10) * loose,
      ],
      digits: _digits(brush, hold, strays),
    );
  }

  _HandForm._like(_HandForm from, this.isRight, this.digits)
    : size = from.size,
      thickness = from.thickness,
      arm = from.arm,
      lean = from.lean,
      wrist = from.wrist,
      tilt = from.tilt,
      twist = from.twist,
      sway = from.sway,
      winding = from.winding,
      buried = from.buried,
      palmWidth = from.palmWidth,
      palmLength = from.palmLength,
      palmThickness = from.palmThickness,
      web = from.web,
      cup = from.cup,
      flesh = from.flesh,
      joints = from.joints,
      sinews = from.sinews,
      gnarl = from.gnarl,
      claws = from.claws,
      roughness = from.roughness,
      isPlanted = from.isPlanted,
      elbows = from.elbows,
      seed = from.seed;

  _HandForm turnedTo({required bool isRight}) => _HandForm._like(this, isRight, digits);

  /// With one digit bent further.
  _HandForm bent(int digit, double degrees) => _HandForm._like(this, isRight, <_DigitForm>[
    for (final (int i, _DigitForm own) in digits.indexed)
      i == digit
          ? (length: own.length, width: own.width, spread: own.spread, bend: own.bend + degrees, curl: own.curl, whole: own.whole)
          : own,
  ]);
  int get fingers => digits.length - 1;

  /// How long the arm is in blocks.
  double get reach => arm * size;

  static List<_DigitForm> _digits(_Brush brush, _Hold hold, double Function(double most) strays) {
    final Growth growth = brush.growth;
    final math.Random random = growth._random;
    double left(double missing, double broken) {
      final bool isGone = random.nextDouble() < missing, isCut = random.nextDouble() < broken;
      final double stump = .3 + random.nextDouble() * .5;
      return isGone
          ? 0
          : isCut
          ? stump
          : 1;
    }

    final Json thumb = brush.held('thumb');
    double own(String name, num usual) => growth._v(thumb[name], usual);
    final int count = _nearest(brush.read('fingers', PartHand.fingers)).clamp(0, PackLimits.MAX_PROCEDURAL_HAND_FINGERS);
    return <_DigitForm>[
      (
        length: own('length', HandThumb.length) + strays(.12),
        width: (own('thickness', HandThumb.thickness) + strays(.12)) * growth._v(brush.shape['thickness'], PartHand.thickness),
        spread: own('spread', hold.of('thumbSpread')) + strays(12),
        bend: own('bend', hold.of('thumbBend')) + strays(14),
        curl: own('curl', hold.of('thumbCurl')) + strays(.16),
        whole: left(own('missing', HandThumb.missing), own('broken', HandThumb.broken)),
      ),
      for (int finger = 1; finger <= count; finger++) _finger(brush, hold, finger, count, strays, left),
    ];
  }

  static _DigitForm _finger(_Brush brush, _Hold hold, int finger, int count, double Function(double) strays, double Function(double, double) left) {
    final Growth growth = brush.growth;
    final double t = count == 1 ? 0 : (finger - 1) / (count - 1);
    double set(String name, num usual) => growth._v(brush.shape[name], usual, t);
    double length = set('length', PartHand.length), width = set('thickness', PartHand.thickness);
    double spread = set('spread', hold.of('spread')) * (.5 - t) * (count - 1);
    double bend = set('bend', hold.of('bend', t)), curl = set('curl', hold.of('curl', t));
    double missing = set('missing', PartHand.missing), broken = set('broken', PartHand.broken);
    for (final Json own in brush.entries('each')) {
      if ((own['finger'] ?? HandFinger.finger) != finger) continue;
      length = growth._v(own['length'], length, t);
      width = growth._v(own['thickness'], width, t);
      spread = growth._v(own['spread'], spread, t);
      bend = growth._v(own['bend'], bend, t);
      curl = growth._v(own['curl'], curl, t);
      missing = growth._v(own['missing'], missing, t);
      broken = growth._v(own['broken'], broken, t);
    }
    return (
      length: length * (1 + strays(.12)),
      width: width * (1 + strays(.12)),
      spread: spread + strays(7),
      bend: bend + strays(18),
      curl: curl + strays(.2),
      whole: left(missing, broken),
    );
  }
}

/// Changes to a hand that make it reach something: the arm turned about
/// [axis] at its start, with [kept] of that taken back at the wrist, and the
/// last elbow and the wrist bent further.
typedef _Reach = ({_Vector? axis, double turn, double kept, double elbow, double wrist});

const _Reach _asHeld = (axis: null, turn: 0, kept: 0, elbow: 0, wrist: 0);

/// Where every bone of an arm and its hand lies, as fractions of its size.
class _Skeleton {
  static const double _palm = .45, _finger = .55, _thumbLength = .58, _fingerRadius = .05, _thinnest = .5;

  /// How far apart the thin fingers of a small hand stand at the knuckles, in blocks.
  static const double _smallApart = 1.5;
  static const List<double> _fingerBones = <double>[.47, .31, .22], _thumbBones = <double>[.42, .33, .25];
  static const List<double> _narrower = <double>[.88, .76, .58];
  static const List<double> _fingerLengths = <double>[.93, 1, .95, .76];
  static const double _swayDegrees = 26;

  final _HandForm form;
  final double palmLength, knucklesApart, fingerRadius;

  /// From the start of the arm to the wrist, evenly apart.
  final List<_Joint> arm;
  final _Joint wrist;

  /// From the thumb to the last finger, null where one is missing.
  late final List<_Digit?> digits;

  factory _Skeleton(_HandForm form, _Joint base, [_Reach reach = _asHeld]) {
    final double widest = form.digits.length < 2
        ? 1
        : form.digits.skip(1).fold(0, (double most, _DigitForm digit) => math.max(most, digit.width));
    final double palmLength = form.size * _palm * form.palmLength;
    final _Vector? axis = reach.axis;
    final List<_Joint> arm = _arm(form, axis == null ? base : base.turned(axis, reach.turn), reach.elbow, palmLength);
    final _Joint bent = arm.last.splayed(form.tilt).flexed(form.wrist + reach.wrist);
    return _Skeleton._(
      form,
      palmLength,
      math.max(form.size * .1 * form.palmWidth, math.max(1.96 * _radius(form, widest), math.min(_smallApart, form.size * .2))),
      math.max(_thinnest, form.size * _fingerRadius),
      arm,
      axis == null ? bent : bent.turned(axis, -reach.turn * reach.kept),
    ).._grow();
  }
  /// On the same arm with other fingers.
  factory _Skeleton.regrown(_Skeleton from, _HandForm form) =>
      _Skeleton._(form, from.palmLength, from.knucklesApart, from.fingerRadius, from.arm, from.wrist).._grow();
  _Skeleton._(this.form, this.palmLength, this.knucklesApart, this.fingerRadius, this.arm, this.wrist);

  _Skeleton movedBy(_Vector step) => _Skeleton._(
    form,
    palmLength,
    knucklesApart,
    fingerRadius,
    <_Joint>[for (final _Joint joint in arm) joint.movedBy(step)],
    wrist.movedBy(step),
  )..digits = <_Digit?>[for (final _Digit? digit in digits) digit?.movedBy(step)];

  void _grow() {
    final List<_Digit?> grown = <_Digit?>[null];
    for (int finger = 1; finger <= form.fingers; finger++) {
      grown.add(form.digits[finger].whole > 0 ? _fingerAt(finger, grown[finger - 1]) : null);
    }
    if (form.digits.first.whole > 0) grown[0] = _thumb(grown);
    digits = grown;
  }

  double get palmWidth => knucklesApart * math.max(0, form.fingers - 1) + 2 * fingerRadius;

  /// From the start of the arm to the longest fingertip.
  double get length => form.reach + palmLength + form.size * _finger;

  /// How far the fingers go along [way], from the origin.
  double farthestFinger(_Vector way) {
    final Iterable<_Digit> fingers = digits.skip(1).nonNulls;
    return fingers.isEmpty
        ? wrist.point(0, palmLength, 0).dot(way)
        : fingers.map((_Digit digit) => digit.farthest(way)).reduce(math.max);
  }

  /// Where the finger beside the thumb ends, or the knuckles where it is missing.
  _Vector get firstTip => digits.elementAtOrNull(1)?.tip ?? wrist.point(0, palmLength, 0);
  _Vector get middleKnuckle => form.fingers == 0 ? wrist.point(0, palmLength, 0) : knuckle(1 + form.fingers ~/ 2).at;

  /// Where a finger starts: in a row with the others that is highest in its middle.
  _Joint knuckle(int finger) {
    final double t = _across(finger), out = 2 * t - 1;
    return wrist
        .to(
          wrist.point(
            knucklesApart * (form.fingers - 1) * (.5 - t),
            palmLength * (1 - math.pow(2 * t - .7, 2) * .07),
            palmLength * (.04 + .22 * form.cup) * out * out,
          ),
        )
        .twisted(out * (form.fingers - 1) * (1.5 + 5 * form.cup));
  }

  double _across(int finger) => form.fingers == 1 ? .35 : (finger - 1) / (form.fingers - 1);
  static double _radius(_HandForm form, double width) => math.max(_thinnest, form.size * _fingerRadius * width);

  static List<_Joint> _arm(_HandForm form, _Joint base, double moreElbow, double palmLength) {
    final double reach = form.reach;
    final int steps = math.max(1, (reach / math.max(_thinnest, form.size * .045)).ceil());
    final List<_Joint> joints = <_Joint>[_heading(form, base, 0, moreElbow)];
    _Vector at = base.at;
    for (int step = 1; step <= steps; step++) {
      at += _heading(form, base, (step - .5) / steps, moreElbow).ahead.times(reach / steps);
      joints.add(_heading(form, base, step / steps, moreElbow).to(at));
    }
    final _Vector start = joints[_nearest(math.min(1.0, form.buried) * steps)].at +
        joints.last.ahead.times(math.max(0.0, form.buried - 1) * palmLength);
    return <_Joint>[for (final _Joint joint in joints) joint.movedBy(base.at - start)];
  }

  /// Which way the arm goes [t] of the way to the wrist.
  static _Joint _heading(_HandForm form, _Joint base, double t, double moreElbow) {
    double angle = form.lean;
    for (final (int i, double elbow) in form.elbows.indexed) {
      final double bend = elbow + (i == form.elbows.length - 1 ? moreElbow : 0);
      angle += bend * _eased((t * (form.elbows.length + 1) - i - 1) * 2 + .5);
    }
    final double sway = _swayDegrees * form.sway * _eased(t * 3) * (1 + (_HandForm._loose(form.cup) - 1) * t);
    return base
        .flexed(angle + sway * (_line(t * 3.3, form.seed + 1) * 2 - 1))
        .splayed(sway * (_line(t * 3.3, form.seed + 2) * 2 - 1))
        .twisted(form.twist * _eased((t - .15) / .8));
  }

  /// A finger that neither goes through the palm nor through the one before it.
  _Digit _fingerAt(int index, _Digit? before) {
    final double spread = form.digits[index].spread;
    _Digit finger = _fingerWith(index, spread, 1);
    for (int tries = 1; tries <= 30 && _isInPalm(finger); tries++) {
      finger = _fingerWith(index, spread, 1 - tries * .025);
    }
    if (before != null) {
      for (double less = 1.5; less <= 24 && before.touches(finger, .8); less += 1.5) {
        finger = _fingerWith(index, spread - less, 1);
      }
    }
    return finger;
  }

  bool _isInPalm(_Digit finger) {
    final double surface = form.size * .055 * form.palmThickness + fingerRadius;
    for (final _Bone bone in finger.bones.skip(1)) {
      for (double t = 0; t <= 1; t += .5) {
        final _Vector fromWrist = bone.at(t) - wrist.at;
        if (fromWrist.dot(wrist.ahead) < palmLength && fromWrist.dot(wrist.palm) < surface) return true;
      }
    }
    return false;
  }

  /// With an [ease] below 1 it is less bent.
  _Digit _fingerWith(int index, double spread, double ease) {
    final _DigitForm own = form.digits[index];
    final double curl = own.curl * ease;
    return _digit(
      knuckle(index).splayed(spread),
      own.whole,
      _radius(form, own.width),
      form.size * _finger * own.length * _alongFingers(_across(index), _fingerLengths),
      _fingerBones,
      <double>[own.bend * ease, curl * 104, curl * (48 + 36 * curl.abs())],
    );
  }

  /// The thumb, moved off the palm until it is clear of the fingers.
  _Digit _thumb(List<_Digit?> fingers) {
    bool isBlocked(_Digit thumb) => fingers.nonNulls.any((_Digit finger) => thumb.touches(finger, .9));
    _Digit thumb = _thumbWith(0);
    for (double more = 2; more <= 70 && isBlocked(thumb); more += 2) {
      thumb = _thumbWith(more);
    }
    return thumb;
  }

  _Digit _thumbWith(double more) {
    final _DigitForm own = form.digits.first;
    final double across = own.bend + more;
    final _Joint base = wrist
        .to(wrist.point(palmWidth * .28, palmLength * .16, form.size * .03))
        .splayed(own.spread + more * .25)
        .flexed(across);
    // It rolls in across the palm.
    final _Vector inward = wrist.side.times(-.8) + wrist.palm.times(.45 + .3 * _sinOf(across));
    return _digit(
      _Joint.of(base.at, base.ahead, base.ahead.across(inward), isRight: form.isRight),
      own.whole,
      _radius(form, own.width * 1.18),
      form.size * _thumbLength * own.length,
      _thumbBones,
      <double>[0, own.curl * 78, own.curl * 50],
    );
  }

  _Digit _digit(_Joint knuckle, double whole, double radius, double length, List<double> shares, List<double> bends) {
    final List<_Bone> bones = <_Bone>[];
    _Joint at = knuckle;
    double here = radius, left = whole;
    for (int bone = 0; bone < shares.length && left > 1e-3; bone++) {
      at = at.flexed(bends[bone]);
      final double part = math.min(1, left / shares[bone]);
      final _Joint end = at.on(length * shares[bone] * part);
      final double next = here + (radius * _narrower[bone] - here) * part;
      bones.add(_Bone(at.at, end.at, here, next, at.palm.times(-1)));
      here = next;
      at = end;
      left -= shares[bone];
    }
    final _Vector back = at.palm.times(-1);
    if (whole < 1) return _Digit(bones, null, _Bone(at.on(-here).at, at.on(form.size * .05).at, here * .5, here * .35, back));
    return _Digit(bones, form.claws > 0 ? _nail(at, here, length, back) : null, null);
  }

  /// It lies on the back of the last bone. On a finger of a single block it only goes on from the tip.
  _Bone _nail(_Joint tip, double radius, double length, _Vector back) {
    final bool isThin = radius < .8;
    final double bed = isThin ? 0 : math.min(length * .13, radius * 1.6) + radius * .5;
    final _Vector root = isThin ? tip.at : tip.on(radius * .5 - bed).at + back.times(radius * .42);
    final _Joint claw = tip.to(root).flexed(6 + 22 * math.min(1, form.claws));
    return _Bone(root, claw.on(bed + form.size * .12 * form.claws).at, radius * .66, radius * (form.claws > .3 ? .16 : .5), back);
  }
}
