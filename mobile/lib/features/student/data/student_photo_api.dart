import 'dart:typed_data';

import 'package:pindo_future_mobile/core/network/api_client.dart';
import 'package:pindo_future_mobile/features/auth/data/datasources/auth_local_datasource.dart';

/// The signed-in student's own account photo, saved on the server (/student/photo).
class StudentPhotoApi {
  final ApiClient apiClient;
  final Future<String?> Function() tokenProvider;

  StudentPhotoApi({ApiClient? apiClient, Future<String?> Function()? tokenProvider})
      : apiClient = apiClient ?? ApiClient(),
        tokenProvider = tokenProvider ?? (() => AuthLocalDataSourceImpl().getToken());

  /// Returns the address of the saved photo.
  Future<String?> upload(Uint8List bytes) async {
    // PNG starts with 0x89 'P'; everything else from the pickers is JPEG.
    final isPng = bytes.length > 3 && bytes[0] == 0x89 && bytes[1] == 0x50;
    final res = await apiClient.postMultipartBytes(
      '/student/photo',
      fileField: 'image',
      bytes: bytes,
      filename: 'photo.${isPng ? 'png' : 'jpg'}',
      fields: const {},
      token: await tokenProvider(),
      timeout: const Duration(minutes: 2),
    );
    final data = res is Map ? res['data'] : null;
    return data is Map ? data['avatar_url']?.toString() : null;
  }

  Future<void> remove() async {
    await apiClient.delete('/student/photo', token: await tokenProvider());
  }
}
