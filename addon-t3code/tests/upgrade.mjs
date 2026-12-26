// Run in the disposable container with a one-use link on stdin.
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';

const base = 'http://127.0.0.1:3773';
const token = readFileSync(0, 'utf8').trim().split('#token=').at(-1);
const exchange = await fetch(`${base}/oauth/token`, {
  method: 'POST',
  body: new URLSearchParams({
    grant_type: 'urn:ietf:params:oauth:grant-type:token-exchange',
    subject_token_type: 'urn:t3:params:oauth:token-type:environment-bootstrap',
    subject_token: token,
    requested_token_type: 'urn:ietf:params:oauth:token-type:access_token',
  }),
});
assert.equal(exchange.status, 200);
const auth = await exchange.json();
const ticket = await fetch(`${base}/api/auth/websocket-ticket`, {
  method: 'POST', headers: {Authorization: `Bearer ${auth.access_token}`},
});
assert.equal(ticket.status, 200);
const ws = new WebSocket(`ws://127.0.0.1:3773/ws?orchestrationProtocol=2&wsTicket=${encodeURIComponent((await ticket.json()).ticket)}`);
await new Promise((resolve, reject) => { ws.onopen = resolve; ws.onerror = reject; });
let next = 0;
function rpc(tag, payload = {}) {
  const id = String(++next);
  return new Promise((resolve, reject) => {
    ws.onclose = () => reject(new Error(`${tag} disconnected`));
    ws.onmessage = ({data}) => {
      const frame = JSON.parse(data);
      if (frame._tag === 'Ping') ws.send(JSON.stringify({_tag: 'Pong'}));
      if (String(frame.requestId) !== id || frame._tag !== 'Exit') return;
      if (frame.exit._tag !== 'Success') {
        const reason = frame.exit.cause?.[0]?.error?.reason ?? '';
        const safe = String(reason).split('\n')[0].replace(/\S{24,}/g, '[redacted]');
        return reject(new Error(`${tag} rejected: ${safe}`));
      }
      resolve(frame.exit.value);
    };
    ws.send(JSON.stringify({_tag: 'Request', id, tag, payload, headers: []}));
  });
}
try {
  const resources = await rpc('server.getHostResources');
  assert.equal(resources.cpuCount, 1);
  assert.equal(resources.totalMemoryBytes, 3221225472);
  assert.ok(resources.diskTotalBytes > 0 && resources.diskFreeBytes >= 0);
  if (process.argv[2] === 'providers') {
    await rpc('server.refreshProviders');
    for (const [provider, targetVersion] of [['pi', '1.12.0'], ['opencode', '2.6.7']]) {
      console.log('Updating', provider);
      await rpc('server.updateProvider', {provider, targetVersion});
    }
  } else {
  await assert.rejects(rpc('server.updateServer', {targetVersion: 'invalid'}), /rejected/);
  const update = await rpc('server.updateServer', {targetVersion: '0.1.18'});
  assert.equal(update.method, 'boot-service');
  console.log('PASS: server accepted boot-service update');
  }
} finally {
  ws.close();
}
