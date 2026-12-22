@php
    // Canonical address, share preview (Facebook, WhatsApp, Telegram, X) and the official domain.
    // Expects: $seoTitle, $seoDescription, $seoPath (e.g. "/teacher/T123"); optional $seoImage, $seoType.
    $seoOrigin = \App\Http\Middleware\RedirectToCanonicalHost::siteOrigin();
    $seoUrl = $seoOrigin . ($seoPath ?? '/');
    $seoImageUrl = $seoOrigin . ($seoImage ?? '/images/pindo_logo_full.png');
@endphp
    <link rel="canonical" href="{{ $seoUrl }}">
    <meta property="og:site_name" content="Pindo Future">
    <meta property="og:locale" content="ar_DZ">
    <meta property="og:type" content="{{ $seoType ?? 'website' }}">
    <meta property="og:title" content="{{ $seoTitle }}">
    <meta property="og:description" content="{{ $seoDescription }}">
    <meta property="og:url" content="{{ $seoUrl }}">
    <meta property="og:image" content="{{ $seoImageUrl }}">
    <meta name="twitter:card" content="summary_large_image">
    <meta name="twitter:title" content="{{ $seoTitle }}">
    <meta name="twitter:description" content="{{ $seoDescription }}">
    <meta name="twitter:image" content="{{ $seoImageUrl }}">
