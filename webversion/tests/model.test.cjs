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
 test('desktop .redbirdsong export and import roundtrip preserves arrangement, patterns and parameters', () => {
   const s = M.demo(0);
   s.title = 'iPad Acid Sketch';
   s.arrangement = {
     loop: false,
     tracks: [
       [{id: 1, pattern: 0, startBeat: 0, durationBeats: 8}, {id: 2, pattern: 2, startBeat: 8, durationBeats: 4}],
       [{id: 3, pattern: 1, startBeat: 4, durationBeats: 4}],
       [{id: 4, pattern: 0, startBeat: 0, durationBeats: 12}],
       []
     ]
   };
   const doc = M.toDesktopSong(s);
   assert.equal(doc.format, 'Redbird.song');
   assert.equal(doc.version, 6);
   assert.equal(doc.patterns303One.length, 32);
   assert.equal(doc.patterns808.length, 32);
   assert.equal(doc.parameters.length, 119);
   assert.equal(doc.arrangement.tracks.length, 4);

   const imported = M.fromDesktopSong(doc);
   assert.equal(imported.title, 'iPad Acid Sketch');
   assert.equal(imported.tempo, s.tempo);
   assert.deepEqual(imported.tracks[0].patterns[0], s.tracks[0].patterns[0]);
   assert.deepEqual(imported.tracks[3].patterns[0], s.tracks[3].patterns[0]);
   assert.deepEqual(
     imported.tracks[2].patterns[0].map(r => r.map(Boolean)),
     s.tracks[2].patterns[0].map(r => r.map(Boolean))
   );
   assert.equal(M.trackPatternAtBar(imported, 0, 0), 0);
   assert.equal(M.trackPatternAtBar(imported, 0, 2), 2);
   assert.equal(M.trackPatternAtBar(imported, 1, 0), null);
   assert.equal(M.trackPatternAtBar(imported, 1, 1), 1);
   assert.equal(M.trackPatternAtBar(imported, 3, 0), null);
 });
}

test('engine patches default to Acid Bass in old sessions and roundtrip through both formats', () => {
  const M = require(file);
  const old = M.demo(0);
  old.tracks.slice(0, 2).forEach(track => delete track.synthPatch);
  const session = M.validateSession(old);
  assert.equal(session.tracks[0].synthPatch.kind, 0);
  session.tracks[0].synthPatch.kind = 4;
  session.tracks[0].synthPatch.shape = .8;
  session.tracks[1].synthPatch.kind = 5;
  assert.deepEqual(M.validateSession(JSON.parse(JSON.stringify(session))), session);
  const desktop = M.toDesktopSong(session);
  assert.deepEqual(desktop.synthPatches.map(patch => patch.kind), [4, 5]);
  assert.deepEqual(M.fromDesktopSong(desktop).tracks.slice(0, 2).map(t => t.synthPatch), desktop.synthPatches);
  session.tracks[0].synthPatch.kind = 99;
  assert.throws(() => M.validateSession(session));
});
