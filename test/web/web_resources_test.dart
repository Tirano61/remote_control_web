// web/index.html and web/manifest.json name the icons a browser shows in tabs,
// bookmarks, shortcuts and installed apps. These check that every file they
// name is there and is what they say, and that nothing of Flutter's template is
// left. The icons themselves come from assets/icon/icon.png:
// tool/web_icons/generate_web_icons.py, docs/CORPORATE_BRANDING.md.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

/// Width, height and colour type of a PNG, from its IHDR chunk.
({int width, int height, int colourType}) readPngHeader(String path) {
  final bytes = File(path).readAsBytesSync();
  const signature = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A];
  expect(bytes.length, greaterThan(26), reason: '$path is too short');
  expect(bytes.sublist(0, 8), signature, reason: '$path is not a PNG');
  expect(ascii.decode(bytes.sublist(12, 16)), 'IHDR', reason: path);
  final header = ByteData.sublistView(bytes, 16, 26);
  return (
    width: header.getUint32(0),
    height: header.getUint32(4),
    colourType: header.getUint8(9),
  );
}

void main() {
  final index = File('web/index.html').readAsStringSync();
  final manifest =
      jsonDecode(File('web/manifest.json').readAsStringSync())
          as Map<String, dynamic>;
  final icons = (manifest['icons'] as List).cast<Map<String, dynamic>>();

  String? linkHref(String rel) =>
      RegExp('<link rel="$rel"[^>]*href="([^"]+)"').firstMatch(index)?.group(1);

  test('index.html names the favicon, the touch icon and the manifest', () {
    expect(linkHref('icon'), 'favicon.png');
    expect(linkHref('manifest'), 'manifest.json');
    final touchIcon = linkHref('apple-touch-icon');
    expect(touchIcon, isNotNull);
    expect(File('web/$touchIcon').existsSync(), isTrue);
  });

  test('the favicon is 32 x 32, for tabs on high density screens too', () {
    final favicon = readPngHeader('web/favicon.png');

    expect((favicon.width, favicon.height), (32, 32));
  });

  test('every icon of the manifest exists and has the size it declares', () {
    for (final icon in icons) {
      final src = icon['src'] as String;
      final png = readPngHeader('web/$src');

      expect('${png.width}x${png.height}', icon['sizes'], reason: src);
      expect(icon['type'], 'image/png', reason: src);
    }
  });

  test('192 and 512 px icons are there for any shape and for masks', () {
    String declared(Map<String, dynamic> icon) =>
        '${icon['purpose'] ?? 'any'} ${icon['sizes']}';

    expect(icons.map(declared).toSet(), {
      'any 192x192',
      'any 512x512',
      'maskable 192x192',
      'maskable 512x512',
    });
  });

  test('maskable icons are opaque up to the edge', () {
    // A launcher cuts them to its own shape: a transparent corner would show
    // whatever it puts behind. PNG colour types 0 and 2 have no alpha channel.
    for (final icon in icons.where((icon) => icon['purpose'] == 'maskable')) {
      final png = readPngHeader('web/${icon['src']}');

      expect([0, 2], contains(png.colourType), reason: '${icon['src']}');
    }
  });

  test("nothing of Flutter's template is left", () {
    expect(manifest['name'], isNot('remote_control_web'));
    expect(manifest['short_name'], isNot('remote_control_web'));
    expect(manifest['description'], isNot(contains('Flutter')));
    expect(manifest['background_color'], isNot('#0175C2'));
    expect(manifest['theme_color'], isNot('#0175C2'));
    expect(index, isNot(contains('A new Flutter project')));
    expect(index, isNot(contains('<title>remote_control_web</title>')));
  });
}
