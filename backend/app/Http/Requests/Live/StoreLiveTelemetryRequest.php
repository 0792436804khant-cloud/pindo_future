<?php

namespace App\Http\Requests\Live;

use Illuminate\Foundation\Http\FormRequest;

/**
 * A batch of quality samples. Only the keys listed here are kept (validated() drops the rest),
 * so the app can never store an IP address, a token or free text.
 */
class StoreLiveTelemetryRequest extends FormRequest
{
    public const MAX_SAMPLES = 24;

    public const MAX_TRACKS = 8;

    /** Participation in the session is checked by the controller, once the session is loaded. */
    public function authorize(): bool
    {
        return $this->user() !== null;
    }

    public function rules(): array
    {
        $kbps = ['nullable', 'numeric', 'min:0', 'max:100000'];
        $fps = ['nullable', 'numeric', 'min:0', 'max:240'];
        $pixels = ['nullable', 'integer', 'min:0', 'max:8192'];
        $percent = ['nullable', 'numeric', 'min:0', 'max:100'];
        $ms = ['nullable', 'numeric', 'min:0', 'max:120000'];
        $source = ['required', 'string', 'in:camera,screen_share,microphone,screen_share_audio,unknown'];
        $codec = ['nullable', 'string', 'max:20', 'regex:/^[A-Za-z0-9_.-]+$/'];
        $engine = ['nullable', 'string', 'max:60', 'regex:/^[A-Za-z0-9 ._:()\/-]+$/'];

        $rules = [
            'session_id' => ['required', 'string', 'max:64'],
            'platform' => ['required', 'string', 'in:android,ios,web,other'],
            'samples' => ['required', 'array', 'min:1', 'max:' . self::MAX_SAMPLES],

            // Milliseconds between the measurement and this request: phone clocks are often wrong.
            'samples.*.age_ms' => ['required', 'integer', 'min:0', 'max:3600000'],
            'samples.*.network_type' => ['nullable', 'string', 'in:wifi,cellular,ethernet,vpn,other'],
            'samples.*.metrics' => ['required', 'array'],
            'samples.*.metrics.server_host' => ['nullable', 'string', 'max:120', 'regex:/^[A-Za-z0-9.-]+$/'],
            'samples.*.metrics.quality' => ['nullable', 'string', 'in:excellent,good,poor,lost,unknown'],
            'samples.*.metrics.preset' => ['nullable', 'string', 'max:30', 'regex:/^[A-Za-z0-9_]+$/'],
            'samples.*.metrics.recording' => ['nullable', 'boolean'],
            'samples.*.metrics.screen_share' => ['nullable', 'boolean'],
            'samples.*.metrics.relay_fallback' => ['nullable', 'boolean'],
            'samples.*.metrics.reconnecting' => ['nullable', 'boolean'],

            'samples.*.metrics.out' => ['nullable', 'array', 'max:' . self::MAX_TRACKS],
            'samples.*.metrics.out.*.source' => $source,
            'samples.*.metrics.out.*.backup' => ['nullable', 'boolean'],
            'samples.*.metrics.out.*.codec' => $codec,
            'samples.*.metrics.out.*.encoder' => $engine,
            'samples.*.metrics.out.*.kbps' => $kbps,
            'samples.*.metrics.out.*.fps' => $fps,
            'samples.*.metrics.out.*.width' => $pixels,
            'samples.*.metrics.out.*.height' => $pixels,
            'samples.*.metrics.out.*.limit' => ['nullable', 'string', 'in:none,cpu,bandwidth,other'],
            'samples.*.metrics.out.*.loss_pct' => $percent,
            'samples.*.metrics.out.*.rtt_ms' => $ms,
            'samples.*.metrics.out.*.jitter_ms' => $ms,

            'samples.*.metrics.in' => ['nullable', 'array', 'max:' . self::MAX_TRACKS],
            'samples.*.metrics.in.*.source' => $source,
            'samples.*.metrics.in.*.codec' => $codec,
            'samples.*.metrics.in.*.decoder' => $engine,
            'samples.*.metrics.in.*.kbps' => $kbps,
            'samples.*.metrics.in.*.fps' => $fps,
            'samples.*.metrics.in.*.width' => $pixels,
            'samples.*.metrics.in.*.height' => $pixels,
            'samples.*.metrics.in.*.loss_pct' => $percent,
            'samples.*.metrics.in.*.jitter_ms' => $ms,
            'samples.*.metrics.in.*.freezes' => ['nullable', 'integer', 'min:0', 'max:10000'],
            'samples.*.metrics.in.*.freeze_ms' => $ms,
            'samples.*.metrics.in.*.concealed_pct' => $percent,
        ];

        foreach (['send', 'recv'] as $direction) {
            $base = "samples.*.metrics.{$direction}";
            $rules[$base] = ['nullable', 'array'];
            $rules["{$base}.path"] = ['nullable', 'string', 'in:udp,tcp,relay'];
            $rules["{$base}.relay_protocol"] = ['nullable', 'string', 'in:udp,tcp,tls'];
            $rules["{$base}.candidate"] = ['nullable', 'string', 'in:host,srflx,prflx,relay'];
            $rules["{$base}.rtt_ms"] = $ms;
            $rules["{$base}.available_kbps"] = ['nullable', 'numeric', 'min:0', 'max:10000000'];
        }

        return $rules;
    }
}
