/*
 * Meekijken (bv. Moeke): een alleen-lezen overzicht met enkel wat de ouders kiezen.
 *
 * De ouders bepalen in data.lezer wat de meekijker ziet. Hun app maakt daaruit een
 * "overzicht" (weken vooruit, enkel de gekozen onderdelen) en zet dat in de aparte tabel
 * lezer_planning in Supabase. Het account van de meekijker kan alleen die tabel lezen, niet de
 * volledige planning (zie supabase/opzet.sql, deel 10). Standaard ziet de meekijker niets.
 *
 * Bevat geen DOM-code, zodat het ook in Node getest kan worden.
 */
(function (root) {
  'use strict';

  const L = root.Logica || (typeof require === 'function' ? require('./logica.js') : null);

  /** Onderdelen die je in één keer zichtbaar kan maken. */
  const ONDERDELEN = [
    ['brengen', 'Brengen en ophalen'],
    ['werk', 'Thuis of op kantoor'],
    ['activiteiten', 'Alle activiteiten'],
    ['agenda', 'Alle afspraken uit de agenda'],
    ['todos', "Alle todo's"],
    ['eten', 'Avondeten']
  ];
  const WEKEN = 9; // deze week en 8 weken vooruit
  const AFGEVINKT_DAGEN = 14; // afgevinkte todo's nog zo lang tonen, zodat de meekijker ze kan opvolgen

  function normaliseer(x) {
    const b = x && typeof x === 'object' ? x : {};
    const alles = {};
    ONDERDELEN.forEach(([k]) => { alles[k] = !!(b.alles && b.alles[k] === true); });
    const agenda = {};
    if (b.agenda && typeof b.agenda === 'object') Object.keys(b.agenda).forEach(k => { if (b.agenda[k] === true) agenda[k] = true; });
    return {
      aan: b.aan === true,
      lid: typeof b.lid === 'string' && b.lid ? b.lid : null,
      metLid: b.metLid !== false,
      alles: alles,
      agenda: agenda
    };
  }

  /** Naam van de meekijker: het gekoppelde gezinslid, anders "Moeke". */
  function naam(data) {
    const inst = normaliseer(data && data.lezer);
    const lid = inst.lid && L.lid(data, inst.lid);
    return lid ? lid.naam : 'Moeke';
  }

  function voorLid(inst, wie) {
    if (!inst.metLid || !inst.lid) return false;
    return Array.isArray(wie) ? wie.includes(inst.lid) : wie === inst.lid;
  }

  /** Staat de naam van de meekijker in de titel (bv. "Louis logeert bij Moeke")? */
  function naamInTitel(data, inst, titel) {
    if (!inst.metLid || !inst.lid || !titel) return false;
    const lid = L.lid(data, inst.lid);
    const naam = lid && String(lid.naam || '').trim();
    if (!naam || naam.length < 2) return false;
    const veilig = naam.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
    return new RegExp('(^|[^\\p{L}])' + veilig + '($|[^\\p{L}])', 'iu').test(titel);
  }

  /** Mag de meekijker deze activiteit, afspraak of todo zien? */
  function zichtbaar(data, soort, item) {
    const inst = normaliseer(data && data.lezer);
    if (!inst.aan || !item) return false;
    if (voorLid(inst, item.wie) || naamInTitel(data, inst, item.titel)) return true;
    if (soort === 'activiteit') return inst.alles.activiteiten || item.lezer === true;
    if (soort === 'agenda') return inst.alles.agenda || !!(item.uid && inst.agenda[item.uid]);
    if (soort === 'todo') return inst.alles.todos || (!item.afval && item.lezer === true);
    return false;
  }

  /** Een afspraak uit de agenda (elke keer) zichtbaar maken of niet. */
  function zetAgenda(data, uid, aan) {
    if (!uid) return;
    const inst = normaliseer(data.lezer);
    if (aan) inst.agenda[uid] = true;
    else delete inst.agenda[uid];
    data.lezer = inst;
  }

  /**
   * Het overzicht voor de meekijker. opties:
   *   vandaag        Date
   *   agendaVoorDag  (datum) => [{ uid, titel, tijd, heleDag, wie }]  (afspraken uit de agenda)
   *   extraTodos     [{ titel, deadline, wie, klaar, afval: {...} }]  (bv. afvalophaling)
   */
  function maakOverzicht(data, opties) {
    const o = opties || {};
    const inst = normaliseer(data.lezer);
    if (!inst.aan) return { v: 1, uit: true };
    const vandaag = o.vandaag || new Date();
    const van = L.maandagVan(vandaag);
    const tot = L.plusDagen(van, WEKEN * 7 - 1);
    const leden = {};
    const noteer = ids => [].concat(ids || []).forEach(id => {
      const l = id && L.lid(data, id);
      if (l) leden[id] = { naam: l.naam, kleur: l.kleur };
    });
    const ouders = data.leden.filter(l => l.rol === 'ouder').map(l => l.id);
    const dagen = {};

    for (let d = van; d <= tot; d = L.plusDagen(d, 1)) {
      const s = L.datumSleutel(d);
      const plan = L.dagPlan(data, d);
      const dag = {};
      if (inst.alles.brengen && plan.vakantie) dag.vakantie = plan.vakantie;
      if (plan.school) {
        ['brengen', 'halen'].forEach(veld => {
          if (inst.alles.brengen || voorLid(inst, plan[veld].wie)) {
            dag[veld] = { wie: plan[veld].wie || null, tijd: plan[veld].tijd || '' };
            noteer(plan[veld].wie);
          }
        });
      }
      if (inst.alles.werk && L.weekdagIndex(d) < 5) {
        const werk = {};
        ouders.forEach(id => { if (plan.werk[id]) werk[id] = plan.werk[id]; });
        if (Object.keys(werk).length) { dag.werk = werk; noteer(Object.keys(werk)); }
      }
      const acts = plan.activiteiten.filter(a => zichtbaar(data, 'activiteit', a))
        .map(a => ({ tijd: a.tijd || '', titel: a.titel, wie: (a.wie || []).slice() }));
      const afspraken = (o.agendaVoorDag ? o.agendaVoorDag(d) : []).filter(a => zichtbaar(data, 'agenda', a))
        .map(a => Object.assign({ tijd: a.heleDag ? '' : (a.tijd || ''), titel: a.titel, wie: (a.wie || []).slice(), agenda: true },
          a.heleDag ? { heleDag: true } : {}));
      const alleActs = acts.concat(afspraken).sort((x, y) =>
        ((x.heleDag ? '00:00' : '') + (x.tijd || '99:99')).localeCompare((y.heleDag ? '00:00' : '') + (y.tijd || '99:99')));
      if (alleActs.length) { dag.acts = alleActs; alleActs.forEach(a => noteer(a.wie)); }
      const ap = plan.eten.apart;
      const kokken = [plan.eten.kok].concat(ap ? [ap.kok] : []);
      if ((inst.alles.eten || kokken.some(k => voorLid(inst, k))) && (plan.eten.wat || plan.eten.kok || ap)) {
        dag.eten = { wat: plan.eten.wat || '', kok: plan.eten.kok || null };
        noteer(plan.eten.kok);
        if (ap) {
          dag.eten.apart = { wat: ap.wat || '', kok: ap.kok || null, voor: (ap.voor || []).slice() };
          noteer(ap.kok); noteer(ap.voor);
        }
      }
      if (Object.keys(dag).length) dagen[s] = dag;
    }

    const grensKlaar = L.datumSleutel(L.plusDagen(vandaag, -AFGEVINKT_DAGEN));
    const todos = L.sorteerTodos((data.todos || []).concat(o.extraTodos || [])
      .filter(t => zichtbaar(data, 'todo', t))
      .filter(t => !t.klaar || (t.deadline && t.deadline >= grensKlaar)))
      .map(t => ({ titel: t.titel, deadline: t.deadline || null, wie: t.wie || null, klaar: !!t.klaar }));
    todos.forEach(t => noteer(t.wie));

    return { v: 1, naam: naam(data), lid: inst.lid, van: L.datumSleutel(van), tot: L.datumSleutel(tot), leden: leden, dagen: dagen, todos: todos };
  }

  /** Telt hoeveel er zichtbaar is (voor de uitleg bij de ouders). */
  function telling(overzicht) {
    if (!overzicht || overzicht.uit) return { dagen: 0, todos: 0 };
    return { dagen: Object.keys(overzicht.dagen || {}).length, todos: (overzicht.todos || []).length };
  }

  // ---------- Lezen (bij de meekijker) ----------

  /** Todo's voor één dag uit het overzicht: met die deadline, en op vandaag ook wat te laat is. */
  function todosVoorDag(overzicht, sleutel, vandaagSleutel) {
    const isVandaag = sleutel === vandaagSleutel;
    return (overzicht && overzicht.todos || []).filter(t => !t.klaar &&
      (t.deadline === sleutel || (isVandaag && t.deadline && t.deadline < sleutel)))
      .map(t => Object.assign({}, t, { telaat: t.deadline < sleutel }));
  }

  /** Zelfde groepen als het todo-scherm van de ouders. */
  function todoGroepen(overzicht, vandaag) {
    return L.todoGroepen({ todos: (overzicht && overzicht.todos) || [] }, vandaag);
  }

  const Lezer = { ONDERDELEN, WEKEN, normaliseer, naam, zichtbaar, zetAgenda, maakOverzicht, telling, todosVoorDag, todoGroepen };

  if (typeof module !== 'undefined' && module.exports) module.exports = Lezer;
  else root.Lezer = Lezer;
})(typeof globalThis !== 'undefined' ? globalThis : this);
