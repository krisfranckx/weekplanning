const test = require('node:test');
const assert = require('node:assert/strict');
const L = require('../js/logica.js');
const Z = require('../js/lezer.js');

const woensdag = new Date(2026, 11, 2); // 2 december 2026

function gezin() {
  const d = L.standaardData();
  d.leden.push({ id: 'moeke', naam: 'Moeke', rol: 'andere', kleur: '#123456' });
  L.bewaarActiviteit(d, woensdag, { titel: 'Zwemles', tijd: '14:00', wie: ['kind1'] }, 'week');
  L.bewaarActiviteit(d, woensdag, { titel: 'Tandarts', tijd: '16:00', wie: ['kind2'], lezer: true }, 'dag');
  L.bewaarActiviteit(d, woensdag, { titel: 'Polly logeert', tijd: '18:00', wie: ['moeke', 'kind2'] }, 'dag');
  L.bewaarTodo(d, { titel: 'Cadeau kopen', deadline: '2026-12-05', wie: 'ouder1' });
  L.bewaarTodo(d, { titel: 'Taart bakken', deadline: '2026-12-06', wie: 'moeke' });
  L.bewaarTodo(d, { titel: 'Turnzak meegeven', deadline: '2026-12-03', wie: 'ouder2', lezer: true });
  L.zetVeld(d, woensdag, 'halen', { wie: 'moeke', tijd: '12:05' }, 'dag');
  return d;
}

test('standaard ziet de meekijker niets', () => {
  const d = gezin();
  assert.deepEqual(Z.maakOverzicht(d, { vandaag: woensdag }), { v: 1, uit: true });
  // Aan, zonder onderdelen en zonder gekoppeld gezinslid: alleen wat apart aangevinkt is.
  d.lezer = { aan: true };
  const ov = Z.maakOverzicht(d, { vandaag: woensdag });
  assert.deepEqual(Object.keys(ov.dagen), ['2026-12-02']);
  assert.deepEqual(ov.dagen['2026-12-02'].acts.map(a => a.titel), ['Tandarts']);
  assert.deepEqual(ov.todos.map(t => t.titel), ['Turnzak meegeven']);
  assert.deepEqual(Object.keys(ov.leden).sort(), ['kind2', 'ouder2']);
  // Niets apart aangevinkt: helemaal niets
  const leeg = L.standaardData();
  leeg.lezer = { aan: true };
  L.bewaarTodo(leeg, { titel: 'Geheim', deadline: '2026-12-03' });
  const niets = Z.maakOverzicht(leeg, { vandaag: woensdag });
  assert.deepEqual(niets.dagen, {});
  assert.deepEqual(niets.todos, []);
});

test('apart aangevinkt en alles waar de meekijker bij staat', () => {
  const d = gezin();
  d.lezer = { aan: true, lid: 'moeke' };
  const ov = Z.maakOverzicht(d, { vandaag: woensdag });
  const dag = ov.dagen['2026-12-02'];
  assert.deepEqual(dag.acts.map(a => a.titel), ['Tandarts', 'Polly logeert']); // geen zwemles
  assert.deepEqual(dag.halen, { wie: 'moeke', tijd: '12:05' });
  assert.equal(dag.brengen, undefined);
  assert.equal(dag.eten, undefined);
  assert.deepEqual(ov.todos.map(t => t.titel), ['Turnzak meegeven', 'Taart bakken']);
  assert.equal(ov.naam, 'Moeke');
  assert.ok(ov.leden.moeke && ov.leden.kind2 && ov.leden.ouder2);
  assert.equal(ov.leden.kind1, undefined, 'wie niet voorkomt, staat er ook niet in');
  // De volgende woensdag: zwemles is niet gedeeld, dus niets
  assert.equal(ov.dagen['2026-12-09'], undefined);
  assert.equal(ov.van, '2026-11-30');
  assert.equal(ov.tot, '2027-01-31');
});

