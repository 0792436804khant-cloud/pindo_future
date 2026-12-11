import 'dart:typed_data';

class LiveRecordingResult {
  final Uint8List? bytes;
  final int sizeBytes;
  final String mimeType;
  final String filename;
  final int durationSeconds;
  final String qualityLabel;
  final int videoBitsPerSecond;
  final String? localFilePath;
  final Object? webBlob;

  const LiveRecordingResult({
    this.bytes,
    int? sizeBytes,
    required this.mimeType,
    required this.filename,
    required this.durationSeconds,
    this.qualityLabel = 'HD 720p',
    this.videoBitsPerSecond = 2200000,
    this.localFilePath,
    this.webBlob,
  }) : sizeBytes = sizeBytes ?? (bytes != null ? bytes.length : 0);

  bool get hasMediaData =>
      sizeBytes > 0 || (bytes != null && bytes!.isNotEmpty) || localFilePath != null || webBlob != null;
}

/// Every class recording is kept at 720p and about 1 Mbps (~450 MB per hour of class), whatever
/// the live stream quality, so a library of a thousand lessons stays affordable to store.
class RecordingLimits {
  RecordingLimits._();

  static const int maxWidth = 1280;
  static const int maxHeight = 720;
  static const int maxFps = 25;
  static const int videoBitsPerSecond = 1000000;
  static const int audioBitsPerSecond = 64000;
  static const String label = 'HD 720p';

  static int width(int? requested) => (requested ?? maxWidth).clamp(320, maxWidth);
  static int height(int? requested) => (requested ?? maxHeight).clamp(180, maxHeight);
  static int fps(int? requested) => (requested ?? maxFps).clamp(10, maxFps);
  static int bitrate(int? requested) => (requested ?? videoBitsPerSecond).clamp(300000, videoBitsPerSecond);
}
