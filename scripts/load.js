// Sends requests to TARGET for DURATION seconds and reports how many failed.
// Runs inside the cluster, using the application image because it already has Node.js.
const http = require('http');

const target = process.env.TARGET;
const end = Date.now() + Number(process.env.DURATION) * 1000;
const workers = Number(process.env.WORKERS);
const delay = Number(process.env.DELAY_MS);

let ok = 0;
const failures = {};

// A new connection per request, so every request goes through the Service again
function request() {
  return new Promise((resolve) => {
    const fail = (reason) => {
      failures[reason] = (failures[reason] || 0) + 1;
      resolve();
    };
    const req = http.get(target, { agent: false, timeout: 5000 }, (res) => {
      res.resume();
      res.on('end', () => {
        if (res.statusCode !== 200) return fail(`HTTP ${res.statusCode}`);
        ok += 1;
        resolve();
      });
      res.on('error', (err) => fail(err.code));
    });
    req.on('timeout', () => req.destroy(Object.assign(new Error(), { code: 'TIMEOUT' })));
    req.on('error', (err) => fail(err.code));
  });
}

async function worker() {
  while (Date.now() < end) {
    await request();
    if (delay) await new Promise((resolve) => setTimeout(resolve, delay));
  }
}

Promise.all(Array.from({ length: workers }, worker)).then(() => {
  const failed = Object.values(failures).reduce((a, b) => a + b, 0);
  console.log(JSON.stringify({ ok, failed, failures }));
  process.exit(failed > 0 || ok === 0 ? 1 : 0);
});
