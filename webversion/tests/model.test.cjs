const {test} = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const file = path.join(__dirname, '../model.js');
test('browser model exists', () => assert.ok(fs.existsSync(file), 'model.js is not implemented'));
if (fs.existsSync(file)) {
 const M = require(file);
 test('all instruments have eight independent editable patterns', () => {
   const s=M.createSession();
   assert.equal(s.tracks.length,4);
   for(const t of s.tracks) assert.equal(t.patterns.length,8);
   s.tracks[0].patterns[0][0].note=71;
   assert.notEqual(s.tracks[0].patterns[1][0].note,71);
   assert.notEqual(s.tracks[1].patterns[0][0].note,71);
   assert.equal(s.tracks[2].patterns[0].length,11);
 });
 test('export/import retains every audible setting and pattern', () => {
   const s=M.demo(1); s.tracks[0].patterns[2][7].slide=true;
   assert.deepEqual(M.validateSession(JSON.parse(JSON.stringify(s))),s);
 });
 test('invalid imports reject atomically, including nested data and nonfinite values', () => {
   const good=M.createSession();
   for(const mutate of [s=>s.tempo=0,s=>s.tracks.pop(),s=>s.tracks[0].cutoff=NaN,
    s=>s.tracks[0].patterns[0][0].note=300,s=>s.tracks[2].patterns[0][0][0]=7,
    s=>s.song[0].pattern=8,s=>s.song[0].repeats=0,s=>s.fx.feedback=1,
    s=>s.tracks[0].patterns[0][0].slide='yes']) {
     const bad=structuredClone(good);mutate(bad);
     assert.throws(()=>M.validateSession(bad));
   }
   assert.throws(()=>M.validateSession({version:1}));
   assert.deepEqual(M.validateSession(good),good);
 });
 test('swing preserves beat duration and tempo bounds', () => {
   for(const bpm of [60,128,240]) for(const swing of [0,.3,.6]) {
     const a=M.stepDuration(bpm,swing,0), b=M.stepDuration(bpm,swing,1);
     assert.ok(a>0 && b>0);
     assert.ok(Math.abs(a+b-30/bpm)<1e-10);
   }
 });
 test('song position honors repeats and loops arrangement', () => {
   const song=[{pattern:2,repeats:2},{pattern:5,repeats:1}];
   assert.deepEqual([0,1,2,3,4,5].map(bar=>M.songPosition(song,bar).pattern),[2,2,5,2,2,5]);
   assert.equal(M.songPosition(song,2).index,1);
 });
 test('demos are distinct, playable and valid; blank session is silent', () => {
   const empty=M.createSession();
   assert.ok(empty.tracks[0].patterns[0].every(s=>!s.on));
   for(let i=0;i<3;i++) {
    const s=M.demo(i);assert.deepEqual(M.validateSession(s),s);
    assert.ok(s.tracks[0].patterns[0].some(s=>s.on));
    assert.ok(s.tracks.slice(2).some(t=>t.patterns[0][0].some(Boolean)));
   }
   assert.notDeepEqual(M.demo(0),M.demo(1));
 });
}
