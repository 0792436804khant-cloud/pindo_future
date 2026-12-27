import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:pindo_future_mobile/core/network/api_client.dart';
import 'package:pindo_future_mobile/features/auth/data/datasources/auth_local_datasource.dart';
import '../domain/entities/cohort_chat_message.dart';

class CohortSummary {
  final String cohortId;
  final String cohortName;
  final String subject;
  final String academicLevel;
  final String? lastMessageText;
  final String? lastMessageTime;
  final String? lastMessageSender;
  final int unreadCount;
  final int membersCount;
  final bool isLiveNow;

  const CohortSummary({
    required this.cohortId,
    required this.cohortName,
    required this.subject,
    required this.academicLevel,
    this.lastMessageText,
    this.lastMessageTime,
    this.lastMessageSender,
    this.unreadCount = 0,
    this.membersCount = 42,
    this.isLiveNow = false,
  });

  factory CohortSummary.fromJson(Map<String, dynamic> json) {
    return CohortSummary(
      cohortId: json['cohort_id']?.toString() ?? '',
      cohortName: json['cohort_name']?.toString() ?? 'فوج دراسي',
      subject: json['subject']?.toString() ?? 'مادة دراسية',
      academicLevel: json['academic_level']?.toString() ?? 'ثانوي',
      lastMessageText: json['last_message_text']?.toString(),
      lastMessageTime: json['last_message_time']?.toString(),
      lastMessageSender: json['last_message_sender']?.toString(),
      unreadCount: json['unread_count'] is num ? (json['unread_count'] as num).toInt() : 0,
      membersCount: json['members_count'] is num ? (json['members_count'] as num).toInt() : 1,
      isLiveNow: json['is_live_now'] == true,
    );
  }
}

class CohortChatService {
  static final CohortChatService _instance = CohortChatService._internal();
  factory CohortChatService() => _instance;

  CohortChatService._internal();

  final Map<String, List<CohortChatMessage>> _messagesByCohort = {};
  final List<CohortSummary> _summaries = [];
  final ValueNotifier<List<CohortSummary>> summariesNotifier = ValueNotifier<List<CohortSummary>>([]);
  final ValueNotifier<int> unreadCountNotifier = ValueNotifier<int>(0);

  void _notifySummaryChanges() {
    summariesNotifier.value = List.unmodifiable(_summaries);
    unreadCountNotifier.value = getTotalUnreadCount();
  }

  @visibleForTesting
  void seedForTesting() {
    _messagesByCohort.clear();
    _summaries.clear();
    _initPreSeededMessages();
    _summaries.addAll(const [
      CohortSummary(
        cohortId: 'COHORT_BAC27_MATH',
        cohortName: 'فوج النخبة للبكالوريا — الرياضيات (شعبة علوم تجريبية ورياضي)',
        subject: 'الرياضيات',
        academicLevel: 'ثالثة ثانوي',
        lastMessageText: 'جاهزون للحصة يا أستاذ ومعنا كراس التمارين جاهز 🌟',
        lastMessageTime: 'منذ 20 د',
        lastMessageSender: 'مريم بن زينة',
        unreadCount: 3,
        membersCount: 42,
        isLiveNow: true,
      ),
      CohortSummary(
        cohortId: 'SES_CURIE_01',
        cohortName: 'فوج التفوق في العلوم الفيزيائية والكيمياء',
        subject: 'العلوم الفيزيائية',
        academicLevel: 'ثالثة ثانوي',
        lastMessageText: 'تم رفع ملخص قوانين نيوتن وحركة الكواكب والأقمار الاصطناعية...',
        lastMessageTime: 'منذ 3 ساعات',
        lastMessageSender: 'الأستاذة كريمة بلقاسم',
        unreadCount: 1,
        membersCount: 38,
        isLiveNow: false,
      ),
      CohortSummary(
        cohortId: 'COHORT_1AS_SCI',
        cohortName: 'الفوج النموذجي — أولى ثانوي جذع مشترك علوم',
        subject: 'الرياضيات',
        academicLevel: 'أولى ثانوي',
        lastMessageText: 'أعزائي طلبة السنة أولى ثانوي، مرحباً بكم في فوج الرياضيات...',
        lastMessageTime: 'منذ 6 ساعات',
        lastMessageSender: 'الأستاذ محمد أمين بن عيسى',
        unreadCount: 0,
        membersCount: 23,
        isLiveNow: false,
      ),
    ]);
    _notifySummaryChanges();
  }

