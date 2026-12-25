import 'dart:math' as math;
import 'dart:typed_data';

import 'host.dart' show MapBounds;
import 'iris_data.dart';
import 'iris_options.dart';
import 'pixels.dart';

/// Reuses the stops and invalid-sample colour from Iris NoisePalette.
enum NoiseColours {
  terrain(NoisePalettes.terrain),
  signed(NoisePalettes.signed),
  grayscale(NoisePalettes.grayscale);

  final NoisePalette palette;
  const NoiseColours(this.palette);
  int color(double value) => value.isFinite ? lookup[slot(value)] : palette.invalid;

  int slot(double value) {
    final double t = (value - palette.minimum) / (palette.maximum - palette.minimum);
    return (t.clamp(0, 1) * 255).round();
  }

  static final _tables = <NoiseColours, List<int>>{};
  List<int> get lookup => _tables.putIfAbsent(
    this,
    () => List.generate(256, (index) {
      final List<int> stops = palette.stops;
      final t = index * (stops.length - 1) / 255;
      final lo = t.floor(), hi = t.ceil();
      int channel(int offset) {
        final a = (stops[lo] >> offset) & 255, b = (stops[hi] >> offset) & 255;
        return (a + (b - a) * (t - lo)).round();
      }

      return (channel(16) << 16) | (channel(8) << 8) | channel(0);
    }),
  );
}

class NoiseStats {
  final MapBounds box;
  double min = double.infinity, max = double.negativeInfinity;
  double _sum = 0;
  int invalid = 0, clipped = 0;
  int get count => box.samples - invalid;
  double get mean => count == 0 ? double.nan : _sum / count;
  final histogram = List<int>.filled(64, 0);

  NoiseStats(NoiseGrid grid, this.box) {
    if (box.x0 < 0 || box.z0 < 0 || box.x1 > grid.size || box.z1 > grid.size ||
        box.x0 >= box.x1 || box.z0 >= box.z1) {
      throw const FormatException('Invalid noise selection.');
    }
    final Float32List data = grid.data;
    double low = min, high = max, sum = 0;
    for (int z = box.z0; z < box.z1; z++) {
      for (int i = z * grid.size + box.x0; i < z * grid.size + box.x1; i++) {
        final double v = data[i];
        if (!v.isFinite) {
          invalid++;
          continue;
        }
        sum += v;
        if (v < 0 || v > 1) clipped++;
        if (v < low) low = v;
        if (v > high) high = v;
        histogram[v <= 0 ? 0 : v >= 1 ? 63 : (v * 63).round()]++;
      }
    }
    min = low;
    max = high;
    _sum = sum;
  }

  Pixels distribution(NoiseColours palette) {
    final peak = math.max(1, histogram.reduce(math.max));
    final canvas = Pixels(512, 46);
    for (int x = 0; x < 512; x++) {
      final c = palette.color(x / 511);
      final height = (histogram[x ~/ 8] / peak * 33).round();
      for (int y = 0; y < 46; y++) {
        if (y >= 38 || y >= 35 - height && y < 35 && x % 8 < 7) {
          canvas.rgba[y * 512 + x] = Pixels.opaque(c);
        }
      }
    }
    return canvas;
  }

}

class NoiseGrid {
  final Float32List data;
  final int size;
  late final stats = NoiseStats(this, MapBounds(0, 0, size, size));
  int get invalid => stats.invalid;
  int get clipped => stats.clipped;
  double get min => stats.min;
  double get max => stats.max;
  List<int> get histogram => stats.histogram;
  Pixels distribution(NoiseColours palette) => stats.distribution(palette);
  NoiseGrid(this.data, this.size) {
    if (data.length != size * size || size < 1) {
      throw const FormatException('Incomplete grid');
    }
  }
  double at(int x, int y) =>
      data[y.clamp(0, size - 1) * size + x.clamp(0, size - 1)];
  NoiseGrid fitted() {
    if (min >= max) return this;
    final double low = min, range = max - min;
    final Float32List out = Float32List(data.length);
    for (int i = 0; i < out.length; i++) {
      out[i] = (data[i] - low) / range;
    }
    return NoiseGrid(out, size);
  }

