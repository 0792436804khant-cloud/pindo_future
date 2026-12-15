# Pindo Future

منصة تعليمية: أفواج وحصص مباشرة ومكتبة تسجيلات واشتراكات، للتلاميذ والأساتذة والأولياء والإدارة.

## مكونات المشروع

| المجلد | ما فيه |
|---|---|
| `backend/` | خادم Laravel 12 (PHP 8.4 في الإنتاج): الـ API تحت `/api/v1`، ولوحة الإدارة Filament 4، وصفحات الموقع |
| `mobile/` | تطبيق Flutter واحد لـ Android وiOS والويب. نسخة الويب تُنشر في `backend/public/app` وتُفتح على `/app/` |
| `docs/` | أدلة التشغيل: الحصص المباشرة في `docs/live/`، والنشر على Google Play |
| `scripts/` | `build-web.sh`: بناء تطبيق الويب ونشره في `backend/public/app` |
| `.github/workflows/` | بناء تطبيق الويب عند كل دفع إلى `main`، وبناء iOS |

## البنية التقنية

- **قاعدة البيانات:** PostgreSQL. الاختبارات تعمل على sqlite في الذاكرة.
- **المصادقة:** Laravel Sanctum.
- **الحصص المباشرة:** LiveKit Cloud. الخادم يصدر الـ tokens ويستقبل الـ webhooks على `POST /api/v1/webhooks/livekit`.
- **الطوابير والـ cache والجلسات:** Redis. العمال والمهام الدورية يشغّلها `backend/docker/start.sh`، والطوابير هي `high-priority` و`attendance` و`default` و`media-processing`.
- **الإشعارات:** Firebase Cloud Messaging.
- **الملفات:** قرص Railway (`FILESYSTEM_DISK=public` و`RECORDINGS_DISK=public`). كود التخزين السحابي المتوافق مع S3 جاهز، لكنه متوقف حتى نختار مزوّداً.
- **التسجيل:** على جهاز الأستاذ ثم يُرفع إلى المكتبة. كود التسجيل على خادم البث (LiveKit Egress) موجود ومتوقف بالإعداد `live.device_recording`. التفاصيل في `docs/live/recording.md`.

## الإنتاج

- الاستضافة على Railway، من `Dockerfile` و`railway.json` في جذر المستودع.
- عند التشغيل، `backend/docker/start.sh` يشغّل الـ migrations، ثم العمال والمهام الدورية، ثم خادم PHP عبر `backend/server.php`.
- الأسرار في متغيرات Railway فقط. القوالب في `backend/.env.example` و`backend/.env.railway.example`.

## التشغيل محلياً

**الخادم:**

```powershell
cd backend
composer install
copy .env.example .env
php artisan key:generate
php artisan migrate --seed
php artisan serve --port=8080
```

`docker compose up -d postgres redis livekit` في الجذر يشغّل قاعدة البيانات وRedis وخادم LiveKit للتطوير. مفاتيح LiveKit في `docker-compose.yml` للتطوير فقط، ولا تُستعمل في الإنتاج أبداً.

**التطبيق:**

```powershell
cd mobile
flutter pub get
flutter run
```

## الاختبارات

```powershell
cd backend
php artisan test
```

```powershell
cd mobile
flutter analyze
flutter test
```

## ملفات لا تُرفع إلى git أبداً

`backend/.env`، `mobile/android/key.properties` وملفات التوقيع، `mobile/android/app/google-services.json`، `.claude/launch.json`. كلها مدرجة في `.gitignore`.
