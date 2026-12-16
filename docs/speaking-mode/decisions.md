# وضع التحدث: القرارات

قرارات المالك في 2026-12-16.

## قرارات المنتج

| # | السؤال | القرار |
|---|---|---|
| 1 | أقصى عدد من المايكات المفتوحة معاً | **6**. يرى الأستاذ عدّاداً مثل «3/6» |
| 2 | مايك أم كاميرا | **المايك فقط** الآن. الصلاحية تُمنح بمصدر `MICROPHONE`، فتُضاف الكاميرا لاحقاً كمصدر `CAMERA` دون تغيير البنية |
| 3 | إيقاف وضع التحدث لحصة كاملة | **مفتاح لكل حصة، مفعّل افتراضياً**. إيقافه يغلق كل المايكات المفتوحة ويرفض أي فتح جديد |
| 4 | «فتح المايك للجميع» في الحصص الكبيرة | **يُرفض فوق 30 تلميذاً** في الغرفة. فتح مايك تلميذ واحد يبقى متاحاً دائماً |
| 5 | أصوات التلاميذ في التسجيل | **تدخل التسجيل**، مع شارة «هذه الحصة مسجلة» للجميع أثناء التسجيل (المرحلة 3) |
| 6 | التلاميذ القاصرون | **لا شرط إضافي** في هذه النسخة. كل فتح وإغلاق يُسجَّل في `session_speaking_grants` وفي سجل الإدارة |

الحدّان في `config/streaming.php` ضمن `speaking`، ويمكن تغييرهما عبر `SPEAKING_MAX_OPEN_MICS` و`SPEAKING_OPEN_ALL_MAX_STUDENTS`.

## قرارات تقنية

### من يقرر أن التلميذ يتكلم

الخادم وحده يقرر.

- **الـ token:** يبقى token التلميذ استماعاً فقط (`canPublish: false`) في كل الأحوال.
- **عند فتح المايك:** يستدعي الخادم `RoomService/UpdateParticipant` في LiveKit بصلاحية `can_publish: true` و`can_publish_sources: [MICROPHONE]`.
- **عند الإغلاق:** يرسل `can_publish: false`، وLiveKit يُلغي نشر مسارات التلميذ تلقائياً.
- **الصلاحية تُرسل كاملة:** `can_subscribe` و`can_publish_data` تُرسلان دائماً، لأن LiveKit يستبدل كائن الصلاحية كله.

### لماذا لا يحمل الـ token صلاحية الكلام عند إعادة الاتصال

الـ token صالح لساعات، ويُعاد استعماله حين ينقطع الاتصال. لو حمل صلاحية النشر، لاحتفظ بها التلميذ بعد أن يغلق الأستاذ مايكه.

لذلك تُعاد الصلاحية بعد الدخول، من مصدرين:

1. **Webhook `participant_joined`:** إن كانت للتلميذ منحة نشطة، يعيد الخادم تطبيقها.
2. **`POST /api/v1/sessions/{sessionId}/speaking/sync`:** يطلبه التطبيق بعد الاتصال احتياطاً، إن تأخر الـ webhook أو فُقد.

كلاهما آمن التكرار، ولا يعيد إلا منحة لم تُغلق.

### الحد الأقصى تحت الضغط

كل فتح يأخذ قفلاً على صف الحصة (`lockForUpdate`) داخل transaction. هكذا لا يتجاوز طلبان متزامنان الحد.

### من يملك الصلاحية

`ClassroomSessionPolicy::manageSpeaking`: أستاذ الحصة فقط. فرع «اللغات والأكاديميات» سيضيف مالك المؤسسة ومديرها.

### نهاية الحصة

`ClassroomSession::end()` وحدث `room_finished` يغلقان كل المنح بسبب `session_ended`.

## الـ Endpoints

| الطريقة | المسار | من يستعمله |
|---|---|---|
| GET | `/api/v1/teacher/sessions/{id}/speaking` | الأستاذ: الحالة والمنح |
| PATCH | `/api/v1/teacher/sessions/{id}/speaking` | الأستاذ: `{enabled}` |
| POST | `/api/v1/teacher/sessions/{id}/speaking/grants` | الأستاذ: `{student_id}` |
| DELETE | `/api/v1/teacher/sessions/{id}/speaking/grants/{studentId}` | الأستاذ |
| POST | `/api/v1/teacher/sessions/{id}/speaking/open-all` | الأستاذ |
| POST | `/api/v1/teacher/sessions/{id}/speaking/close-all` | الأستاذ |
| POST | `/api/v1/sessions/{id}/speaking/sync` | التلميذ بعد الاتصال |

**الأخطاء:** تُعاد برمز في `code` ورسالة عربية في `message`. الرموز:
- `limit_reached`
- `speaking_disabled`
- `session_ended`
- `not_participant`
- `too_many_students`
- `livekit_failed`

**رد الـ token** (`POST /sessions/{id}/token`) يضيف `session.speaking`، وفيه `enabled` و`max_open_mics` و`open_all_max_students`.