  void _initPreSeededMessages() {
    const mathCohortId = 'COHORT_BAC27_MATH';
    const mathCohortName = 'فوج النخبة للبكالوريا — الرياضيات (شعبة علوم تجريبية ورياضي)';

    _messagesByCohort[mathCohortId] = [
      CohortChatMessage(
        id: 'm1',
        cohortId: mathCohortId,
        cohortName: mathCohortName,
        senderId: 'TCH_01',
        senderName: 'الأستاذ محمد أمين بن عيسى',
        senderRole: 'teacher',
        text: 'مرحباً بجميع طلبة فوج النخبة للبكالوريا 2026 🎯 تم إنشاء وتفعيل غرفة المحادثة الرسمية لفوجنا. هنا نتبادل الأسئلة، الملخصات، وروابط الحصص التفاعلية المباشرة.',
        isPinned: true,
        timestamp: DateTime.now().subtract(const Duration(hours: 5)),
        reactions: const ['❤️', '🔥', '👏'],
      ),
      CohortChatMessage(
        id: 'm2',
        cohortId: mathCohortId,
        cohortName: mathCohortName,
        senderId: 'TCH_01',
        senderName: 'الأستاذ محمد أمين بن عيسى',
        senderRole: 'teacher',
        text: 'إليكم السلسلة النموذجية رقم 03 في المتتاليات العددية والبرهان بالتراجع مع سلم التنقيط المعتمد:',
        messageType: 'file',
        fileName: 'سلسلة_تمارين_المتتاليات_والدوال_العددية_BAC26.pdf',
        fileSizeBytes: 2450000,
        timestamp: DateTime.now().subtract(const Duration(hours: 4)),
        reactions: const ['👍', '❤️'],
      ),
      CohortChatMessage(
        id: 'm3',
        cohortId: mathCohortId,
        cohortName: mathCohortName,
        senderId: 'STU_01',
        senderName: 'كريم بلقاسم',
        senderRole: 'student',
        text: 'السلام عليكم يا أستاذ، شكراً جزيلاً على السلسلة! بالنسبة للتمرين الثاني السؤال 3 (دراسة اتجاه التغير)، هل الأفضل دراسة إشارة الفرق أم بالتراجع؟',
        timestamp: DateTime.now().subtract(const Duration(hours: 2, minutes: 30)),
      ),
      CohortChatMessage(
        id: 'm4',
        cohortId: mathCohortId,
        cohortName: mathCohortName,
        senderId: 'TCH_01',
        senderName: 'الأستاذ محمد أمين بن عيسى',
        senderRole: 'teacher',
        text: 'وعليكم السلام يا كريم. كلاهما صحيح، لكن دراسة إشارة الفرق U(n+1) - U(n) أسرع وأضمن للوقت، ونستعين فيها بحصر الدالة المرافقة. وسنشرحها بالتفصيل في لايف اليوم إن شاء الله 📐',
        timestamp: DateTime.now().subtract(const Duration(hours: 2)),
        reactions: const ['🔥', '👍'],
      ),
      CohortChatMessage(
        id: 'm5',
        cohortId: mathCohortId,
        cohortName: mathCohortName,
        senderId: 'TCH_01',
        senderName: 'الأستاذ محمد أمين بن عيسى',
        senderRole: 'teacher',
        text: 'رابط القاعة التفاعلية المباشرة لحصة اليوم المخصصة لحل المسائل الرسمية:',
        messageType: 'link',
        linkUrl: 'https://pindofuture.com/live/SES_MATH_BAC_01',
        linkTitle: 'غرفة البث المباشر: حل المسائل النموذجية والامتحانات الرسمية',
        timestamp: DateTime.now().subtract(const Duration(minutes: 45)),
        reactions: const ['🔥', '❤️'],
      ),
      CohortChatMessage(
        id: 'm6',
        cohortId: mathCohortId,
        cohortName: mathCohortName,
        senderId: 'STU_02',
        senderName: 'مريم بن زينة',
        senderRole: 'student',
        text: 'جاهزون للحصة يا أستاذ ومعنا كراس التمارين جاهز 🌟',
        timestamp: DateTime.now().subtract(const Duration(minutes: 20)),
        reactions: const ['👏'],
      ),
    ];

    // Physics Cohort
    const physCohortId = 'SES_CURIE_01';
    const physCohortName = 'فوج التفوق في العلوم الفيزيائية والكيمياء';
    _messagesByCohort[physCohortId] = [
      CohortChatMessage(
        id: 'p1',
        cohortId: physCohortId,
        cohortName: physCohortName,
        senderId: 'TCH_02',
        senderName: 'الأستاذة كريمة بلقاسم',
        senderRole: 'teacher',
        text: 'أهلاً بكم في غرفة محادثة فوج الفيزياء. موعد حصتنا القادمة يوم الأربعاء على 17:30.',
        isPinned: true,
        timestamp: DateTime.now().subtract(const Duration(days: 1)),
        reactions: const ['👍'],
      ),
      CohortChatMessage(
        id: 'p2',
        cohortId: physCohortId,
        cohortName: physCohortName,
        senderId: 'TCH_02',
        senderName: 'الأستاذة كريمة بلقاسم',
        senderRole: 'teacher',
        text: 'تم رفع ملخص قوانين نيوتن وحركة الكواكب والأقمار الاصطناعية في مكتبة الفوج.',
        messageType: 'file',
        fileName: 'ملخص_الميكانيكا_وقوانين_نيوتن_2026.pdf',
        fileSizeBytes: 1850000,
        timestamp: DateTime.now().subtract(const Duration(hours: 3)),
        reactions: const ['❤️'],
      ),
    ];

    // 1AS Cohort
    const sciCohortId = 'COHORT_1AS_SCI';
    const sciCohortName = 'الفوج النموذجي — أولى ثانوي جذع مشترك علوم';
    _messagesByCohort[sciCohortId] = [
      CohortChatMessage(
        id: 's1',
        cohortId: sciCohortId,
        cohortName: sciCohortName,
        senderId: 'TCH_01',
        senderName: 'الأستاذ محمد أمين بن عيسى',
        senderRole: 'teacher',
        text: 'أعزائي طلبة السنة أولى ثانوي، مرحباً بكم في فوج الرياضيات. استعدوا للفرض الأول الأسبوع القادم.',
        timestamp: DateTime.now().subtract(const Duration(hours: 6)),
        reactions: const ['👍'],
      ),
    ];
  }

