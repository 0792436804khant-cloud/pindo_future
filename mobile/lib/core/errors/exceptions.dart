class ServerException implements Exception {
  final String message;
  final int? statusCode;

  /// Decoded JSON body of the error response, when there was one.
  final Object? data;

  const ServerException({required this.message, this.statusCode, this.data});

  @override
  String toString() => 'ServerException: $message (Status: $statusCode)';
}

class NetworkException implements Exception {
  final String message;

  const NetworkException({required this.message});

  @override
  String toString() => 'NetworkException: $message';
}
