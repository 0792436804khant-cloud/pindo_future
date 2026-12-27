import '../../../core/errors/exceptions.dart';
import '../../../core/network/api_client.dart';
import '../../auth/data/datasources/auth_local_datasource.dart';

/// Arabic text of a failed call; the server writes its refusals in Arabic.
String supportErrorMessage(Object error) => switch (error) {
      ServerException(:final message, :final statusCode) when (statusCode ?? 500) < 500 => message,
      NetworkException() => 'لا يوجد اتصال بالإنترنت. تحقّق منه ثم أعد المحاولة.',
      _ => 'تعذّر الإرسال الآن. أعد المحاولة بعد قليل.',
    };

class PickedPicture {
  final List<int> bytes;
  final String filename;

  const PickedPicture(this.bytes, this.filename);
}

class SupportMessage {
  final int id;
  final bool fromStaff;
  final String body;
  final String? imageUrl;
  final DateTime? createdAt;

  const SupportMessage({required this.id, required this.fromStaff, this.body = '', this.imageUrl, this.createdAt});

  factory SupportMessage.fromJson(Map<String, dynamic> json) => SupportMessage(
        id: (json['id'] as num?)?.toInt() ?? 0,
        fromStaff: json['from_staff'] == true,
        body: json['body']?.toString() ?? '',
        imageUrl: json['image_url']?.toString(),
        createdAt: DateTime.tryParse('${json['created_at']}')?.toLocal(),
      );
}

/// A conversation with the administration: a complaint about a receipt, a question or a report.
class SupportConversation {
  /// 'cases' or 'reports', as the server's addresses name them.
  final String type;
  final int id;
  final String title;
  final bool isOpen;
  final bool waitingForYou;
  final String statusLabel;
  final String? orderNumber;
  final String? lastMessage;
  final String? details;
  final String? reportedText;
  final String? decisionNote;
  final double? refundAmount;
  final String? refundReference;
  final int addedDays;
  final int addedSessions;

  /// What was bought, for a complaint about a receipt.
  final String? orderTitle;
  final double? orderAmount;
  final bool canWithdraw;
  final List<SupportMessage> messages;

  const SupportConversation({
    required this.type,
    required this.id,
    required this.title,
    this.isOpen = true,
    this.waitingForYou = false,
    this.statusLabel = '',
    this.orderNumber,
    this.lastMessage,
    this.details,
    this.reportedText,
    this.decisionNote,
    this.refundAmount,
    this.refundReference,
    this.addedDays = 0,
    this.addedSessions = 0,
    this.orderTitle,
    this.orderAmount,
    this.canWithdraw = false,
    this.messages = const [],
  });

  static String? _text(dynamic v) => v == null || v.toString().trim().isEmpty ? null : v.toString();

  factory SupportConversation.fromJson(Map<String, dynamic> json) {
    final order = json['order'] is Map ? json['order'] as Map : const {};
    return SupportConversation(
      type: json['type']?.toString() ?? 'cases',
      id: (json['id'] as num?)?.toInt() ?? 0,
      title: json['title']?.toString() ?? '',
      isOpen: json['is_open'] == true,
      waitingForYou: json['waiting_for_you'] == true,
      statusLabel: json['status_label']?.toString() ?? '',
      orderNumber: _text(json['order_number']),
      lastMessage: _text(json['last_message']),
      details: _text(json['details']),
      reportedText: _text(json['reported_text']),
      decisionNote: _text(json['decision_note']),
      refundAmount: (json['refund_amount'] as num?)?.toDouble(),
      refundReference: _text(json['refund_reference']),
      addedDays: (json['added_days'] as num?)?.toInt() ?? 0,
      addedSessions: (json['added_sessions'] as num?)?.toInt() ?? 0,
      orderTitle: [order['product_name'], order['title']].map(_text).nonNulls.join(' • '),
      orderAmount: (order['amount'] as num?)?.toDouble(),
      canWithdraw: json['can_withdraw'] == true,
      messages: (json['messages'] as List? ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(SupportMessage.fromJson)
          .toList(),
    );
  }
}

class SupportApi {
  SupportApi({ApiClient? apiClient, Future<String?> Function()? tokenProvider})
      : _api = apiClient ?? ApiClient(),
        _token = tokenProvider ?? (() => AuthLocalDataSourceImpl().getToken());

  final ApiClient _api;
  final Future<String?> Function() _token;

  Future<List<SupportConversation>> list() async {
    final response = await _api.get('/support/cases', token: await _token());
    final data = response is Map ? response['data'] : null;
    return data is List ? data.whereType<Map<String, dynamic>>().map(SupportConversation.fromJson).toList() : const [];
  }

  Future<SupportConversation> show(String type, int id) async =>
      _conversation(await _api.get('/support/$type/$id', token: await _token()));

  /// A question to the support team.
  Future<SupportConversation> ask(String category, String message, {PickedPicture? picture}) =>
      _send('/support/cases', {'category': category, 'message': message}, picture);

  /// A complaint about one receipt.
  Future<SupportConversation> complain(int orderId, String reason, String message, {PickedPicture? picture}) =>
      _send('/support/orders/$orderId/complaint', {'reason': reason, 'message': message}, picture);

  Future<SupportConversation> reply(String type, int id, String message, {PickedPicture? picture}) =>
      _send('/support/$type/$id/messages', {if (message.isNotEmpty) 'message': message}, picture);

  Future<SupportConversation> withdraw(int id) => _send('/support/cases/$id/withdraw', const {}, null);

  /// Reports a person or a message; returns the server's confirmation.
  Future<String> report({required String reason, String details = '', int? cohortChatMessageId, int? reportedUserId}) async {
    final response = await _api.post(
      '/compliance/report',
      token: await _token(),
      body: {
        'reason': reason,
        if (details.isNotEmpty) 'details': details,
        if (cohortChatMessageId != null) 'cohort_chat_message_id': cohortChatMessageId,
        if (reportedUserId != null) 'reported_user_id': reportedUserId,
      },
    );
    return (response is Map ? response['message']?.toString() : null) ?? 'وصلنا بلاغك.';
  }

  Future<SupportConversation> _send(String path, Map<String, String> fields, PickedPicture? picture) async {
    final token = await _token();
    return _conversation(picture == null
        ? await _api.post(path, body: fields, token: token)
        : await _api.postMultipartFiles(
            path,
            files: [(field: 'image', bytes: picture.bytes, filename: picture.filename)],
            fields: fields,
            token: token,
            timeout: const Duration(minutes: 2),
          ));
  }

  SupportConversation _conversation(dynamic response) =>
      SupportConversation.fromJson((response as Map)['data'] as Map<String, dynamic>);
}
