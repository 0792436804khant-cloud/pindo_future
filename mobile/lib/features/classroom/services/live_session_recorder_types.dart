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
