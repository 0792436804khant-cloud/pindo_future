// Notifications while the app is closed: iPhone home-screen app (iOS 16.4+) and browsers.
// The server sends an encrypted message (WebPushService in the backend); this worker shows it
// and opens the right screen when it is tapped. It caches nothing and never touches requests.
'use strict';

const appRoot = new URL('./', self.location.href);

self.addEventListener('install', () => self.skipWaiting());
self.addEventListener('activate', (event) => event.waitUntil(self.clients.claim()));

self.addEventListener('push', (event) => {
  let message = {};
  try {
    message = event.data ? event.data.json() : {};
  } catch (_) {
    // Shown with the default text below: iPhone withdraws the permission of an app that receives
    // a message and shows nothing.
  }
  event.waitUntil(show(message));
});

async function show(message) {
  // An open copy of the app refreshes its bell at once instead of at its next check.
  try {
    const channel = new BroadcastChannel('pindo-push');
    channel.postMessage('new');
    channel.close();
  } catch (_) {}

  await self.registration.showNotification(message.title || 'Pindo Future', {
    body: message.body || 'لديك إشعار جديد.',
    tag: message.tag || 'pindo',
    renotify: message.live === true,
    requireInteraction: message.live === true,
    lang: 'ar',
    dir: 'rtl',
    icon: new URL('icons/Icon-192.png', appRoot).href,
    badge: new URL('icons/Icon-maskable-192.png', appRoot).href,
    data: message.data || {},
  });
}

self.addEventListener('notificationclick', (event) => {
  event.notification.close();
  event.waitUntil(open(event.notification.data || {}));
});

async function open(data) {
  // The same shape as the app's own notifications, so one handler opens both.
  const id = String(data.notification_id || '0');
  const payload = JSON.stringify(data);

  const windows = await self.clients.matchAll({ type: 'window', includeUncontrolled: true });
  const app = windows.find((w) => new URL(w.url).pathname.startsWith(appRoot.pathname));
  if (app) {
    try {
      await app.focus();
    } catch (_) {
      // Some browsers refuse; the message is still delivered.
    }
    app.postMessage({ id, payload, action: '', reply: '' });
    return;
  }
  await self.clients.openWindow(
    `${appRoot.href}?notification_id=${encodeURIComponent(id)}&notification_payload=${encodeURIComponent(payload)}`,
  );
}