  String _normalizeCohortId(String id) {
    if (id == '1' || id == 'COHORT_BAC27_MATH' || id.contains('BAC')) return 'COHORT_BAC27_MATH';
    if (id == '2' || id == 'COHORT_1AS_SCI') return 'COHORT_1AS_SCI';
    if (id.contains('CURIE') || id.contains('PHYS')) return 'SES_CURIE_01';
    return id;
  }

  List<CohortChatMessage> getMessages(String cohortId, {String? cohortName}) {
    final key = _normalizeCohortId(cohortId);
    if (!_messagesByCohort.containsKey(key)) {
      _messagesByCohort[key] = [];
    }
    return List.unmodifiable(_messagesByCohort[key]!);
  }

  /// Fetch all accessible cohort chat rooms for the authenticated teacher or student.
  Future<List<CohortSummary>> syncSummariesFromApi({String? token}) async {
    final resolvedToken = (token != null && token.isNotEmpty)
        ? token
        : await AuthLocalDataSourceImpl().getToken();
    if (resolvedToken == null || resolvedToken.isEmpty) {
      return getAllCohortSummaries();
    }

    final response = await ApiClient().get('/cohorts/chats', token: resolvedToken);
    if (response is Map<String, dynamic> && response['data'] is Map) {
      final data = Map<String, dynamic>.from(response['data'] as Map);
      final rooms = (data['rooms'] as List<dynamic>? ?? [])
          .whereType<Map>()
          .map((r) => CohortSummary.fromJson(Map<String, dynamic>.from(r)))
          .toList();
      _summaries
        ..clear()
        ..addAll(rooms);
      _notifySummaryChanges();
      return List.unmodifiable(_summaries);
    }
    return getAllCohortSummaries();
  }

