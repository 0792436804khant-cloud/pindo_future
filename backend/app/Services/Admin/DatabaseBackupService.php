<?php

namespace App\Services\Admin;

use Illuminate\Support\Carbon;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Schema;
use Illuminate\Support\Str;
use RuntimeException;

/**
 * Free daily backup of the whole database, kept on the storage volume (private folder) and
 * downloadable from the control center.
 *
 * The file is gzipped JSON lines, written with PHP itself (no pg_dump), so it never depends on the
 * client and server PostgreSQL versions matching:
 *   line 1: {"format":"pindo-backup","version":1,...,"tables":{"users":120,...}}
 *   then:   {"t":"users","r":{...row...}} for every row of every table.
 *
 * Restoring (`php artisan pindo:restore-backup`) needs the schema first (`php artisan migrate`).
 */
class DatabaseBackupService
{
    public const FORMAT = 'pindo-backup';

    public const VERSION = 1;

    /** Daily backups kept on the volume. */
    public const KEEP = 7;

    /** Rebuilt by the app itself or only meaningful for a running process. */
    private const SKIPPED_TABLES = [
        'cache', 'cache_locks', 'sessions', 'jobs', 'job_batches', 'failed_jobs', 'web_handoff_codes',
    ];

    private const CHUNK = 1000;

    public function __construct(private ?string $directory = null)
    {
    }

    /** Folder on the storage volume (storage/app/public is the Railway volume); blocked from public access by server.php. */
    public function directory(): string
    {
        return $this->directory ?? storage_path('app/public' . DIRECTORY_SEPARATOR . 'backups');
    }

    /** @return list<array{name: string, path: string, size: int, created_at: Carbon}> newest first */
    public function list(): array
    {
        $items = [];
        foreach (glob($this->directory() . DIRECTORY_SEPARATOR . 'pindo-db-*.jsonl.gz') ?: [] as $path) {
            clearstatcache(true, $path);
            $size = @filesize($path);
            $mtime = @filemtime($path);
            if ($size === false || $mtime === false) {
                continue; // removed meanwhile
            }
            $items[] = [
                'name' => basename($path),
                'path' => $path,
                'size' => (int) $size,
                'created_at' => Carbon::createFromTimestamp($mtime),
            ];
        }
        usort($items, fn ($a, $b) => strcmp($b['name'], $a['name']));

        return $items;
    }

    /** Full path of a backup listed by {@see list()}, or null (never a path outside the folder). */
    public function find(string $name): ?string
    {
        if (! preg_match('/^pindo-db-[0-9]{8}-[0-9]{6}(-[a-z0-9]{6})?\.jsonl\.gz$/', $name)) {
            return null;
        }
        $path = $this->directory() . DIRECTORY_SEPARATOR . $name;

        return is_file($path) ? $path : null;
    }

    /** True when the newest backup is older than [hours] (or there is none). */
    public function isDue(int $hours = 20): bool
    {
        $latest = $this->list()[0] ?? null;

        return $latest === null || $latest['created_at']->lt(now()->subHours($hours));
    }

    /**
     * Writes a new backup and removes the oldest beyond {@see KEEP}.
     *
     * @return array{name: string, path: string, size: int, tables: array<string, int>}
     */
    public function create(): array
    {
        $dir = $this->directory();
        if (! is_dir($dir) && ! mkdir($dir, 0700, true) && ! is_dir($dir)) {
            throw new RuntimeException("Cannot create the backup folder {$dir}");
        }

        $name = sprintf('pindo-db-%s-%s.jsonl.gz', now()->format('Ymd-His'), Str::lower(Str::random(6)));
        $final = $dir . DIRECTORY_SEPARATOR . $name;
        $partial = $final . '.part';

        $tables = $this->tables();
        $counts = [];
        foreach ($tables as $table) {
            $counts[$table] = (int) DB::table($table)->count();
        }

        $gz = gzopen($partial, 'wb6');
        if ($gz === false) {
            throw new RuntimeException("Cannot write {$partial}");
        }

        $complete = false;
        try {
            $this->writeLine($gz, [
                'format' => self::FORMAT,
                'version' => self::VERSION,
                'created_at' => now()->toIso8601String(),
                'driver' => DB::connection()->getDriverName(),
                'app_url' => config('app.url'),
                'latest_migration' => Schema::hasTable('migrations') ? DB::table('migrations')->max('migration') : null,
                'tables' => $counts,
            ]);

            foreach ($tables as $table) {
                $this->eachRow($table, function (array $row) use ($gz, $table) {
                    $this->writeLine($gz, ['t' => $table, 'r' => $row]);
                });
            }
            $complete = true;
        } finally {
            // Closing writes the last bytes. Half a backup must never push a good one out.
            $complete = gzclose($gz) && $complete;
            if (! $complete) {
                @unlink($partial);
            }
        }
        if (! $complete) {
            throw new RuntimeException('The backup could not be written completely: the disk is probably full.');
        }

        // Retry briefly: on Windows an antivirus may hold a freshly written file for a moment.
        $renamed = false;
        for ($attempt = 0; $attempt < 5 && ! $renamed; $attempt++) {
            $renamed = @rename($partial, $final);
            if (! $renamed) {
                usleep(200000);
            }
        }
        if (! $renamed) {
            @unlink($partial);
            throw new RuntimeException("Cannot finish the backup file {$final}");
        }
        @chmod($final, 0600);
        $size = (int) filesize($final);
        $this->prune(keep: $final);

        return ['name' => $name, 'path' => $final, 'size' => $size, 'tables' => $counts];
    }

