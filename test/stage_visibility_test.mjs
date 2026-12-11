// Exercise the shipped scheduling script without a GPU or external modules.
import assert from 'node:assert/strict';
import fs from 'node:fs';
import vm from 'node:vm';

const source = fs.readFileSync(new URL('../assets/stage/index.html', import.meta.url), 'utf8')
  .split('<script type="module">')[1].split('</script>')[0];
const pending = new Map();
let id = 0;
let frames = 0;
const events = {};
const document = {
  hidden: false,
  addEventListener: (type, fn) => { events[type] = fn; },
  documentElement: { setAttribute() {} },
  getElementById: () => ({ addEventListener() {} }),
};
const window = {
  location: { search: '' }, addEventListener() {},
  createVelaSailShader: () => ({ resize() {}, render() { frames++; } }),
};
vm.runInNewContext(source, {
  window, document, URLSearchParams, performance,
  requestAnimationFrame(cb) { pending.set(++id, cb); return id; },
  cancelAnimationFrame(key) { pending.delete(key); },
});
function pump(n) {
  const before = frames;
  for (let i = 0; i < n; i++) {
    const batch = [...pending.values()];
    pending.clear();
    batch.forEach(fn => fn(performance.now()));
    assert.ok(pending.size <= 1, 'duplicate animation loop');
  }
  return frames - before;
}
assert.equal(pump(3), 3);
window.velaUpdateState({ visible: false });
const hidden = pump(120);
console.log('hidden frames:', hidden);
assert.equal(hidden, 0);
window.velaUpdateState({ visible: true });
window.velaUpdateState({ visible: true });
assert.equal(pump(10), 10);
document.hidden = true;
events.visibilitychange();
assert.equal(pump(120), 0);
window.velaUpdateState({ visible: false });
document.hidden = false;
events.visibilitychange();
assert.equal(pump(10), 0);
window.velaUpdateState({ visible: true });
assert.equal(pump(10), 10);
console.log('PASS: tab, background, combined visibility and resume');