  Pixels image({
    NoiseColours colours = NoiseColours.terrain,
    bool relief = false,
    int turn = 0,
    double elevation = 1,
  }) {
    if (relief) return _terrain(colours, turn, elevation);
    final canvas = Pixels(size, size);
    final Uint32List table = Uint32List.fromList(
        <int>[for (final int rgb in colours.lookup) Pixels.opaque(rgb)]);
    final int invalid = Pixels.opaque(colours.color(double.nan));
    final bool signed = colours == NoiseColours.signed;
    final Uint32List rgba = canvas.rgba;
    for (int i = 0; i < rgba.length; i++) {
      final double v = data[i], t = signed ? (v + 1) / 2 : v;
      rgba[i] = !v.isFinite ? invalid : table[t <= 0 ? 0 : t >= 1 ? 255 : (t * 255).round()];
    }
    return canvas;
  }

  // Trace each vertical screen column from the nearest edge to the back
  // of the field. A descending horizon hides slopes behind nearer ridges.
  // Lighting comes from the rotated height gradients, independent of zoom.
  Pixels _terrain(NoiseColours colours, int turn, double elevation) {
    final n=size.clamp(176,512), width=4*n;
    final span=n*.34*elevation.clamp(.01,1.08);
    final base=(span+n*.065).ceil();
    final height=base+2*n+(n*.04).ceil();
    final image=Pixels(width,height);
    final rgba=image.rgba;
    final gain=colours==NoiseColours.signed ? .5 : 1.0;
    final cells=Float32List(size*size);
    final pixels=Uint32List(size*size);
    final last=size-1;
    for(int z=0;z<size;z++) {
      for(int x=0;x<size;x++) {
        final i=z*size+x;
        final v=switch(turn%4) {
          1=>at(z,last-x),2=>at(last-x,last-z),3=>at(last-z,x),_=>data[i],
        };
        cells[i]=v.isFinite ? (gain*v+1-gain).clamp(0,1) : 0;
        pixels[i]=colours.color(v);
      }
    }
    int tint(int color,double light) {
      int channel(int shift)=>(((color>>shift)&255)*light).round().clamp(0,255);
      return 0xff000000 | channel(16) | (channel(8)<<8) | (channel(0)<<16);
    }
    final normalScale=last*span/(4*n);
    for(int z=0;z<size;z++) {
      for(int x=0;x<size;x++) {
        final i=z*size+x;
        final dx=(cells[x==last ? i : i+1]-cells[x==0 ? i : i-1])*normalScale;
        final dz=(cells[z==last ? i : i+size]-cells[z==0 ? i : i-size])*normalScale;
        final diffuse=(.82+.54*dx-.18*dz)/math.sqrt(1+dx*dx+dz*dz);
        final direct=math.max(0.0,diffuse);
        // Low-angle skylight keeps valleys readable without washing out crests.
        pixels[i]=tint(pixels[i],.43+.69*direct+.08*cells[i]);
      }
    }
    int mix(int a,int b,double t) {
      final w=(t*256).round(),v=256-w;
      return 0xff000000 |
        ((((a&0xff00ff)*v+(b&0xff00ff)*w)>>>8)&0xff00ff) |
        ((((a&0xff00)*v+(b&0xff00)*w)>>>8)&0xff00);
    }
    final step=last/n;
    for(int col=0;col<width;col++) {
      final diff=(col+.5)/2-n;
      final front=2*n-diff.abs();
      final bottom=(base+front).round();
      int horizon=bottom;
      for(int d=0;d<=n-diff.abs()+.5;d++) {
        final x=((n+math.min(0.0,diff)-d)*step).clamp(0.0,last.toDouble());
        final z=((n-math.max(0.0,diff)-d)*step).clamp(0.0,last.toDouble());
        final a=x.floor(), b=z.floor(), u=x-a,v=z-b;
        final i=b*size+a, j=a==last ? i : i+1, next=b==last ? 0 : size;
        final value=(cells[i]*(1-u)+cells[j]*u)*(1-v)+
            (cells[i+next]*(1-u)+cells[j+next]*u)*v;
        final y=(base+front-2*d-value*span-n*.035).round().clamp(0,height-1);
        if(y>=horizon) continue;
        final color=mix(mix(pixels[i],pixels[j],u),mix(pixels[i+next],pixels[j+next],u),v);
        if(d==0) {
          final wall=col<n*2 ? 0xff534537 : 0xff40352a;
          for(int k=y+1;k<horizon;k++) {
            rgba[k*width+col]=mix(wall,0xff292420,1-(horizon-k)/math.max(span,horizon-y));
          }
          rgba[y*width+col]=color;
        } else {
          for(int k=y;k<horizon;k++) {
            rgba[k*width+col]=color;
          }
        }
        horizon=y;
      }
    }
    return image;
  }
}