test('zonder "alles waar ze bij staat" alleen wat apart aangevinkt is', () => {
  const d = gezin();
  d.lezer = { aan: true, lid: 'moeke', metLid: false };
  const ov = Z.maakOverzicht(d, { vandaag: woensdag });
  assert.deepEqual(ov.dagen['2026-12-02'].acts.map(a => a.titel), ['Tandarts']);
  assert.equal(ov.dagen['2026-12-02'].halen, undefined);
  assert.deepEqual(ov.todos.map(t => t.titel), ['Turnzak meegeven']);
});

test('hele onderdelen zichtbaar maken', () => {
  const d = gezin();
  L.zetWerk(d, woensdag, 'ouder1', 'thuis', 'week');
  L.zetVeld(d, woensdag, 'eten', { wat: 'Pizza', kok: 'ouder2' }, 'dag');
  d.lezer = { aan: true, alles: { brengen: true, werk: true, activiteiten: true, todos: true, eten: true } };
  const ov = Z.maakOverzicht(d, { vandaag: woensdag });
  const dag = ov.dagen['2026-12-02'];
  assert.equal(dag.acts.length, 3);
  assert.ok(dag.brengen && dag.halen);
  assert.deepEqual(dag.werk, { ouder1: 'thuis' });
  assert.deepEqual(dag.eten, { wat: 'Pizza', kok: 'ouder2' });
  assert.equal(ov.todos.length, 3);
  // Kerstvakantie: geen brengen, wel de naam van de vakantie
  assert.equal(ov.dagen['2026-12-23'].vakantie, 'Kerstvakantie');
  assert.equal(ov.dagen['2026-12-23'].brengen, undefined);
  // Zaterdag: geen thuis/kantoor
  assert.equal((ov.dagen['2026-12-05'] || {}).werk, undefined);
});

test('afspraken uit de agenda: per reeks of allemaal', () => {
  const d = gezin();
  d.lezer = { aan: true };
  const agenda = datum => L.datumSleutel(datum) === '2026-12-04'
    ? [{ uid: 'a1', titel: 'Kerstmarkt', tijd: '19:00', wie: [] }, { uid: 'a2', titel: 'Dokter', tijd: '09:00', wie: ['ouder1'] },
      { uid: 'a3', titel: 'Sinterklaas', heleDag: true, tijd: '', wie: [] }]
    : [];
  assert.equal(Z.maakOverzicht(d, { vandaag: woensdag, agendaVoorDag: agenda }).dagen['2026-12-04'], undefined);
  Z.zetAgenda(d, 'a1', true);
  Z.zetAgenda(d, 'a3', true);
  let ov = Z.maakOverzicht(d, { vandaag: woensdag, agendaVoorDag: agenda });
  assert.deepEqual(ov.dagen['2026-12-04'].acts.map(a => a.titel), ['Sinterklaas', 'Kerstmarkt']);
  assert.equal(ov.dagen['2026-12-04'].acts[0].heleDag, true);
  Z.zetAgenda(d, 'a1', false);
  d.lezer.alles = { agenda: true };
  ov = Z.maakOverzicht(d, { vandaag: woensdag, agendaVoorDag: agenda });
  assert.equal(ov.dagen['2026-12-04'].acts.length, 3);
});

test('afgevinkte todo\'s blijven twee weken zichtbaar, afval enkel met alle todo\'s', () => {
  const d = gezin();
  d.lezer = { aan: true, lid: 'moeke' };
  L.bewaarTodo(d, { titel: 'Oud', deadline: '2026-11-01', wie: 'moeke', klaar: true });
  L.bewaarTodo(d, { titel: 'Recent', deadline: '2026-11-30', wie: 'moeke', klaar: true });
  const afval = [{ id: 'afval:pmd|2026-12-03', titel: 'PMD buitenzetten', deadline: '2026-12-02', wie: null, klaar: false, afval: {} }];
  let ov = Z.maakOverzicht(d, { vandaag: woensdag, extraTodos: afval });
  assert.deepEqual(ov.todos.map(t => t.titel), ['Recent', 'Turnzak meegeven', 'Taart bakken']);
  d.lezer.alles = { todos: true };
  ov = Z.maakOverzicht(d, { vandaag: woensdag, extraTodos: afval });
  assert.ok(ov.todos.some(t => t.titel === 'PMD buitenzetten'));
  assert.ok(!ov.todos.some(t => 'id' in t), 'geen interne ids naar de meekijker');
});

