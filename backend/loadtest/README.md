# Pindo Future Load, Stress & Security Verification Suite

> **Safety Rule:** NEVER run load tests or `pindo:seed-loadtest` against the live Railway production database. Always target an isolated local SQLite staging copy or a dedicated staging server with `MAIL_MAILER=array` and fake/sandboxed LiveKit credentials.

## 1. Automated Security & Scaling Matrix (PHPUnit)

Verifies parent-child IDOR isolation, unenrolled outsider session chat/token blocking, whiteboard instructor-only write protection, signed recording HMAC integrity, teacher tenant isolation, 18:00 atomic credit lock, NAT shared-IP `classroom-join` rate limiter, and `chat-flood` HTTP `429` throttling:

```bash
cd backend
php artisan test tests/Feature/LoadTestAndSecurityMatrixTest.php
```

## 2. Isolated Local Benchmark (Zero External Tools Required)

Uses an isolated SQLite database (`database/loadtest.sqlite`) so neither development nor production data is touched:

```bash
# 1. Seed isolated loadtest DB
cd backend
DB_CONNECTION=sqlite DB_DATABASE="$(pwd)/database/loadtest.sqlite" php artisan migrate --force
DB_CONNECTION=sqlite DB_DATABASE="$(pwd)/database/loadtest.sqlite" php artisan db:seed --force
DB_CONNECTION=sqlite DB_DATABASE="$(pwd)/database/loadtest.sqlite" php artisan pindo:seed-loadtest --students=3000 --parents=1500 --teachers=60 --cohorts=120 --months=3 --storm-size=300 --tokens=300

# 2. Boot isolated staging HTTP server (with APP_ENV=local and MAIL_MAILER=array)
DB_CONNECTION=sqlite DB_DATABASE="$(pwd)/database/loadtest.sqlite" MAIL_MAILER=array php -S 127.0.0.1:8099 -t public

# 3. Execute concurrent HTTP benchmark (18:00 storm + evening peak + IDOR security + chat 429)
php loadtest/run_load_benchmark.php http://127.0.0.1:8099 --concurrency=40 --storm=300 --peak=200

# 4. Cleanup synthetic rows / DB
DB_CONNECTION=sqlite DB_DATABASE="$(pwd)/database/loadtest.sqlite" php artisan pindo:cleanup-loadtest --force
rm -f database/loadtest.sqlite
```

## 3. Staging Distributed Load Test (`k6`)

For multi-node / dedicated load-generator runs against a Railway Staging + Managed PostgreSQL + Redis + LiveKit staging environment:

```bash
# 18:00 storm + evening peak + parent portal + adversarial probes
PINDO_BASE_URL=https://your-isolated-staging.example.com PINDO_MODE=load k6 run backend/loadtest/k6_pindo_loadtest.js

# 2x Stress test (find breaking point)
PINDO_BASE_URL=https://your-isolated-staging.example.com PINDO_MODE=stress k6 run backend/loadtest/k6_pindo_loadtest.js

# 8-hour Soak test (detect memory leaks / queue backlog / disk pressure)
PINDO_BASE_URL=https://your-isolated-staging.example.com PINDO_MODE=soak SOAK_DURATION=8h k6 run backend/loadtest/k6_pindo_loadtest.js
```
