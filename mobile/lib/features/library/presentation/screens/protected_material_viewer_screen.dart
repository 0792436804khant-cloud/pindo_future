import 'package:flutter/material.dart';
import '../../../../core/security/anti_piracy_shield.dart';
import '../../../classroom/presentation/widgets/enhanced_dynamic_watermark.dart';
import '../widgets/protected_material_frame.dart';

class ProtectedMaterialViewerScreen extends StatelessWidget {
  final String title;
  final String materialUrl;
  final String fileType;
  final String watermarkText;

  const ProtectedMaterialViewerScreen({
    super.key,
    required this.title,
    required this.materialUrl,
    required this.fileType,
    required this.watermarkText,
  });

  @override
  Widget build(BuildContext context) {
    return AntiPiracyShield(
      studentName: watermarkText.isNotEmpty ? watermarkText : 'طالب موثق',
      studentId: 'MAT_${watermarkText.hashCode.abs()}',
      studentEmail: 'protected@pindofuture.com',
      blockDisplayCapture: true,
      child: Scaffold(
        backgroundColor: const Color(0xFF070B14),
        appBar: AppBar(
          backgroundColor: const Color(0xFF0F172A),
          elevation: 0,
          title: Text(
            title,
            style: const TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.bold),
          ),
          leading: IconButton(
            icon: const Icon(Icons.arrow_back, color: Colors.white),
            onPressed: () => Navigator.of(context).pop(),
          ),
        ),
        body: Stack(
          children: [
            Positioned.fill(
              child: ProtectedMaterialFrame(
                materialUrl: materialUrl,
                fileType: fileType,
              ),
            ),
            IgnorePointer(
              child: EnhancedDynamicWatermark(
                studentName: watermarkText.isNotEmpty ? watermarkText : 'طالب موثق',
                studentId: 'DRM_${watermarkText.hashCode.abs()}',
              ),
            ),
          ],
        ),
      ),
    );
  }
}
