import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

class ProtectedMaterialFrame extends StatelessWidget {
  final String materialUrl;
  final String fileType;

  const ProtectedMaterialFrame({
    super.key,
    required this.materialUrl,
    required this.fileType,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      color: const Color(0xFF0A0F1D),
      alignment: Alignment.center,
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.picture_as_pdf_rounded, size: 56, color: Color(0xFF00E5FF)),
          const SizedBox(height: 14),
          const Text(
            'مستند تعليمي محمي ببصمة الطالب',
            style: TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 16),
          ElevatedButton.icon(
            onPressed: () async {
              final uri = Uri.tryParse(materialUrl);
              if (uri != null && await canLaunchUrl(uri)) {
                await launchUrl(uri, mode: LaunchMode.inAppBrowserView);
              }
            },
            icon: const Icon(Icons.visibility_rounded),
            label: const Text('فتح المستند المحمي داخل العارض'),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF00E5FF),
              foregroundColor: Colors.black,
            ),
          ),
        ],
      ),
    );
  }
}
