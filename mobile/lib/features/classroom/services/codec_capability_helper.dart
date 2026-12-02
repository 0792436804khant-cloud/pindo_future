export 'codec_capability_helper_stub.dart'
    if (dart.library.js_interop) 'codec_capability_helper_web.dart';

class CodecSelectionResult {
  final String primaryCodec;
  final String backupCodec;
  final bool hardwareAccelerated;
  final List<String> detectedCapabilities;

  const CodecSelectionResult({
    required this.primaryCodec,
    required this.backupCodec,
    required this.hardwareAccelerated,
    this.detectedCapabilities = const [],
  });
}
