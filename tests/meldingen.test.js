const test = require('node:test');
const assert = require('node:assert/strict');
const { gebouwd } = require('../scripts/bouw-meldingen.js');

test('Edge Function bevat de actuele js/logica.js en importeert niets van buiten', () => {
  const { oud, nieuw } = gebouwd();
  assert.ok(oud === nieuw, 'Voer npm run bouw-meldingen uit');
  assert.ok(!/^\s*import\s/m.test(oud), 'De Supabase-editor laat geen imports van andere websites toe');
});

test('Edge Function: de meekijker krijgt alleen meldingen uit haar overzicht', async () => {
  const fs = require('fs');
  const os = require('os');
  const path = require('path');
  const map = fs.mkdtempSync(path.join(os.tmpdir(), 'meldingen-'));
  const kopie = path.join(map, 'index.mjs');
  fs.copyFileSync(path.join(__dirname, '..', 'supabase', 'functions', 'meldingen', 'index.ts'), kopie);
  const F = await import(kopie);
  const L = globalThis.Logica;
  const data = L.standaardData();
  data.leden.push({ id: 'moeke', naam: 'Moeke', rol: 'andere', kleur: '#123456' });
  const zaterdag = { datum: new Date(2026, 11, 5), sleutel: '2026-12-05', minuut: 7 * 60 + 2 };
  const ov = { v: 1, lid: 'moeke', leden: {}, todos: [], dagen: {
    '2026-12-05': { acts: [{ tijd: '10:00', titel: 'Voetbal', wie: [] }] },
    '2026-12-07': { eten: { wat: 'Lasagne', kok: 'moeke' } }
  } };
  const lezer = { rol: 'lezer', ochtend: true, ochtend_tijd: '07:00', kook: true, todos: true, todo_tijd: '07:00' };
  const lijst = F.teSturen(L, data, lezer, zaterdag, {}, ov);
  assert.deepEqual(lijst.map(x => x.soort), ['kook', 'ochtend']);
  assert.equal(lijst[0].bericht.titel, 'Je kookt maandag 7 december (Lasagne)');
  assert.equal(lijst[1].bericht.tekst, '10:00 Voetbal');
  // Al gestuurd vandaag, of uitgezet: niets
  assert.deepEqual(F.teSturen(L, data, Object.assign({}, lezer, { laatst_kook: '2026-12-05', ochtend: false }), zaterdag, {}, ov), []);
  // Ouders krijgen geen kookherinnering, wel hun eigen boodschappen- en ochtendmelding
  const ouder = { rol: 'ouder', ochtend: true, ochtend_tijd: '07:00', zonder_school: true, todos: false, kook: true };
  assert.deepEqual(F.teSturen(L, data, ouder, zaterdag, {}, ov).map(x => x.soort), ['boodschap', 'ochtend']);
});
