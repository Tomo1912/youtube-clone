const { test, before, after } = require('node:test');
const assert = require('node:assert/strict');
const app = require('../server');

let server;
let base;

before(async () => {
  await new Promise((resolve) => {
    server = app.listen(0, '127.0.0.1', resolve);
  });
  base = `http://127.0.0.1:${server.address().port}`;
});

after(() => server.close());

test('health endpoint used by the Kubernetes probes returns healthy', async () => {
  const res = await fetch(`${base}/api/health`);
  assert.equal(res.status, 200);
  assert.equal((await res.json()).status, 'healthy');
});

test('video list returns all videos', async () => {
  const res = await fetch(`${base}/api/videos`);
  assert.equal((await res.json()).length, 6);
});

test('search matches title and channel, ignoring case', async () => {
  const byTitle = await (await fetch(`${base}/api/videos?search=TERRAFORM`)).json();
  assert.deepEqual(byTitle.map((v) => v.id), [4]);

  const byChannel = await (await fetch(`${base}/api/videos?search=cloud native`)).json();
  assert.deepEqual(byChannel.map((v) => v.id), [2]);
});

test('repeated search parameters do not crash the API', async () => {
  const res = await fetch(`${base}/api/videos?search=a&search=b`);
  assert.equal(res.status, 200);
});

test('unknown video and unknown API route return 404', async () => {
  assert.equal((await fetch(`${base}/api/videos/999`)).status, 404);
  assert.equal((await fetch(`${base}/api/nope`)).status, 404);
});

test('frontend is served at the root', async () => {
  const res = await fetch(base);
  assert.equal(res.status, 200);
  assert.match(res.headers.get('content-type'), /text\/html/);
});