  /// What the server said last time for each room: its version, and when the whole list came.
  final Map<String, ({String version, DateTime at, String token})> _roomVersions = {};

  /// Reading by others does not change the version, so the whole list is asked for now and then.
  static const Duration _fullRefresh = Duration(seconds: 30);

  /// Sync messages + real delivery/read receipts from backend API. While nothing changed in the
  /// room the server answers with one line, and the messages already here are returned.
  Future<List<CohortChatMessage>> fetchMessagesFromApi(
    String cohortId, {
    required String token,
    String? currentUserId,
    String? currentUserName,
  }) async {
    final key = _normalizeCohortId(cohortId);
    final api = ApiClient();
    final known = _roomVersions[key];
    final useVersion = known != null &&
        known.token == token &&
        _messagesByCohort.containsKey(key) &&
        DateTime.now().difference(known.at) < _fullRefresh;
    final response = await api.get(
      '/cohorts/$cohortId/chat/messages?receipts=counts${useVersion ? '&known_version=${known.version}' : ''}',
      token: token,
    );
    if (response is Map<String, dynamic> && response['data'] is Map) {
      final data = Map<String, dynamic>.from(response['data'] as Map);
      if (data['unchanged'] == true) return getMessages(cohortId);
      final version = data['version'];
      if (version is String) {
        _roomVersions[key] = (version: version, at: DateTime.now(), token: token);
      } else {
        _roomVersions.remove(key);
      }
      final rawMsgs = (data['messages'] as List<dynamic>? ?? [])
          .whereType<Map>()
          .map((m) => CohortChatMessage.fromJson(
                Map<String, dynamic>.from(m),
                currentUserId: currentUserId,
                currentUserName: currentUserName,
              ))
          .toList();
      _messagesByCohort[key] = rawMsgs;

      // Clear unread counter locally for this room once fetched/read
      final idx = _summaries.indexWhere((s) => s.cohortId == cohortId || s.cohortId == key);
      if (idx != -1 && _summaries[idx].unreadCount > 0) {
        final s = _summaries[idx];
        _summaries[idx] = CohortSummary(
          cohortId: s.cohortId,
          cohortName: s.cohortName,
          subject: s.subject,
          academicLevel: s.academicLevel,
          lastMessageText: rawMsgs.isNotEmpty ? rawMsgs.last.text : s.lastMessageText,
          lastMessageTime: rawMsgs.isNotEmpty ? 'الآن' : s.lastMessageTime,
          lastMessageSender: rawMsgs.isNotEmpty ? rawMsgs.last.senderName : s.lastMessageSender,
          unreadCount: 0,
          membersCount: s.membersCount,
          isLiveNow: s.isLiveNow,
        );
        _notifySummaryChanges();
      }

      return List.unmodifiable(rawMsgs);
    }
    return getMessages(cohortId);
  }

  /// Who has read one of my messages, and who has not. Asked for when the details are opened.
  Future<({List<ChatReaderInfo> read, List<ChatReaderInfo> unread})> fetchReaders(
    String cohortId,
    String messageId, {
    required String token,
  }) async {
    final response = await ApiClient().get('/cohorts/$cohortId/chat/messages/$messageId/readers', token: token);
    final data = response is Map && response['data'] is Map ? response['data'] as Map : const {};
    List<ChatReaderInfo> people(String field) => (data[field] as List<dynamic>? ?? [])
        .whereType<Map>()
        .map((p) => ChatReaderInfo.fromJson(Map<String, dynamic>.from(p)))
        .toList();
    return (read: people('read_by'), unread: people('unread_by'));
  }

