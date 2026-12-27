import http from 'k6/http';
import { check } from 'k6';
import { Trend } from 'k6/metrics';

// What the app really does while it is open: the dashboard every minute, notifications every 20 s,
// the web page of newcomers; one person in ten has a cohort chat open, refreshed every 3 s.
const m = JSON.parse(open(__ENV.MANIFEST_PATH));
const BASE = __ENV.PINDO_BASE_URL;
const PEOPLE = Number(__ENV.PEOPLE);
const flow = (exec, perSecond) => ({
    executor: 'constant-arrival-rate', exec, rate: Math.max(1, Math.round(perSecond * 10)), timeUnit: '10s', duration: '25s',
    preAllocatedVUs: 150, maxVUs: 600, gracefulStop: '10s',
});
const t = { dashboard: new Trend('ms_dashboard', true), notifications: new Trend('ms_notifications', true), chat: new Trend('ms_chat', true), entry: new Trend('ms_class_entry', true) };

export const options = {
    discardResponseBodies: true,
    scenarios: {
        dashboard: flow('dashboard', PEOPLE / 60),
        notifications: flow('notifications', PEOPLE / 20),
        chat: flow('chat', PEOPLE / 10 / 3),
        entry: flow('entry', PEOPLE / 60),
    },
};
const any = () => m.students[Math.floor(Math.random() * m.students.length)].token;
const params = () => ({ headers: { Authorization: `Bearer ${any()}`, Accept: 'application/json' }, timeout: '10s' });
const keep = (trend, r) => { trend.add(r.timings.duration); check(r, { 'answered 200': (x) => x.status === 200 }); };

export const dashboard = () => keep(t.dashboard, http.get(`${BASE}/api/v1/student/dashboard`, params()));
export const notifications = () => keep(t.notifications, http.get(`${BASE}/api/v1/notifications?after_id=1`, params()));
// An open room: always the same person, who names the version already on the screen, and reads
// everything again every tenth time. A server that does not know versions ignores the name.
let version = '';
export const chat = () => {
    const known = version && __ITER % 10 !== 0 ? `&known_version=${version}` : '';
    const r = http.get(`${BASE}/api/v1/cohorts/${m.storm_cohort_id}/chat/messages?receipts=counts${known}`, {
        headers: { Authorization: `Bearer ${m.students[__VU % 300].token}`, Accept: 'application/json' }, timeout: '10s', responseType: 'text',
    });
    keep(t.chat, r);
    version = (/"version":"(\w+)"/.exec(r.body || '') || [])[1] || '';
};
export const entry = () => keep(t.entry, http.post(`${BASE}/api/v1/sessions/${m.storm_session_id}/token`, null, params()));
