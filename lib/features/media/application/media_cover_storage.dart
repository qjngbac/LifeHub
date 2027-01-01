import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';
import 'package:lifehub/l10n/app_localizations.dart';

/// 本地影视海报封面存储：从设备选图、按比例缩放压缩后保存到应用私有目录。
abstract final class MediaCoverStorage {
  static const directoryName = 'lifehub_media_covers';
  static const maxSourceBytes = 20 * 1024 * 1024;
  static const maxWidth = 720;
  static const maxHeight = 1080;

  static Future<Directory> applicationDirectory({Directory? storageRoot}) async {
    final base = storageRoot ?? await getApplicationSupportDirectory();
    return Directory(p.join(base.path, directoryName));
  }

  /// 调用系统图片选择器并导入封面，取消时返回 null。
  static Future<String?> pickAndSaveCover({Directory? storageRoot}) async {
    final picked = await FilePicker.platform.pickFiles(
      type: FileType.image,
      allowMultiple: false,
    );
    final sourcePath = picked?.files.singleOrNull?.path;
    if (sourcePath == null || sourcePath.trim().isEmpty) return null;
    return saveCoverFromFile(sourcePath, storageRoot: storageRoot);
  }

  /// 将本地图片复制到受管封面目录并做尺寸/体积压缩。
  static Future<String> saveCoverFromFile(
    String sourcePath, {
    Directory? storageRoot,
  }) async {
    final source = File(sourcePath);
    if (!await source.exists()) {
      throw ArgumentError.value(sourcePath, 'sourcePath', tr('所选图片不存在。'));
    }
    final byteLength = await source.length();
    if (byteLength > maxSourceBytes) {
      throw ArgumentError.value(sourcePath, 'sourcePath', tr('图片过大（超过 20 MB）。'));
    }

    final bytes = await source.readAsBytes();
    final directory = await applicationDirectory(storageRoot: storageRoot);
    await directory.create(recursive: true);

    final id = const Uuid().v4();
    final encoded = await _processCoverInIsolate(
      bytes,
      maxWidth: maxWidth,
      maxHeight: maxHeight,
    );
    if (encoded != null) {
      final target = File(p.join(directory.path, '$id.jpg'));
      await target.writeAsBytes(encoded, flush: true);
      return target.path;
    }

    final ext = p.extension(source.path).toLowerCase();
    final safeExt = ext.isEmpty || ext.length > 8 ? '.img' : ext;
    final target = File(p.join(directory.path, '$id$safeExt'));
    await target.writeAsBytes(bytes, flush: true);
    return target.path;
  }

  static Future<Uint8List?> _processCoverInIsolate(
    Uint8List sourceBytes, {
    required int maxWidth,
    required int maxHeight,
  }) =>
      Isolate.run(() {
        final decoded = img.decodeImage(sourceBytes);
        if (decoded == null) return null;
        var processed = img.bakeOrientation(decoded);
        if (processed.width > maxWidth || processed.height > maxHeight) {
          final widthScale = maxWidth / processed.width;
          final heightScale = maxHeight / processed.height;
          final scale = widthScale < heightScale ? widthScale : heightScale;
          processed = img.copyResize(
            processed,
            width: (processed.width * scale).round().clamp(1, maxWidth),
            height: (processed.height * scale).round().clamp(1, maxHeight),
            interpolation: img.Interpolation.linear,
          );
        }
        return Uint8List.fromList(img.encodeJpg(processed, quality: 82));
      });

  /// 仅当路径位于受管封面目录内时清理旧封面文件。
  static Future<void> deleteIfManaged(
    String? coverPath, {
    Directory? storageRoot,
  }) async {
    if (coverPath == null || coverPath.trim().isEmpty) return;
    final directory = await applicationDirectory(storageRoot: storageRoot);
    final file = File(coverPath);
    if (!p.isWithin(directory.absolute.path, file.absolute.path)) return;
    if (await file.exists()) {
      await file.delete();
    }
  }
}
