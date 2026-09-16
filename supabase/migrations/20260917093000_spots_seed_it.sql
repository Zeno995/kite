-- Seed curato degli spot kite/wing italiani (89 righe).
--
-- Perché serve: in OSM, dentro i confini italiani, esistono 24 elementi con
-- sport=kitesurfing, di cui 15 con un nome — ed è esattamente quanto l'import
-- aveva già preso. Di quelle 15 righe, 14 sono scuole, negozi o club. Lo
-- Stagnone è in OSM come due nodi SENZA tag name; Talamone si chiama "Kite
-- surf beach"; Porto Pollo si chiama "Porto Liscia". Nessuna query Overpass
-- può recuperare spot che la sorgente non ha.
--
-- Coordinate da geocoding Nominatim (OSM): il dato è ODbL, quindi
-- l'attribution resta anche sulle righe curate.
--
-- Perché osm_id sintetico e non NULL: spots_osm_id_key è UNIQUE(osm_id)
-- senza NULLS NOT DISTINCT, quindi N righe con osm_id NULL sono tutte legali
-- e `on conflict (osm_id)` non le intercetta mai — un seed con osm_id NULL si
-- duplicherebbe in silenzio a ogni riesecuzione. Il prefisso 'seed/it/' non
-- può collidere con gli osm_id reali, che hanno forma 'node/<id>'/'way/<id>'.

