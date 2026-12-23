import 'package:image/image.dart' as im;
import 'package:iris_studio/pixels.dart';

extension Drawn on Pixels {
  im.Image get image => im.Image.fromBytes(
        width: width,
        height: height,
        bytes: bytes.buffer,
        bytesOffset: bytes.offsetInBytes,
        numChannels: 4,
      );
}
