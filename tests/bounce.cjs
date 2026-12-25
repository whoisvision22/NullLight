const fs = require('node:fs');
const vm = require('node:vm');
const assert = require('node:assert/strict');
const html = fs.readFileSync('app/Bounce.html', 'utf8');
const ctx = new Proxy({createRadialGradient: () => ({addColorStop() {}}),createLinearGradient: () => ({addColorStop() {}})}, {get(target, prop) {return target[prop] ?? (() => {});}});
const element = {getContext: () => ctx, insertAdjacentHTML() {}, classList: {contains: () => false, toggle() {}}};
const sandbox = {
  Path2D: class {},
  performance: {now: () => 0}, innerWidth: 1280, innerHeight: 720, devicePixelRatio: 1,
  window: {addEventListener() {}}, document: {querySelector: () => element, querySelectorAll: () => [],
    body: element, addEventListener() {}},
  URLSearchParams, location: {search: ''}, requestAnimationFrame() {}, setTimeout() {}, clearTimeout() {}
};
vm.createContext(sandbox);
const run = source => vm.runInContext(source, sandbox);
run(html.match(/<script>([\s\S]*?)<\/script>/)[1]);
run('for(scene=0;scene<9;scene++)render(1.25);scene=5');
run('applyClock({connected:true,bpm:150,sequence:9,player:3,age:30},20,20)');
assert.equal(run('beat'),0.1);
run('frame(400);applyClock({connected:true,bpm:155,sequence:10,player:1,age:0},400,0)');
assert.equal(run('beat'),1);
assert.equal(run('bpm'),155);
run('key("p");frame(800);key("p");applyClock({connected:false},900,0)');
assert.equal(run('beat'),1);
assert.equal(run('bpm'),155);
run('linked=true;key("ArrowUp")');
assert.equal(run('linked'),false);
assert.equal(run('bpm'),156);
console.log('Passed: nine Bounce scenes, CDJ phase alignment, master switch, pause, clock loss and manual override.');
