/* Hidden live-class monitor: subscribes only, publishes nothing (hidden LiveKit grant). */
(async () => {
    const conn = JSON.parse(document.getElementById('lk-conn').textContent);
    const LK = window.LivekitClient;
    const status = document.getElementById('lk-status');
    const grid = document.getElementById('lk-grid');
    const empty = document.getElementById('lk-empty');
    const room = new LK.Room({ adaptiveStream: true, dynacast: false });
    const tiles = new Map();

    const label = (p, t) => (p.name || p.identity) + (t.source === LK.Track.Source.ScreenShare ? ' — مشاركة الشاشة' : '');
    const attach = (track, pub, participant) => {
        const el = track.attach();
        if (track.kind === 'video') {
            const box = document.createElement('figure');
            box.style.cssText = 'margin:0;overflow:hidden;border-radius:.6rem;background:#000';
            el.style.width = '100%';
            el.style.aspectRatio = '16 / 9';
            el.style.objectFit = 'contain';
            const cap = document.createElement('figcaption');
            cap.style.cssText = 'background:#111827;color:#fff;font-size:.75rem;padding:.25rem .5rem';
            cap.textContent = label(participant, pub);
            box.append(el, cap);
            grid.append(box);
            tiles.set(pub.trackSid, box);
            empty.hidden = true;
        } else {
            el.hidden = true;
            document.body.append(el);
            tiles.set(pub.trackSid, el);
        }
    };
    room.on(LK.RoomEvent.TrackSubscribed, attach);
    room.on(LK.RoomEvent.TrackUnsubscribed, (track, pub) => {
        track.detach();
        tiles.get(pub.trackSid)?.remove();
        tiles.delete(pub.trackSid);
        empty.hidden = tiles.size > 0;
    });
    room.on(LK.RoomEvent.ParticipantConnected, () => update());
    room.on(LK.RoomEvent.ParticipantDisconnected, () => update());
    room.on(LK.RoomEvent.Disconnected, () => { status.textContent = 'انقطع الاتصال (ربما انتهت الحصة)'; });
    const update = () => { status.textContent = 'متصل — ' + room.remoteParticipants.size + ' مشارك'; };

    document.getElementById('lk-audio').addEventListener('click', () => room.startAudio());
    try {
        await room.connect(conn.server_url, conn.token, { autoSubscribe: true });
        update();
    } catch (e) {
        status.textContent = 'تعذر الاتصال: ' + e.message;
    }
    window.addEventListener('beforeunload', () => room.disconnect());
})();
