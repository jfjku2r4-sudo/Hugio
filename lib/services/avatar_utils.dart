import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;
import 'sync_service.dart';

/// يصغّر الصورة ويحوّلها JPEG (يُنفَّذ في isolate منفصل)
Uint8List makeAvatarThumb(Uint8List bytes) {
  final decoded = img.decodeImage(bytes);
  if (decoded == null) return bytes;
  final small = decoded.width >= decoded.height
      ? img.copyResize(decoded, width: decoded.width > 360 ? 360 : decoded.width)
      : img.copyResize(decoded, height: decoded.height > 360 ? 360 : decoded.height);
  return Uint8List.fromList(img.encodeJpg(small, quality: 80));
}

/// لو للمستخدم صورة على جهازه ومفيش صورة له في السحابة، يرفعها حتى تظهر لأصدقائه
Future<void> ensureAvatarUploaded(String code, String localPath) async {
  try {
    if (!OnlineSyncService.isConfigured || localPath.isEmpty) return;
    final f = File(localPath);
    if (!f.existsSync()) return;
    final prof = await OnlineSyncService.profileWithAvatar(code, force: true);
    if (prof['avatar'] != null) return;
    final bytes = await compute(makeAvatarThumb, await f.readAsBytes());
    await OnlineSyncService.uploadAvatar(code, base64Encode(bytes));
  } catch (_) {}
}
