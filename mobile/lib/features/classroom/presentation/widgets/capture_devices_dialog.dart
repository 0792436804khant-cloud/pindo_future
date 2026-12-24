import 'package:flutter/material.dart';
import 'package:livekit_client/livekit_client.dart' show MediaDevice;

import '../../services/capture_devices.dart';

const _bg = Color(0xFF1E293B);
const _card = Color(0xFF0F172A);
const _border = Color(0xFF334155);
const _accent = Color(0xFF00E5FF);
const _red = Color(0xFFEF4444);

/// The teacher's cameras and microphones on a computer: which one is used, and a tap to change it
/// without leaving the class.
class CaptureDevicesDialog extends StatefulWidget {
  final CaptureDevices devices;
  const CaptureDevicesDialog({super.key, required this.devices});

  @override
  State<CaptureDevicesDialog> createState() => _CaptureDevicesDialogState();
}

class _CaptureDevicesDialogState extends State<CaptureDevicesDialog> {
  bool _busy = false;
  String? _error;

  Future<void> _choose(CaptureKind kind, MediaDevice? device) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final error = await widget.devices.choose(kind, device);
    if (!mounted) return;
    setState(() {
      _busy = false;
      _error = error;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Dialog(
        backgroundColor: _bg,
        insetPadding: const EdgeInsets.all(16),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 440, maxHeight: 620),
          child: ListenableBuilder(
            listenable: widget.devices,
            builder: (context, _) => Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsetsDirectional.fromSTEB(18, 12, 8, 0),
                  child: Row(
                    children: [
                      const Expanded(
                        child: Text(
                          'الكاميرا والمايك',
                          style: TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.bold),
                        ),
                      ),
                      if (_busy)
                        const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2, color: _accent),
                        ),
                      IconButton(
                        tooltip: 'إغلاق',
                        onPressed: () => Navigator.of(context).pop(),
                        icon: const Icon(Icons.close, color: Colors.white70),
                      ),
                    ],
                  ),
                ),
                Flexible(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(18, 4, 18, 18),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const Text(
                          'نحفظ اختيارك في هذا الحاسوب للحصص القادمة.',
                          style: TextStyle(color: Colors.white70, fontSize: 12.5),
                        ),
                        if (_error != null) ...[
                          const SizedBox(height: 10),
                          Text(_error!, style: const TextStyle(color: Color(0xFFFCA5A5), fontSize: 12.5, height: 1.5)),
                        ],
                        _section(CaptureKind.camera, 'الكاميرا', Icons.videocam_rounded),
                        _section(CaptureKind.microphone, 'المايك', Icons.mic_rounded),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _section(CaptureKind kind, String title, IconData icon) {
    final devices = widget.devices;
    final list = devices.list(kind);
    final chosen = devices.chosen(kind);
    final inUse = devices.inUse(kind);
    final missing = devices.missingChoice(kind);

    return Padding(
      padding: const EdgeInsets.only(top: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(icon, size: 18, color: _accent),
              const SizedBox(width: 6),
              Text(title, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 14)),
            ],
          ),
          const SizedBox(height: 8),
          if (list.isEmpty)
            const Text('لا يوجد جهاز موصول.', style: TextStyle(color: _red, fontSize: 13))
          else ...[
            if (missing != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(
                  'الجهاز الذي اخترته «$missing» غير موصول الآن. نرجع إليه حين توصله.',
                  style: const TextStyle(color: Color(0xFFFBBF24), fontSize: 12.5, height: 1.5),
                ),
              ),
            _tile(
              key: Key('${kind.name}-default'),
              label: 'الجهاز الافتراضي في الحاسوب',
              selected: chosen == null,
              inUse: false,
              onTap: () => _choose(kind, null),
            ),
            for (final (index, device) in list.indexed)
              _tile(
                key: Key('${kind.name}-${device.deviceId}'),
                label: device.label.isEmpty ? '$title ${index + 1}' : device.label,
                selected: chosen?.deviceId == device.deviceId,
                inUse: inUse?.deviceId == device.deviceId,
                onTap: () => _choose(kind, device),
              ),
          ],
        ],
      ),
    );
  }

  Widget _tile({
    required Key key,
    required String label,
    required bool selected,
    required bool inUse,
    required VoidCallback onTap,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Semantics(
        button: true,
        selected: selected,
        child: Material(
          color: _card,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
            side: BorderSide(color: selected ? _accent : _border),
          ),
          child: InkWell(
            key: key,
            onTap: _busy ? null : onTap,
            borderRadius: BorderRadius.circular(10),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
              child: Row(
                children: [
                  Icon(
                    selected ? Icons.radio_button_checked : Icons.radio_button_off,
                    size: 18,
                    color: selected ? _accent : Colors.white54,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      label,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: Colors.white, fontSize: 13),
                    ),
                  ),
                  if (inUse)
                    const Text('يعمل الآن', style: TextStyle(color: Color(0xFF34D399), fontSize: 11.5)),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
