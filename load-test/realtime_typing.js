// =====================================================================
// اختبار ضغط على الـ Realtime بـ k6
// كل مستخدم افتراضي (VU) بيدخل قناة المحادثة ويبعت "بيكتب..." كل 2.5 ثانية
// وبنقيس الوقت من الإرسال لحد ما الرسالة ترجع (round-trip).
//
// التشغيل:
//   k6 run -e SUPABASE_URL=https://xxx.supabase.co -e ANON_KEY=... \
//          -e ACCESS_TOKEN=<jwt لمستخدم عضو> -e CONV_ID=<id المحادثة> load-test/realtime_typing.js
// =====================================================================
import ws from 'k6/ws';
import { check } from 'k6';
import { Trend, Counter } from 'k6/metrics';

const rtt = new Trend('broadcast_round_trip_ms', true);
const received = new Counter('broadcasts_received');

export const options = {
  // بنطلع تدريجيًا لـ 200 مستخدم متصلين في نفس الوقت
  stages: [
    { duration: '30s', target: 50 },
    { duration: '1m', target: 200 },
    { duration: '30s', target: 0 },
  ],
  thresholds: {
    // 95% من الرسايل لازم ترجع في أقل من 300 ملي ثانية
    broadcast_round_trip_ms: ['p(95)<300'],
  },
};

export default function () {
  const base = __ENV.SUPABASE_URL.replace('https://', 'wss://');
  const url = `${base}/realtime/v1/websocket?apikey=${__ENV.ANON_KEY}&vsn=1.0.0`;
  const topic = `realtime:conv:${__ENV.CONV_ID}`;
  let ref = 0;

  const res = ws.connect(url, {}, (socket) => {
    socket.on('open', () => {
      // الانضمام للقناة الخاصة (Phoenix protocol)
      socket.send(JSON.stringify({
        topic, event: 'phx_join', ref: String(++ref),
        payload: {
          config: { broadcast: { self: true }, presence: { key: '' }, private: true },
          access_token: __ENV.ACCESS_TOKEN,
        },
      }));

      // نبض كل 25 ثانية علشان الاتصال مايتقفلش
      socket.setInterval(() => {
        socket.send(JSON.stringify({ topic: 'phoenix', event: 'heartbeat', payload: {}, ref: String(++ref) }));
      }, 25000);

      // "بيكتب..." كل 2.5 ثانية — ومعاها وقت الإرسال علشان نحسب الرجوع
      socket.setInterval(() => {
        socket.send(JSON.stringify({
          topic, event: 'broadcast', ref: String(++ref),
          payload: { type: 'broadcast', event: 'typing', payload: { user_id: `vu-${__VU}`, sent_at: Date.now() } },
        }));
      }, 2500);
    });

    socket.on('message', (raw) => {
      const msg = JSON.parse(raw);
      if (msg.event === 'broadcast' && msg.payload?.payload?.user_id === `vu-${__VU}`) {
        rtt.add(Date.now() - msg.payload.payload.sent_at);
        received.add(1);
      }
    });

    socket.setTimeout(() => socket.close(), 60000);
  });

  check(res, { 'اتصل بنجاح (101)': (r) => r && r.status === 101 });
}