test('vinkje blijft bewaard: normaliseren, todo wijzigen, vaste activiteit één dag anders', () => {
  const d = L.normaliseer(JSON.parse(JSON.stringify(gezin())));
  const todo = d.todos.find(t => t.titel === 'Turnzak meegeven');
  assert.equal(todo.lezer, true);
  L.bewaarTodo(d, { id: todo.id, titel: 'Turnzak meegeven!' });
  assert.equal(todo.lezer, true, 'zonder lezer-veld blijft het zoals het was');
  L.bewaarTodo(d, { id: todo.id, titel: 'Turnzak meegeven!', lezer: false });
  assert.equal(todo.lezer, undefined);
  const zwem = L.dagPlan(d, woensdag).activiteiten.find(a => a.titel === 'Zwemles');
  L.bewaarActiviteit(d, woensdag, Object.assign({}, zwem, { lezer: true }), 'week');
  const kopie = L.bewaarActiviteit(d, L.plusDagen(woensdag, 7), Object.assign({}, zwem, { tijd: '15:00', lezer: true }), 'dag');
  assert.equal(kopie.lezer, true);
  assert.ok(Z.zichtbaar(Object.assign({}, d, { lezer: { aan: true } }), 'activiteit', kopie));
  assert.ok(!Z.zichtbaar(Object.assign({}, d, { lezer: { aan: false } }), 'activiteit', kopie), 'uit = niets');
});

test('naam van de meekijker in de titel telt ook', () => {
  const d = L.standaardData();
  d.leden.push({ id: 'moeke', naam: 'Moeke', rol: 'andere', kleur: '#123456' });
  L.bewaarTodo(d, { titel: 'Moeke bellen voor kerst', deadline: '2026-12-05' });
  L.bewaarTodo(d, { titel: 'Bomoeke-tekening', deadline: '2026-12-05' });
  L.bewaarActiviteit(d, woensdag, { titel: 'Etentje bij moeke', tijd: '19:00', wie: [] }, 'dag');
  d.lezer = { aan: true, lid: 'moeke' };
  let ov = Z.maakOverzicht(d, { vandaag: woensdag });
  assert.deepEqual(ov.todos.map(t => t.titel), ['Moeke bellen voor kerst']);
  assert.deepEqual(ov.dagen['2026-12-02'].acts.map(a => a.titel), ['Etentje bij moeke']);
  assert.equal(ov.lid, 'moeke');
  d.lezer.metLid = false;
  ov = Z.maakOverzicht(d, { vandaag: woensdag });
  assert.deepEqual(ov.todos, []);
});

test('zaterdagmelding met de boodschappen van de meekijker', () => {
  const d = L.standaardData();
  d.leden.push({ id: 'moeke', naam: 'Moeke', rol: 'andere', kleur: '#123456' });
  d.lezer = { aan: true, lid: 'moeke' };
  const lijsten = {
    '2026-12-07': { gerecht: 'Lasagne', lijst: ['gehakt', 'tomaten'] },
    '2026-12-14': { gerecht: '', lijst: ['prei'] },
    '2026-12-08': { gerecht: 'Soep', lijst: [] }
  };
  const zaterdag = new Date(2026, 11, 5);
  assert.deepEqual(L.boodschappenMelding(d, lijsten, zaterdag), {
    titel: 'Boodschappen voor Moeke', tekst: 'ma 7 dec (Lasagne): gehakt, tomaten'
  });
  assert.equal(L.boodschappenMelding(d, lijsten, new Date(2026, 11, 4)), null, 'alleen op zaterdag');
  assert.equal(L.boodschappenMelding(d, {}, zaterdag), null);
  assert.match(L.boodschappenMelding(d, lijsten, new Date(2026, 11, 12)).tekst, /ma 14 dec: prei/);
});

