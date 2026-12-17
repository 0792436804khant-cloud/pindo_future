<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

/**
 * The public showcase of teachers and institutions, saved on the server:
 * 24-hour stories and profile items (workplaces, student results, cohort schedules, gallery),
 * plus the institution's cover, headline, experience and social links.
 *
 * A row with institution_id belongs to that institution (user_id is its owner who posted it);
 * without institution_id it belongs to the teacher user_id.
 */
return new class extends Migration
{
    public function up(): void
    {
        Schema::table('institutions', function (Blueprint $table) {
            $table->string('cover_path')->nullable()->after('logo_path');
            $table->string('headline', 160)->nullable()->after('description');
            $table->unsignedSmallInteger('years_of_experience')->nullable()->after('headline');
            $table->string('address', 255)->nullable()->after('city');
            $table->string('website_url', 255)->nullable();
            $table->string('facebook_url', 255)->nullable();
            $table->string('instagram_url', 255)->nullable();
            $table->string('youtube_url', 255)->nullable();
            $table->string('telegram_url', 255)->nullable();
        });

        Schema::create('profile_stories', function (Blueprint $table) {
            $table->id();
            $table->foreignId('user_id')->constrained('users')->cascadeOnDelete();
            $table->foreignId('institution_id')->nullable()->constrained('institutions')->cascadeOnDelete();
            $table->string('media_type', 10)->default('text');
            $table->text('text')->nullable();
            $table->string('media_path')->nullable();
            $table->string('media_mime', 100)->nullable();
            $table->string('file_name', 255)->nullable();
            $table->unsignedInteger('file_size')->nullable();
            $table->string('tag', 120)->nullable();
            $table->string('link_url', 500)->nullable();
            $table->string('link_title', 120)->nullable();
            $table->boolean('is_live_alert')->default(false);
            $table->unsignedInteger('views_count')->default(0);
            $table->timestamp('expires_at')->index();
            $table->timestamps();

            $table->index(['user_id', 'institution_id', 'expires_at']);
        });

        Schema::create('profile_items', function (Blueprint $table) {
            $table->id();
            $table->foreignId('user_id')->constrained('users')->cascadeOnDelete();
            $table->foreignId('institution_id')->nullable()->constrained('institutions')->cascadeOnDelete();
            $table->string('kind', 30);
            $table->json('data');
            $table->string('media_path')->nullable();
            $table->string('file_name', 255)->nullable();
            $table->unsignedInteger('position')->default(0);
            $table->timestamps();

            $table->index(['user_id', 'institution_id', 'kind']);
        });
    }

    public function down(): void
    {
        Schema::dropIfExists('profile_items');
        Schema::dropIfExists('profile_stories');
        Schema::table('institutions', function (Blueprint $table) {
            $table->dropColumn([
                'cover_path', 'headline', 'years_of_experience', 'address',
                'website_url', 'facebook_url', 'instagram_url', 'youtube_url', 'telegram_url',
            ]);
        });
    }
};
