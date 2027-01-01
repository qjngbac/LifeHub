import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:lifehub/features/media/application/media_cover_storage.dart';
import 'package:path/path.dart' as p;

void main() {
  late Directory tempRoot;

  setUp(() async {
    tempRoot = await Directory.systemTemp.createTemp('media_cover_test_');
  });

  tearDown(() async {
    if (await tempRoot.exists()) {
      await tempRoot.delete(recursive: true);
    }
  });

  test('saveCoverFromFile resizes large poster and stores inside managed dir', () async {
    final source = File(p.join(tempRoot.path, 'big_poster.png'));
    final rawImage = img.Image(width: 1440, height: 2160);
    img.fill(rawImage, color: img.ColorRgb8(40, 120, 210));
    await source.writeAsBytes(img.encodePng(rawImage), flush: true);

    final savedPath = await MediaCoverStorage.saveCoverFromFile(
      source.path,
      storageRoot: tempRoot,
    );
    final savedFile = File(savedPath);
    expect(await savedFile.exists(), isTrue);
    expect(
      p.isWithin(
        p.join(tempRoot.path, MediaCoverStorage.directoryName),
        savedFile.path,
      ),
      isTrue,
    );

    final decoded = img.decodeImage(await savedFile.readAsBytes());
    expect(decoded, isNotNull);
    expect(decoded!.width, lessThanOrEqualTo(MediaCoverStorage.maxWidth));
    expect(decoded.height, lessThanOrEqualTo(MediaCoverStorage.maxHeight));
  });

  test('deleteIfManaged removes managed cover but ignores external files', () async {
    final external = File(p.join(tempRoot.path, 'external.png'));
    final rawImage = img.Image(width: 100, height: 150);
    await external.writeAsBytes(img.encodePng(rawImage), flush: true);

    final managedPath = await MediaCoverStorage.saveCoverFromFile(
      external.path,
      storageRoot: tempRoot,
    );
    expect(await File(managedPath).exists(), isTrue);

    await MediaCoverStorage.deleteIfManaged(
      external.path,
      storageRoot: tempRoot,
    );
    expect(await external.exists(), isTrue);

    await MediaCoverStorage.deleteIfManaged(
      managedPath,
      storageRoot: tempRoot,
    );
    expect(await File(managedPath).exists(), isFalse);
  });
}