test('opgesplitst avondeten: meekijker ziet het als zij het tweede gerecht kookt', () => {
  const d = gezin();
  L.zetVeld(d, woensdag, 'eten', { wat: 'Frietjes', kok: 'ouder1', apart: { wat: 'Soep', kok: 'moeke', voor: ['ouder2'] } }, 'dag');
  d.lezer = { aan: true, lid: 'moeke', metLid: true };
  const dag = Z.maakOverzicht(d, { vandaag: woensdag }).dagen['2026-12-02'];
  assert.deepEqual(dag.eten, { wat: 'Frietjes', kok: 'ouder1', apart: { wat: 'Soep', kok: 'moeke', voor: ['ouder2'] } });
});

// ---------- Meldingen voor de meekijker (v32) ----------

function moekeOverzicht() {
  const d = gezin();
  const maandag = new Date(2026, 11, 7);
  L.zetVeld(d, maandag, 'eten', { wat: 'Lasagne', kok: 'moeke' }, 'dag');
  L.zetVeld(d, new Date(2026, 11, 10), 'eten', { wat: '', kok: 'moeke' }, 'dag');
  d.lezer = { aan: true, lid: 'moeke' };
  return Z.maakOverzicht(d, { vandaag: woensdag });
}

test('ochtendmelding voor de meekijker: alleen wat met haar gedeeld is', () => {
  const ov = moekeOverzicht();
  assert.deepEqual(L.meekijkerOchtendMelding(ov, woensdag), {
    titel: 'Woensdag 2 december',
    tekst: 'Ophalen: jij (12:05)\n16:00 Tandarts (Polly)\n18:00 Polly logeert (jij, Polly)'
  });
  assert.deepEqual(L.meekijkerOchtendMelding(ov, new Date(2026, 11, 7)), { titel: 'Maandag 7 december', tekst: 'Jij kookt: Lasagne' });
  assert.match(L.meekijkerOchtendMelding(ov, new Date(2026, 11, 6)).tekst, /^Todo: Taart bakken \(jij\)$/);
  assert.equal(L.meekijkerOchtendMelding(ov, new Date(2026, 11, 8)), null, 'niets gedeeld: geen melding');
  assert.equal(L.meekijkerOchtendMelding({ v: 1, uit: true }, woensdag), null);
  assert.equal(L.meekijkerOchtendMelding(null, woensdag), null);
});

test('ochtendmelding voor de meekijker: alleen vakantie is geen reden voor een melding', () => {
  const ov = { v: 1, lid: 'moeke', leden: {}, dagen: { '2026-12-02': { vakantie: 'Kerstvakantie' } }, todos: [] };
  assert.equal(L.meekijkerOchtendMelding(ov, woensdag), null);
  ov.dagen['2026-12-02'].acts = [{ tijd: '', heleDag: true, titel: 'Uitstap', wie: [] }];
  assert.deepEqual(L.meekijkerOchtendMelding(ov, woensdag), { titel: 'Woensdag 2 december', tekst: 'Geen school: Kerstvakantie\nUitstap' });
});

