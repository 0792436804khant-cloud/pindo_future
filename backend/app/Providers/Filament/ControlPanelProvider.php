<?php

namespace App\Providers\Filament;

use App\Filament\Pages\Auth\ControlLogin;
use App\Http\Middleware\Control\EnforceIdleTimeout;
use App\Http\Middleware\Control\SetControlLocale;
use Filament\Auth\MultiFactor\App\AppAuthentication;
use Filament\Http\Middleware\Authenticate;
use Filament\Http\Middleware\AuthenticateSession;
use Filament\Http\Middleware\DisableBladeIconComponents;
use Filament\Http\Middleware\DispatchServingFilamentEvent;
use Filament\Navigation\NavigationGroup;
use Filament\Panel;
use Filament\PanelProvider;
use Filament\Support\Colors\Color;
use Filament\Support\Enums\Width;
use Illuminate\Cookie\Middleware\AddQueuedCookiesToResponse;
use Illuminate\Cookie\Middleware\EncryptCookies;
use Illuminate\Foundation\Http\Middleware\VerifyCsrfToken;
use Illuminate\Routing\Middleware\SubstituteBindings;
use Illuminate\Session\Middleware\StartSession;
use Illuminate\View\Middleware\ShareErrorsFromSession;

/**
 * Pindo Future control center (/control): the administration of the whole platform for the
 * super admin and the staff team. Every page and action is guarded by a permission, every
 * action is written to the append-only audit log, and two-factor sign-in is mandatory.
 */
class ControlPanelProvider extends PanelProvider
{
    public function panel(Panel $panel): Panel
    {
        return $panel
            ->default()
            ->id('control')
            ->path('control')
            ->login(ControlLogin::class)
            ->profile(isSimple: false)
            ->multiFactorAuthentication(
                [AppAuthentication::make()->recoverable()->brandName('Pindo Future Control')],
                isRequired: true,
            )
            ->brandName('Pindo Future · مركز التحكم')
            ->colors([
                'primary' => Color::Indigo,
                'gray' => Color::Slate,
                'danger' => Color::Rose,
                'warning' => Color::Amber,
                'success' => Color::Emerald,
                'info' => Color::Sky,
            ])
            ->font('Cairo')
            ->maxContentWidth(Width::Full)
            ->sidebarCollapsibleOnDesktop()
            ->databaseTransactions()
            ->unsavedChangesAlerts()
            ->navigationGroups([
                NavigationGroup::make('العمليات'),
                NavigationGroup::make('المستخدمون'),
                NavigationGroup::make('التعليم والمحتوى'),
                NavigationGroup::make('المالية'),
                NavigationGroup::make('التحليلات'),
                NavigationGroup::make('الأمان والإعدادات')->collapsed(),
            ])
            ->discoverResources(in: app_path('Filament/Resources'), for: 'App\\Filament\\Resources')
            ->discoverPages(in: app_path('Filament/Pages'), for: 'App\\Filament\\Pages')
            ->discoverWidgets(in: app_path('Filament/Widgets'), for: 'App\\Filament\\Widgets')
            ->middleware([
                EncryptCookies::class,
                AddQueuedCookiesToResponse::class,
                StartSession::class,
                AuthenticateSession::class,
                ShareErrorsFromSession::class,
                VerifyCsrfToken::class,
                SubstituteBindings::class,
                DisableBladeIconComponents::class,
                DispatchServingFilamentEvent::class,
                SetControlLocale::class,
            ])
            ->authMiddleware([
                Authenticate::class,
                EnforceIdleTimeout::class,
            ], isPersistent: true);
    }
}
