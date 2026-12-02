import 'dart:js_interop';
import 'package:web/web.dart' as web;
import 'codec_capability_helper.dart';

/// Inspects browser WebRTC RTCRtpSender capabilities to select the best
/// supported modern codec (H.265 / AV1 / VP9) while preserving H.264 fallback.
CodecSelectionResult resolveOptimalVideoCodecs({
  List<String> preferredOrder = const ['h265', 'av1', 'vp9', 'h264', 'vp8'],
}) {
  final supported = <String>[];
  try {
    final caps = web.RTCRtpSender.getCapabilities('video');
    if (caps != null) {
      final codecs = caps.codecs.toDart;
      for (final c in codecs) {
        final mime = c.mimeType.toLowerCase();
        if (mime == 'video/h265' || mime == 'video/hevc') {
          if (!supported.contains('h265')) supported.add('h265');
        } else if (mime == 'video/av1') {
          if (!supported.contains('av1')) supported.add('av1');
        } else if (mime == 'video/vp9') {
          if (!supported.contains('vp9')) supported.add('vp9');
        } else if (mime == 'video/h264') {
          if (!supported.contains('h264')) supported.add('h264');
        } else if (mime == 'video/vp8') {
          if (!supported.contains('vp8')) supported.add('vp8');
        }
      }
    }
  } catch (_) {}

  String primary = 'h264';
  for (final pref in preferredOrder.map((e) => e.toLowerCase())) {
    if (supported.contains(pref)) {
      primary = pref;
      break;
    }
  }
  if (supported.isEmpty) {
    supported.addAll(const ['h264', 'vp8']);
  }

  final backup = primary == 'h264' ? 'vp8' : 'h264';
  return CodecSelectionResult(
    primaryCodec: primary,
    backupCodec: backup,
    hardwareAccelerated: primary == 'h264' || primary == 'h265' || primary == 'av1',
    detectedCapabilities: supported,
  );
}