test('zaterdagherinnering: ingrediënten doorgeven voor de kookdagen van volgende week', () => {
  const ov = moekeOverzicht();
  const zaterdag = new Date(2026, 11, 5);
  assert.deepEqual(L.kookHerinnering(ov, {}, zaterdag), {
    titel: 'Je kookt 2 keer volgende week',
    tekst: 'maandag 7 december (Lasagne)\ndonderdag 10 december\nGeef je ingrediënten door in de app, dan kunnen ze dit weekend boodschappen doen.'
  });
  // Al doorgegeven voor maandag: alleen donderdag nog
  const al = { '2026-12-07': { gerecht: 'Lasagne', lijst: ['gehakt'] }, '2026-12-10': { gerecht: 'Soep', lijst: [] } };
  assert.deepEqual(L.kookHerinnering(ov, al, zaterdag), {
    titel: 'Je kookt donderdag 10 december (Soep)',
    tekst: 'Geef je ingrediënten door in de app, dan kunnen ze dit weekend boodschappen doen.'
  });
  al['2026-12-10'].lijst = ['prei'];
  assert.equal(L.kookHerinnering(ov, al, zaterdag), null, 'alles doorgegeven');
  assert.equal(L.kookHerinnering(ov, {}, new Date(2026, 11, 4)), null, 'alleen op zaterdag');
  assert.equal(L.kookHerinnering(ov, {}, new Date(2026, 11, 12)), null, 'volgende week kookt ze niet');
});

test('zaterdagherinnering ook als tweede kok bij opgesplitst avondeten, op elke dag van de week', () => {
  const d = gezin();
  // Donderdag: Kris kookt pizza, Moeke maakt iets apart voor Eva
  L.zetVeld(d, new Date(2026, 11, 10), 'eten', { wat: 'Pizza', kok: 'ouder1', apart: { wat: 'Soep', kok: 'moeke', voor: ['ouder2'] } }, 'dag');
  d.lezer = { aan: true, lid: 'moeke' };
  const ov = Z.maakOverzicht(d, { vandaag: woensdag });
  const zaterdag = new Date(2026, 11, 5);
  assert.deepEqual(L.kookHerinnering(ov, {}, zaterdag), {
    titel: 'Je kookt donderdag 10 december (Soep)',
    tekst: 'Geef je ingrediënten door in de app, dan kunnen ze dit weekend boodschappen doen.'
  });
  assert.equal(L.kookHerinnering(ov, { '2026-12-10': { gerecht: 'Soep', lijst: ['prei'] } }, zaterdag), null);
});

test('welk deel van het avondeten iemand kookt, en het doorgegeven gerecht op de juiste plaats', () => {
  const eten = { wat: 'Pizza', kok: 'ouder1', apart: { wat: '', kok: 'moeke', voor: ['ouder2'] } };
  assert.equal(L.kookDeel(eten, 'ouder1'), 'hoofd');
  assert.equal(L.kookDeel(eten, 'moeke'), 'apart');
  assert.equal(L.kookDeel(eten, 'ouder2'), null);
  assert.equal(L.kookDeel(eten, null), null);
  assert.equal(L.kookDeel({ wat: '', kok: 'moeke', apart: { kok: 'moeke' } }, 'moeke'), 'hoofd');
  const met = L.etenMetGerecht(eten, 'Soep', 'moeke');
  assert.equal(met.wat, 'Pizza');
  assert.equal(met.apart.wat, 'Soep');
  assert.equal(eten.apart.wat, '', 'origineel blijft ongewijzigd');
  assert.equal(L.etenMetGerecht({ wat: '', kok: 'moeke' }, 'Lasagne', 'moeke').wat, 'Lasagne');
  assert.equal(L.etenMetGerecht({ wat: 'Stoofvlees', kok: 'moeke' }, 'Lasagne', 'moeke').wat, 'Stoofvlees');
});

test('eigen herinnering van een ouder', () => {
  assert.deepEqual(L.eigenBericht('  Turnzak   staat in de gang \n\n\n\nDank je ', 'Kris'),
    { titel: 'Bericht van Kris', tekst: 'Turnzak staat in de gang \n\nDank je' });
  assert.equal(L.eigenBericht('   ', 'Eva'), null);
  assert.equal(L.eigenBericht('Hallo', '').titel, 'Bericht van het gezin');
  assert.equal(L.eigenBericht('x'.repeat(500)).tekst.length, 300);
});