insert into public.spots (name, lat, lon, country, admin_area, source, osm_id, attribution)
values
  ('Lo Stagnone (Marsala)', 37.8604, 12.4809, 'IT', 'Sicilia', 'curated', 'seed/it/lo-stagnone-marsala', '© OpenStreetMap contributors (ODbL) — seed curato'),
  ('Stagnone Nord - Birgi', 37.8857, 12.4985, 'IT', 'Sicilia', 'curated', 'seed/it/stagnone-nord-birgi', '© OpenStreetMap contributors (ODbL) — seed curato'),
  ('Lido Marausa', 37.9404, 12.5104, 'IT', 'Sicilia', 'curated', 'seed/it/lido-marausa', '© OpenStreetMap contributors (ODbL) — seed curato'),
  ('Mondello', 38.2062, 13.3246, 'IT', 'Sicilia', 'curated', 'seed/it/mondello', '© OpenStreetMap contributors (ODbL) — seed curato'),
  ('Capo Peloro - Torre Faro', 38.2661, 15.6459, 'IT', 'Sicilia', 'curated', 'seed/it/capo-peloro-torre-faro', '© OpenStreetMap contributors (ODbL) — seed curato'),
  ('Laghetti di Marinello (Oliveri)', 38.1422, 15.0474, 'IT', 'Sicilia', 'curated', 'seed/it/laghetti-di-marinello-oliveri', '© OpenStreetMap contributors (ODbL) — seed curato'),
  ('Plaia di Catania', 37.4476, 15.0865, 'IT', 'Sicilia', 'curated', 'seed/it/plaia-di-catania', '© OpenStreetMap contributors (ODbL) — seed curato'),
  ('Isola delle Correnti (Portopalo)', 36.6454, 15.0775, 'IT', 'Sicilia', 'curated', 'seed/it/isola-delle-correnti-portopalo', '© OpenStreetMap contributors (ODbL) — seed curato'),
  ('Marzamemi', 36.7418, 15.1177, 'IT', 'Sicilia', 'curated', 'seed/it/marzamemi', '© OpenStreetMap contributors (ODbL) — seed curato'),
  ('Punta Braccetto', 36.8167, 14.4685, 'IT', 'Sicilia', 'curated', 'seed/it/punta-braccetto', '© OpenStreetMap contributors (ODbL) — seed curato'),
  ('Marina di Ragusa', 36.7840, 14.5545, 'IT', 'Sicilia', 'curated', 'seed/it/marina-di-ragusa', '© OpenStreetMap contributors (ODbL) — seed curato'),
  ('Torre Salsa (Siculiana)', 37.3630, 13.3254, 'IT', 'Sicilia', 'curated', 'seed/it/torre-salsa-siculiana', '© OpenStreetMap contributors (ODbL) — seed curato'),
  ('Punta Trettu', 39.1120, 8.4368, 'IT', 'Sardegna', 'curated', 'seed/it/punta-trettu', '© OpenStreetMap contributors (ODbL) — seed curato'),
  ('Porto Botte', 39.0449, 8.5669, 'IT', 'Sardegna', 'curated', 'seed/it/porto-botte', '© OpenStreetMap contributors (ODbL) — seed curato'),
  ('Porto Pino', 38.9655, 8.5953, 'IT', 'Sardegna', 'curated', 'seed/it/porto-pino', '© OpenStreetMap contributors (ODbL) — seed curato'),
  ('Porto Pollo (Palau)', 41.1836, 9.3244, 'IT', 'Sardegna', 'curated', 'seed/it/porto-pollo-palau', '© OpenStreetMap contributors (ODbL) — seed curato'),
  ('Capo Mannu', 40.0345, 8.3820, 'IT', 'Sardegna', 'curated', 'seed/it/capo-mannu', '© OpenStreetMap contributors (ODbL) — seed curato'),
  ('Putzu Idu', 40.0240, 8.4098, 'IT', 'Sardegna', 'curated', 'seed/it/putzu-idu', '© OpenStreetMap contributors (ODbL) — seed curato'),
  ('Su Giudeu - Chia', 38.8840, 8.8635, 'IT', 'Sardegna', 'curated', 'seed/it/su-giudeu-chia', '© OpenStreetMap contributors (ODbL) — seed curato'),
  ('Poetto (Cagliari)', 39.2139, 9.1773, 'IT', 'Sardegna', 'curated', 'seed/it/poetto-cagliari', '© OpenStreetMap contributors (ODbL) — seed curato'),
  ('Porto Giunco (Villasimius)', 39.1105, 9.5217, 'IT', 'Sardegna', 'curated', 'seed/it/porto-giunco-villasimius', '© OpenStreetMap contributors (ODbL) — seed curato'),
  ('Torre Grande (Oristano)', 39.9067, 8.5163, 'IT', 'Sardegna', 'curated', 'seed/it/torre-grande-oristano', '© OpenStreetMap contributors (ODbL) — seed curato'),
  ('Platamona - Marina di Sorso', 40.8290, 8.5542, 'IT', 'Sardegna', 'curated', 'seed/it/platamona-marina-di-sorso', '© OpenStreetMap contributors (ODbL) — seed curato'),
  ('Li Junchi (Badesi)', 40.9737, 8.8534, 'IT', 'Sardegna', 'curated', 'seed/it/li-junchi-badesi', '© OpenStreetMap contributors (ODbL) — seed curato'),
  ('La Cinta (San Teodoro)', 40.7952, 9.6700, 'IT', 'Sardegna', 'curated', 'seed/it/la-cinta-san-teodoro', '© OpenStreetMap contributors (ODbL) — seed curato'),
  ('Talamone', 42.5550, 11.1335, 'IT', 'Toscana', 'curated', 'seed/it/talamone', '© OpenStreetMap contributors (ODbL) — seed curato'),
  ('Giannella (Orbetello)', 42.4360, 11.1672, 'IT', 'Toscana', 'curated', 'seed/it/giannella-orbetello', '© OpenStreetMap contributors (ODbL) — seed curato'),
  ('Feniglia', 42.4131, 11.2191, 'IT', 'Toscana', 'curated', 'seed/it/feniglia', '© OpenStreetMap contributors (ODbL) — seed curato'),
  ('Vada - Rosignano', 43.3509, 10.4582, 'IT', 'Toscana', 'curated', 'seed/it/vada-rosignano', '© OpenStreetMap contributors (ODbL) — seed curato'),
  ('Marina di Cecina', 43.2996, 10.4940, 'IT', 'Toscana', 'curated', 'seed/it/marina-di-cecina', '© OpenStreetMap contributors (ODbL) — seed curato'),
  ('Marina di Grosseto', 42.7178, 10.9810, 'IT', 'Toscana', 'curated', 'seed/it/marina-di-grosseto', '© OpenStreetMap contributors (ODbL) — seed curato'),
  ('Castiglione della Pescaia', 42.7611, 10.8791, 'IT', 'Toscana', 'curated', 'seed/it/castiglione-della-pescaia', '© OpenStreetMap contributors (ODbL) — seed curato'),
  ('Punta Ala', 42.8013, 10.7511, 'IT', 'Toscana', 'curated', 'seed/it/punta-ala', '© OpenStreetMap contributors (ODbL) — seed curato'),
  ('Rimigliano - San Vincenzo', 43.0567, 10.5327, 'IT', 'Toscana', 'curated', 'seed/it/rimigliano-san-vincenzo', '© OpenStreetMap contributors (ODbL) — seed curato'),
  ('Marina di Vecchiano (Bocca di Serchio)', 43.7950, 10.2674, 'IT', 'Toscana', 'curated', 'seed/it/marina-di-vecchiano-bocca-di-serchio', '© OpenStreetMap contributors (ODbL) — seed curato'),
  ('Marina di Massa', 44.0095, 10.1019, 'IT', 'Toscana', 'curated', 'seed/it/marina-di-massa', '© OpenStreetMap contributors (ODbL) — seed curato'),
  ('Focene', 41.8115, 12.2138, 'IT', 'Lazio', 'curated', 'seed/it/focene', '© OpenStreetMap contributors (ODbL) — seed curato'),
  ('Ostia - Canale dei Pescatori', 41.7474, 12.3200, 'IT', 'Lazio', 'curated', 'seed/it/ostia-canale-dei-pescatori', '© OpenStreetMap contributors (ODbL) — seed curato'),
  ('Santa Severa', 42.0218, 11.9536, 'IT', 'Lazio', 'curated', 'seed/it/santa-severa', '© OpenStreetMap contributors (ODbL) — seed curato'),
  ('Sabaudia', 41.3031, 13.0081, 'IT', 'Lazio', 'curated', 'seed/it/sabaudia', '© OpenStreetMap contributors (ODbL) — seed curato'),
  ('Serapo (Gaeta)', 41.2101, 13.5673, 'IT', 'Lazio', 'curated', 'seed/it/serapo-gaeta', '© OpenStreetMap contributors (ODbL) — seed curato'),
  ('Trevignano Romano (Lago di Bracciano)', 42.1400, 12.2835, 'IT', 'Lazio', 'curated', 'seed/it/trevignano-romano-lago-di-bracciano', '© OpenStreetMap contributors (ODbL) — seed curato'),
  ('Miseno (Bacoli)', 40.7867, 14.0841, 'IT', 'Campania', 'curated', 'seed/it/miseno-bacoli', '© OpenStreetMap contributors (ODbL) — seed curato'),
  ('Lido di Paestum', 40.4283, 14.9818, 'IT', 'Campania', 'curated', 'seed/it/lido-di-paestum', '© OpenStreetMap contributors (ODbL) — seed curato'),
  ('Gizzeria - Hang Loose Beach', 38.9355, 16.1913, 'IT', 'Calabria', 'curated', 'seed/it/gizzeria-hang-loose-beach', '© OpenStreetMap contributors (ODbL) — seed curato'),
  ('Punta Alice (Cirò Marina)', 39.4007, 17.1566, 'IT', 'Calabria', 'curated', 'seed/it/punta-alice-ciro-marina', '© OpenStreetMap contributors (ODbL) — seed curato'),
  ('Le Castella', 38.9093, 17.0236, 'IT', 'Calabria', 'curated', 'seed/it/le-castella', '© OpenStreetMap contributors (ODbL) — seed curato'),
  ('Lido di Metaponto', 40.3606, 16.8352, 'IT', 'Basilicata', 'curated', 'seed/it/lido-di-metaponto', '© OpenStreetMap contributors (ODbL) — seed curato'),
  ('Marina di Pisticci', 40.2966, 16.7824, 'IT', 'Basilicata', 'curated', 'seed/it/marina-di-pisticci', '© OpenStreetMap contributors (ODbL) — seed curato'),
  ('Punta Prosciutto', 40.2945, 17.7661, 'IT', 'Puglia', 'curated', 'seed/it/punta-prosciutto', '© OpenStreetMap contributors (ODbL) — seed curato'),
  ('Torre Lapillo', 40.2810, 17.8405, 'IT', 'Puglia', 'curated', 'seed/it/torre-lapillo', '© OpenStreetMap contributors (ODbL) — seed curato'),
  ('Torre San Giovanni (Ugento)', 39.8889, 18.1140, 'IT', 'Puglia', 'curated', 'seed/it/torre-san-giovanni-ugento', '© OpenStreetMap contributors (ODbL) — seed curato'),
  ('Lido Marini', 39.8515, 18.1867, 'IT', 'Puglia', 'curated', 'seed/it/lido-marini', '© OpenStreetMap contributors (ODbL) — seed curato'),
  ('Alimini (Otranto)', 40.1952, 18.4630, 'IT', 'Puglia', 'curated', 'seed/it/alimini-otranto', '© OpenStreetMap contributors (ODbL) — seed curato'),
  ('Torre Canne', 40.8389, 17.4655, 'IT', 'Puglia', 'curated', 'seed/it/torre-canne', '© OpenStreetMap contributors (ODbL) — seed curato'),
  ('Torre Guaceto', 40.7057, 17.7830, 'IT', 'Puglia', 'curated', 'seed/it/torre-guaceto', '© OpenStreetMap contributors (ODbL) — seed curato'),
  ('Margherita di Savoia', 41.3800, 16.1444, 'IT', 'Puglia', 'curated', 'seed/it/margherita-di-savoia', '© OpenStreetMap contributors (ODbL) — seed curato'),
  ('Siponto (Manfredonia)', 41.6100, 15.8976, 'IT', 'Puglia', 'curated', 'seed/it/siponto-manfredonia', '© OpenStreetMap contributors (ODbL) — seed curato'),
  ('Marina di Lesina', 41.9114, 15.3357, 'IT', 'Puglia', 'curated', 'seed/it/marina-di-lesina', '© OpenStreetMap contributors (ODbL) — seed curato'),
  ('Scialmarino (Vieste)', 41.9188, 16.1149, 'IT', 'Puglia', 'curated', 'seed/it/scialmarino-vieste', '© OpenStreetMap contributors (ODbL) — seed curato'),
  ('Punta Penna (Vasto)', 42.1742, 14.7113, 'IT', 'Abruzzo', 'curated', 'seed/it/punta-penna-vasto', '© OpenStreetMap contributors (ODbL) — seed curato'),
  ('Lido Riccio (Ortona)', 42.3808, 14.3676, 'IT', 'Abruzzo', 'curated', 'seed/it/lido-riccio-ortona', '© OpenStreetMap contributors (ODbL) — seed curato'),
  ('Pescara', 42.4664, 14.2285, 'IT', 'Abruzzo', 'curated', 'seed/it/pescara', '© OpenStreetMap contributors (ODbL) — seed curato'),
  ('Campomarino Lido', 41.9598, 15.0548, 'IT', 'Molise', 'curated', 'seed/it/campomarino-lido', '© OpenStreetMap contributors (ODbL) — seed curato'),
  ('Spiaggia di Velluto (Senigallia)', 43.7350, 13.1953, 'IT', 'Marche', 'curated', 'seed/it/spiaggia-di-velluto-senigallia', '© OpenStreetMap contributors (ODbL) — seed curato'),
  ('Marina di Ravenna', 44.4608, 12.2897, 'IT', 'Emilia-Romagna', 'curated', 'seed/it/marina-di-ravenna', '© OpenStreetMap contributors (ODbL) — seed curato'),
  ('Punta Marina Terme', 44.4387, 12.2904, 'IT', 'Emilia-Romagna', 'curated', 'seed/it/punta-marina-terme', '© OpenStreetMap contributors (ODbL) — seed curato'),
  ('Porto Garibaldi', 44.6784, 12.2399, 'IT', 'Emilia-Romagna', 'curated', 'seed/it/porto-garibaldi', '© OpenStreetMap contributors (ODbL) — seed curato'),
  ('Lido di Spina', 44.6507, 12.2477, 'IT', 'Emilia-Romagna', 'curated', 'seed/it/lido-di-spina', '© OpenStreetMap contributors (ODbL) — seed curato'),
  ('Sottomarina (Chioggia)', 45.2149, 12.2939, 'IT', 'Veneto', 'curated', 'seed/it/sottomarina-chioggia', '© OpenStreetMap contributors (ODbL) — seed curato'),
  ('Isola Verde (Chioggia)', 45.1745, 12.3194, 'IT', 'Veneto', 'curated', 'seed/it/isola-verde-chioggia', '© OpenStreetMap contributors (ODbL) — seed curato'),
  ('Rosolina Mare', 45.1360, 12.3212, 'IT', 'Veneto', 'curated', 'seed/it/rosolina-mare', '© OpenStreetMap contributors (ODbL) — seed curato'),
  ('San Nicolò (Lido di Venezia)', 45.4300, 12.3819, 'IT', 'Veneto', 'curated', 'seed/it/san-nicolo-lido-di-venezia', '© OpenStreetMap contributors (ODbL) — seed curato'),
  ('Lido di Jesolo', 45.5033, 12.6324, 'IT', 'Veneto', 'curated', 'seed/it/lido-di-jesolo', '© OpenStreetMap contributors (ODbL) — seed curato'),
  ('Caorle - Spiaggia di Ponente', 45.5928, 12.8742, 'IT', 'Veneto', 'curated', 'seed/it/caorle-spiaggia-di-ponente', '© OpenStreetMap contributors (ODbL) — seed curato'),
  ('Bibione', 45.6427, 13.0547, 'IT', 'Veneto', 'curated', 'seed/it/bibione', '© OpenStreetMap contributors (ODbL) — seed curato'),
  ('Lignano Sabbiadoro', 45.6695, 13.1155, 'IT', 'Friuli-Venezia Giulia', 'curated', 'seed/it/lignano-sabbiadoro', '© OpenStreetMap contributors (ODbL) — seed curato'),
  ('Grado', 45.6765, 13.3984, 'IT', 'Friuli-Venezia Giulia', 'curated', 'seed/it/grado', '© OpenStreetMap contributors (ODbL) — seed curato'),
  ('Barcola (Trieste)', 45.6811, 13.7547, 'IT', 'Friuli-Venezia Giulia', 'curated', 'seed/it/barcola-trieste', '© OpenStreetMap contributors (ODbL) — seed curato'),
  ('Campione del Garda', 45.7528, 10.7488, 'IT', 'Lombardia', 'curated', 'seed/it/campione-del-garda', '© OpenStreetMap contributors (ODbL) — seed curato'),
  ('Navene (Malcesine)', 45.7991, 10.8382, 'IT', 'Veneto', 'curated', 'seed/it/navene-malcesine', '© OpenStreetMap contributors (ODbL) — seed curato'),
  ('Campagnola (Malcesine)', 45.7854, 10.8207, 'IT', 'Veneto', 'curated', 'seed/it/campagnola-malcesine', '© OpenStreetMap contributors (ODbL) — seed curato'),
  ('Torbole', 45.8693, 10.8764, 'IT', 'Trentino-Alto Adige', 'curated', 'seed/it/torbole', '© OpenStreetMap contributors (ODbL) — seed curato'),
  ('Colico - Villatico', 46.1270, 9.3759, 'IT', 'Lombardia', 'curated', 'seed/it/colico-villatico', '© OpenStreetMap contributors (ODbL) — seed curato'),
  ('Gera Lario', 46.1692, 9.3729, 'IT', 'Lombardia', 'curated', 'seed/it/gera-lario', '© OpenStreetMap contributors (ODbL) — seed curato'),
  ('Domaso', 46.1510, 9.3281, 'IT', 'Lombardia', 'curated', 'seed/it/domaso', '© OpenStreetMap contributors (ODbL) — seed curato'),
  ('Dervio', 46.0733, 9.2983, 'IT', 'Lombardia', 'curated', 'seed/it/dervio', '© OpenStreetMap contributors (ODbL) — seed curato'),
  ('Lago di Santa Croce (Farra d''Alpago)', 46.1109, 12.3398, 'IT', 'Veneto', 'curated', 'seed/it/lago-di-santa-croce-farra-d-alpago', '© OpenStreetMap contributors (ODbL) — seed curato'),
  ('Lago di Resia', 46.8017, 10.5305, 'IT', 'Trentino-Alto Adige', 'curated', 'seed/it/lago-di-resia', '© OpenStreetMap contributors (ODbL) — seed curato')
on conflict (osm_id) do update
  set name        = excluded.name,
      lat         = excluded.lat,
      lon         = excluded.lon,
      country     = excluded.country,
      admin_area  = excluded.admin_area,
      attribution = excluded.attribution;

-- ── Backfill del paese sulle righe OSM italiane ──────────────────────
-- addr:country è presente su 1 elemento italiano su 32, quindi 278 righe su
-- 290 hanno country NULL e la UI mostra '—'. Il bbox Italia però contiene sei
-- righe che italiane non sono: vanno escluse a mano, per osm_id.
update public.spots
   set country = 'IT'
 where country is null
   and source = 'osm'
   and lat between 35.4 and 47.2
   and lon between 6.5 and 18.6
   and osm_id not in (
     'node/2470911317', 'node/2470903272', 'node/2470907668',  -- Francia
     'way/620080833',   'way/156002725',                        -- Svizzera
     'way/251795198'                                            -- Tunisia
   );
