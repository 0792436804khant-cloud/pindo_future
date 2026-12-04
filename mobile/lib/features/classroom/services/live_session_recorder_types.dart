import 'dart:typed_data';

class LiveRecordingResult {
  final Uint8List bytes;
  final String mimeType;
  final String filename;
  final int durationSeconds;
  final String qualityLabel;
  final int videoBitsPerSecond;

  const LiveRecordingResult({
    required this.bytes,
    required this.mimeType,
    required this.filename,
    required this.durationSeconds,
    this.qualityLabel = 'HD 720p',
    this.videoBitsPerSecond = 2200000,
  });

  int get sizeBytes => bytes.length;
}