  /// Post a real message (including images via base64) to the backend cohort chat room.
  Future<CohortChatMessage?> sendMessageToApi(
    CohortChatMessage message, {
    required String token,
    String? currentUserId,
    String? currentUserName,
  }) async {
    final api = ApiClient();
    final body = <String, dynamic>{
      'text': message.text,
      'message_type': message.messageType,
      if (message.imageBytes != null && message.imageBytes!.isNotEmpty)
        'image_base64': base64Encode(message.imageBytes!),
      if (message.imageUrl != null) 'image_url': message.imageUrl,
      if (message.linkUrl != null) 'link_url': message.linkUrl,
      if (message.linkTitle != null) 'link_title': message.linkTitle,
      if (message.fileName != null) 'file_name': message.fileName,
      if (message.fileSizeBytes != null) 'file_size_bytes': message.fileSizeBytes,
    };

    final response = await api.post('/cohorts/${message.cohortId}/chat/messages', body: body, token: token);
    if (response is Map<String, dynamic> && response['data'] is Map) {
      final saved = CohortChatMessage.fromJson(
        Map<String, dynamic>.from(response['data'] as Map),
        currentUserId: currentUserId,
        currentUserName: currentUserName,
      );
      final key = _normalizeCohortId(message.cohortId);
      final list = _messagesByCohort.putIfAbsent(key, () => []);
      list.add(saved);

      final idx = _summaries.indexWhere((s) => s.cohortId == message.cohortId || s.cohortId == key);
      if (idx != -1) {
        final s = _summaries[idx];
        _summaries[idx] = CohortSummary(
          cohortId: s.cohortId,
          cohortName: s.cohortName,
          subject: s.subject,
          academicLevel: s.academicLevel,
          lastMessageText: saved.text.isNotEmpty ? saved.text : (saved.fileName ?? 'رسالة جديدة'),
          lastMessageTime: 'الآن',
          lastMessageSender: saved.senderName,
          unreadCount: 0,
          membersCount: s.membersCount,
          isLiveNow: s.isLiveNow,
        );
        _notifySummaryChanges();
      }
      return saved;
    }
    return null;
  }

  Future<void> toggleReactionApi(String cohortId, String messageId, String emoji, {String? token}) async {
    addReaction(cohortId, messageId, emoji);
    final resolvedToken = (token != null && token.isNotEmpty) ? token : await AuthLocalDataSourceImpl().getToken();
    if (resolvedToken != null && resolvedToken.isNotEmpty && int.tryParse(messageId) != null) {
      await ApiClient().post('/cohorts/$cohortId/chat/messages/$messageId/react', body: {'emoji': emoji}, token: resolvedToken);
    }
  }

  Future<void> togglePinApi(String cohortId, String messageId, {String? token}) async {
    togglePin(cohortId, messageId);
    final resolvedToken = (token != null && token.isNotEmpty) ? token : await AuthLocalDataSourceImpl().getToken();
    if (resolvedToken != null && resolvedToken.isNotEmpty && int.tryParse(messageId) != null) {
      await ApiClient().post('/cohorts/$cohortId/chat/messages/$messageId/pin', body: {}, token: resolvedToken);
    }
  }

  void sendMessage(CohortChatMessage message) {
    final key = _normalizeCohortId(message.cohortId);
    if (!_messagesByCohort.containsKey(key)) {
      _messagesByCohort[key] = [];
    }
    _messagesByCohort[key]!.add(message);
  }

  void addReaction(String cohortId, String messageId, String emoji) {
    final key = _normalizeCohortId(cohortId);
    final list = _messagesByCohort[key];
    if (list == null) return;

    final index = list.indexWhere((m) => m.id == messageId);
    if (index != -1) {
      final msg = list[index];
      final current = List<String>.from(msg.reactions);
      if (current.contains(emoji)) {
        current.remove(emoji);
      } else {
        current.add(emoji);
      }
      list[index] = msg.copyWith(reactions: current);
    }
  }

  void togglePin(String cohortId, String messageId) {
    final key = _normalizeCohortId(cohortId);
    final list = _messagesByCohort[key];
    if (list == null) return;

    final index = list.indexWhere((m) => m.id == messageId);
    if (index != -1) {
      final msg = list[index];
      list[index] = msg.copyWith(isPinned: !msg.isPinned);
    }
  }

  int getUnreadCount(String cohortId) {
    final key = _normalizeCohortId(cohortId);
    for (final s in _summaries) {
      if (s.cohortId == key) return s.unreadCount;
    }
    return 0;
  }

  int getTotalUnreadCount() {
    return _summaries.fold(0, (sum, s) => sum + s.unreadCount);
  }

  List<CohortSummary> getAllCohortSummaries() {
    return List.unmodifiable(_summaries);
  }
}
