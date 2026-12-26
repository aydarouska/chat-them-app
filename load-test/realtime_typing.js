// =====================================================================
// Realtime load test with k6
// Each virtual user (VU) joins the conversation channel and sends "typing..." every 2.5 seconds,
// and we measure the time from sending until the message comes back (round trip).
//
// Run with:
//   k6 run -e SUPABASE_URL=https://xxx.supabase.co -e ANON_KEY=... \
//          -e ACCESS_TOKEN=<jwt of a member user> -e CONV_ID=<conversation id> load-test/realtime_typing.js
// =====================================================================
import ws from 'k6/ws';
import { check } from 'k6';
import { Trend, Counter } from 'k6/metrics';

const rtt = new Trend('broadcast_round_trip_ms', true);
const received = new Counter('broadcasts_received');

export const options = {
  // Ramp up gradually to 200 users connected at once
  stages: [
    { duration: '30s', target: 50 },
    { duration: '1m', target: 200 },
    { duration: '30s', target: 0 },
  ],
  thresholds: {
    // 95% of messages must come back in under 300 ms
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
      // Join the private channel (Phoenix protocol)
      socket.send(JSON.stringify({
        topic, event: 'phx_join', ref: String(++ref),
        payload: {
          config: { broadcast: { self: true }, presence: { key: '' }, private: true },
          access_token: __ENV.ACCESS_TOKEN,
        },
      }));

      // A heartbeat every 25 seconds keeps the connection open
      socket.setInterval(() => {
        socket.send(JSON.stringify({ topic: 'phoenix', event: 'heartbeat', payload: {}, ref: String(++ref) }));
      }, 25000);

      // "Typing..." every 2.5 seconds — carrying the send time so we can compute the round trip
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
