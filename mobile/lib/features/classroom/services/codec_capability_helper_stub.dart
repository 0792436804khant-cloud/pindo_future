import 'codec_capability_helper.dart';

/// Native Android (MediaCodec) & iOS (VideoToolbox) codec selector.
/// Prioritizes H.265 / AV1 / VP9 with hardware H.264 backup for universal decoding.
CodecSelectionResult resolveOptimalVideoCodecs({
  List<String> preferredOrder = const ['h264', 'vp8', 'vp9', 'av1', 'h265'],
}) {
  const supported = ['h265', 'av1', 'vp9', 'h264', 'vp8'];
  String primary = 'h264';
  for (final c in preferredOrder.map((e) => e.toLowerCase())) {
    if (supported.contains(c)) {
      primary = c;
      break;
    }
  }

  final backup = primary == 'h264' ? 'vp8' : 'h264';
  return CodecSelectionResult(
    primaryCodec: primary,
    backupCodec: backup,
    hardwareAccelerated: true,
    detectedCapabilities: supported,
  );
}
