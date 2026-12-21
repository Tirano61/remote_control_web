// assets/logo.png is drawn as it is: these check that it reaches the bundle and
// that CorporateLogo only leaves out the transparent bands around the oval.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remote_control_web/features/auth/presentation/widgets/auth_scaffold.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late ui.Image image;
  late ByteData pixels;

  setUpAll(() async {
    final codec = await ui.instantiateImageCodec(
      File(CorporateLogo.asset).readAsBytesSync(),
    );
    image = (await codec.getNextFrame()).image;
    pixels = (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!;
  });

  bool isTransparentRow(int y) {
    for (var x = 0; x < image.width; x++) {
      if (pixels.getUint8((y * image.width + x) * 4 + 3) != 0) return false;
    }
    return true;
  }

  test('is bundled with the application', () async {
    // Registered in pubspec.yaml: without it the login page draws an error box
    // where the logo goes.
    final bundled = await rootBundle.load(CorporateLogo.asset);

    expect(bundled.lengthInBytes, File(CorporateLogo.asset).lengthSync());
  });

  test('is cropped only where it is transparent, and no further', () {
    // BoxFit.cover into a box of CorporateLogo.aspectRatio keeps the whole width
    // and crops the same number of rows above and below.
    final cropped =
        ((image.height - image.width / CorporateLogo.aspectRatio) / 2 - 1e-9)
            .ceil();
    expect(cropped, greaterThan(0));

    for (var y = 0; y < cropped; y++) {
      expect(isTransparentRow(y), isTrue, reason: 'row $y is visible');
      final bottom = image.height - 1 - y;
      expect(
        isTransparentRow(bottom),
        isTrue,
        reason: 'row $bottom is visible',
      );
    }
    // The oval starts and ends within a row of the crop: no empty band is laid
    // out above or below it.
    expect(isTransparentRow(cropped) && isTransparentRow(cropped + 1), isFalse);
    expect(isTransparentRow(image.height - 1 - cropped), isFalse);
  });
}