    /**
     * Replaces every table found in the backup with its rows. The schema must already exist.
     *
     * @return array<string, int> rows restored per table
     */
    public function restore(string $path): array
    {
        $gz = gzopen($path, 'rb');
        if ($gz === false) {
            throw new RuntimeException("Cannot read {$path}");
        }

        try {
            $header = json_decode((string) gzgets($gz), true);
            if (($header['format'] ?? null) !== self::FORMAT || (int) ($header['version'] ?? 0) !== self::VERSION) {
                throw new RuntimeException('This file is not a Pindo Future backup.');
            }

            $existing = array_flip($this->tables(includeSkipped: true));
            $restored = [];
            $connection = DB::connection();
            $driver = $connection->getDriverName();

            $connection->transaction(function () use ($gz, $header, $existing, &$restored, $connection, $driver) {
                $this->setForeignKeyChecks($driver, false);

                foreach (array_keys($header['tables'] ?? []) as $table) {
                    if (isset($existing[$table])) {
                        $connection->table($table)->delete();
                        $restored[$table] = 0;
                    }
                }

                $batch = [];
                $batchTable = null;
                $flush = function () use (&$batch, &$batchTable, &$restored, $connection) {
                    if ($batchTable !== null && $batch !== []) {
                        $connection->table($batchTable)->insert($batch);
                        $restored[$batchTable] += count($batch);
                    }
                    $batch = [];
                };

                while (($line = gzgets($gz)) !== false) {
                    $item = json_decode($line, true);
                    $table = $item['t'] ?? null;
                    if (! is_string($table) || ! isset($restored[$table])) {
                        continue;
                    }
                    if ($table !== $batchTable || count($batch) >= 200) {
                        $flush();
                        $batchTable = $table;
                    }
                    $batch[] = $item['r'];
                }
                $flush();

                $this->setForeignKeyChecks($driver, true);
                if ($driver === 'pgsql') {
                    $this->resetSequences(array_keys($restored));
                }
            });

            return $restored;
        } finally {
            gzclose($gz);
        }
    }

    /** @return list<string> tables of the app's own schema */
    private function tables(bool $includeSkipped = false): array
    {
        $driver = DB::connection()->getDriverName();
        $schema = $driver === 'pgsql' ? (DB::selectOne('select current_schema() as s')->s ?? 'public') : null;

        $names = [];
        foreach (Schema::getTables() as $table) {
            if ($schema !== null && isset($table['schema']) && $table['schema'] !== $schema) {
                continue;
            }
            $names[] = $table['name'];
        }
        $names = array_values(array_unique($names));
        sort($names);

        return $includeSkipped ? $names : array_values(array_diff($names, self::SKIPPED_TABLES));
    }

    private function eachRow(string $table, callable $callback): void
    {
        if (Schema::hasColumn($table, 'id')) {
            $lastId = null;
            do {
                $rows = DB::table($table)
                    ->when($lastId !== null, fn ($q) => $q->where('id', '>', $lastId))
                    ->orderBy('id')
                    ->limit(self::CHUNK)
                    ->get();
                foreach ($rows as $row) {
                    $callback((array) $row);
                    $lastId = $row->id;
                }
            } while ($rows->count() === self::CHUNK);

            return;
        }

        foreach (DB::table($table)->get() as $row) {
            $callback((array) $row);
        }
    }

    /** @param resource $gz */
    private function writeLine($gz, array $data): void
    {
        $line = json_encode($data, JSON_UNESCAPED_UNICODE | JSON_UNESCAPED_SLASHES | JSON_INVALID_UTF8_SUBSTITUTE) . "\n";
        if (gzwrite($gz, $line) !== strlen($line)) {
            throw new RuntimeException('The backup could not be written completely: the disk is probably full.');
        }
    }

    /** Keeps the newest {@see KEEP} backups, always including the one just written. */
    private function prune(string $keep): void
    {
        $others = array_values(array_filter($this->list(), fn (array $b) => $b['path'] !== $keep));
        foreach (array_slice($others, self::KEEP - 1) as $old) {
            @unlink($old['path']);
        }
        foreach (glob($this->directory() . DIRECTORY_SEPARATOR . '*.part') ?: [] as $stale) {
            if ((@filemtime($stale) ?: time()) < time() - 3600) {
                @unlink($stale);
            }
        }
    }

    private function setForeignKeyChecks(string $driver, bool $enabled): void
    {
        match ($driver) {
            // Skips foreign keys and triggers for this transaction only.
            'pgsql' => DB::statement($enabled ? 'SET LOCAL session_replication_role = DEFAULT' : 'SET LOCAL session_replication_role = replica'),
            // foreign_keys cannot change inside a transaction; deferring checks to the commit can.
            'sqlite' => $enabled ? null : DB::statement('PRAGMA defer_foreign_keys = ON'),
            'mysql', 'mariadb' => DB::statement('SET FOREIGN_KEY_CHECKS = ' . ($enabled ? '1' : '0')),
            default => null,
        };
    }

    /** New rows continue after the restored ids. @param list<string> $tables */
    private function resetSequences(array $tables): void
    {
        foreach ($tables as $table) {
            if (! Schema::hasColumn($table, 'id')) {
                continue;
            }
            $sequence = DB::selectOne('select pg_get_serial_sequence(?, ?) as s', [$table, 'id'])->s ?? null;
            if ($sequence) {
                DB::statement('select setval(?::regclass, coalesce((select max(id) from "' . str_replace('"', '""', $table) . '"), 0) + 1, false)', [$sequence]);
            }
        }
    }
}
