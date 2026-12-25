typedef Point = ({double x, double y, double z});

/// A line of sight in the coordinates of blocks: a point on it and the direction away from
/// the viewer.
typedef Sight = ({Point through, Point along});
