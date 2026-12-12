# Meekijken (bv. Moeke)

Een meekijker krijgt een eigen account en ziet een eenvoudig dashboard: **Vandaag**, **Week** (deze
week en 8 weken vooruit) en **Todo's**. Ze kan niets wijzigen of afvinken. Kris en Eva kiezen wat ze ziet;
**standaard ziet ze niets**.

## Zo is het afgeschermd

De volledige planning staat in de tabel `planning`, die alleen ouders kunnen lezen. Voor de meekijker
zet de app van de ouders een apart overzicht in de tabel `lezer_planning`, met enkel wat jullie
aanvinkten. Het account van de meekijker staat in `toegelaten` met rol `lezer` en kan alleen die tabel
lezen (Row Level Security in Supabase). Ze kan ook geen agenda-links, Siri-sleutels of meldingen zien
of gebruiken. Het verbergen gebeurt dus in de database, niet alleen in het scherm.

## Eén keer instellen

1. **Supabase**: open **SQL Editor**, plak de nieuwste [`supabase/opzet.sql`](supabase/opzet.sql)
   (met jullie twee e-mailadressen onderaan) en klik op **Run**. Bestaande gegevens blijven staan.
2. **Gezin > Gezinsleden**: voeg Moeke toe (rol *andere*), als ze er nog niet staat.
3. **Gezin > Meekijken**: vink *Iemand mag meekijken* aan en kies bij *Wie kijkt mee?* Moeke.
4. Vul haar e-mailadres in en tik op **Toegang geven**.
5. Tik op **Link voor Moeke kopiëren** en stuur haar de link. Ze opent hem, tikt op
   **Account aanmaken** met dat e-mailadres en kiest zelf een wachtwoord. Doe dit liefst meteen,
   zeker als *Confirm email* in Supabase uit staat.
   - iPhone, app op het beginscherm: die heeft een eigen geheugen. Laat haar de link daar plakken bij
     **Gezin > Samen delen > Koppel-link plakken**.

## Kiezen wat ze ziet

- **Alles waar Moeke bij staat**: brengen of ophalen door Moeke, als zij kookt, activiteiten en todo's
  met Moeke erbij, en alles met "Moeke" in de titel (bv. "Louis logeert bij Moeke"). Staat standaard
  aan zodra je Moeke kiest.
- **Hele onderdelen**: brengen en ophalen, thuis of op kantoor, alle activiteiten, alle
  agenda-afspraken, alle todo's, avondeten.
- **Per item**: open een activiteit, afspraak uit de agenda of todo en vink **Zichtbaar voor Moeke** aan.
  Bij jullie staat er dan een oogje naast.
- **Bekijk zoals Moeke** toont precies wat zij ziet.
- *Meekijken* uitvinken: ze ziet meteen niets meer. **Weghalen** bij haar e-mailadres: haar account
  heeft geen toegang meer.

## Ingrediënten doorgeven

Kookt Moeke op een dag (bv. elke maandag: zet in de standaardweek bij avondeten *Wie kookt* op Moeke),
dan staat bij haar in de kaart Avondeten de knop **Ingrediënten doorgeven**. Ze vult in wat ze maakt en
wat er nodig is (één per lijn). Jullie zien dat meteen:

- op **Vandaag** in de kaart *Boodschappen voor Moeke* (voor de komende 6 dagen),
- in de kaart Avondeten van die dag, en met een winkelkarretje in de weekweergave.

Op **zaterdagochtend** krijgen jullie ook een pushmelding *Boodschappen voor Moeke* met wat ze doorgaf
voor zondag tot en met de zaterdag erna. Die komt op het uur van jullie ochtendmelding, op elk toestel
waar meldingen aan staan (zie [MELDINGEN.md](MELDINGEN.md)).

## Meldingen voor Moeke

Moeke kan op haar eigen gsm meldingen aanzetten, in haar app bij **Account** > **Meldingen**
(op iPhone alleen in de app op haar beginscherm, iOS 16.4 of nieuwer). Ze krijgt alleen meldingen
over wat jullie met haar delen:

- **Elke ochtend haar dag**: wie brengt en ophaalt, activiteiten, todo's met deadline vandaag en wie
  kookt. Alleen op dagen waarop er iets voor haar staat. Ze kiest zelf het uur (standaard 7:00).
- **Zaterdagochtend, vóór de week waarin ze kookt**: een herinnering om haar ingrediënten door te geven,
  op hetzelfde uur. Alleen voor kookdagen (zondag tot en met de zaterdag erna) waarvoor ze nog niets
  doorgaf; heeft ze alles al ingevuld, dan komt er niets. Dat geldt voor elke dag van die week, niet
  alleen maandag, en ook als ze bij een opgesplitst avondeten de tweede kok is. Zetten jullie haar pas
  ná die zaterdag als kok (bv. op dinsdag voor donderdag), dan komt er geen automatische herinnering
  meer: stuur haar dan zelf een herinnering (zie hieronder).
- **Herinneringen die jullie zelf sturen**: bij **Gezin** > **Meekijken** > *Herinnering sturen naar Moeke*
  typ je een korte boodschap (max. 300 tekens) en tik je **Als melding sturen**. Ze krijgt die meteen,
  als *Bericht van Kris* (of Eva, of *het gezin*). Het bericht wordt nergens bewaard.

Eerst moet minstens één ouder de eigen meldingen aangezet hebben (dan bestaan de sleutels in Supabase),
en moeten `supabase/opzet.sql` (versie 33) en de functie `meldingen` opnieuw in Supabase geplakt zijn.

Let op: jullie zaterdagmelding *Boodschappen voor Moeke* komt op het uur van jullie eigen ochtendmelding.
Geeft Moeke haar ingrediënten pas daarna door, dan staan ze niet in die melding, wel op **Vandaag**.

Dit is het enige wat Moeke kan invullen. Supabase laat het alleen toe voor een dag waarop zij volgens
jullie planning kookt, als gewone kok of als tweede kok bij een opgesplitst avondeten (functie
`bewaar_ingredienten`, sinds versie 33); rechtstreeks in een tabel schrijven kan ze niet. Als tweede kok
hoort het gerecht dat ze invult bij het aparte deel van het avondeten.

## Goed om te weten

- Het overzicht wordt bijgewerkt wanneer een ouder iets wijzigt of de app opent. Opent niemand de app
  een tijd, dan blijft haar overzicht staan zoals het was (onderaan staat wanneer het bijgewerkt is).
- Afgevinkte todo's blijven twee weken zichtbaar bij *Gedaan*, zodat ze kan opvolgen wat klaar is.
- Siri werkt alleen voor ouders. Pushmeldingen krijgt Moeke alleen over wat met haar gedeeld is (zie hierboven).
