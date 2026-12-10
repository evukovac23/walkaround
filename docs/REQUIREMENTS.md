# Funkcionalni zahtjevi — Walkaround

Popis onoga što aplikacija radi, izveden iz koda (verzija 0.1.0). Svaki zahtjev ima oznaku (npr. `FR-3.2`) na koju se pozivaju testovi u `WalkaroundTests/`. Uz zahtjev je naveden test koji ga pokriva, ili *ručno* kad ga je moguće provjeriti samo na uređaju (GPS, karta, widgeti).

Brojke (udaljenosti, postoci) dio su zahtjeva: ako se promijene u kodu, treba ih promijeniti i ovdje.

## 1. Šetnja i praćenje lokacije

| Oznaka | Zahtjev | Provjera |
| --- | --- | --- |
| FR-1.1 | Korisnik pokreće i zaustavlja šetnju jednim gumbom (*Start walk* / *Stop walk*). | ručno |
| FR-1.2 | Aplikacija traži samo dopuštenje *While Using the App*. Ako dopuštenje još nije dano, šetnja počinje čim ga korisnik odobri. | ručno |
| FR-1.3 | Ako je pristup lokaciji odbijen, gumb za šetnju je onemogućen i prikazuje se poruka da se lokacija uključi u postavkama. Opoziv dopuštenja tijekom šetnje zaustavlja šetnju. | ručno |
| FR-1.4 | Šetnja se nastavlja bilježiti u pozadini, uz plavi indikator lokacije u statusnoj traci. | ručno |
| FR-1.5 | Odbacuju se pozicije lošije od 40 m točnosti, s negativnom točnošću ili starije od 10 s. | ručno |
| FR-1.6 | Šetnja ne preživljava gašenje aplikacije: pri pokretanju se widgetima javlja da šetnja nije u tijeku. | ručno |
| FR-1.7 | Gumb za centriranje vraća kartu na korisnikovu lokaciju. | ručno |

## 2. Način kretanja (hodanje, bicikl, auto)

| Oznaka | Zahtjev | Provjera |
| --- | --- | --- |
| FR-2.1 | Brzina iznad 12 m/s (~43 km/h) uvijek znači vožnju, bez obzira na senzore pokreta. | `TravelModeTests` |
| FR-2.2 | Pouzdano očitanje senzora odlučuje: auto → vožnja, bicikl → bicikl, hodanje/trčanje → hodanje (ako brzina nije veća od 6 m/s). Nepouzdana očitanja se zanemaruju. | `TravelModeTests` |
| FR-2.3 | Bez senzora odlučuje brzina: do 3 m/s hodanje, do 7 m/s bicikl, iznad toga vožnja. Bez brzine i senzora pretpostavlja se hodanje. Negativna brzina znači da brzina nije poznata. | `TravelModeTests` |
| FR-2.4 | Za svaku poziciju vrijedi zadnje očitanje senzora koje je počelo u trenutku pozicije ili prije njega. | `TravelModeTests` |
| FR-2.5 | Hodanje i trčanje uvijek se broje. Bicikl i vožnja broje se samo ako su uključeni u postavkama (zadano isključeno). Promjena vrijedi od tog trenutka nadalje. | ručno |
| FR-2.6 | Dok se vozi bicikl ili auto koji se ne broji, prikazuje se poruka da se ulice ne broje. | ručno |
| FR-2.7 | Ulice popunjavaju samo satelitske pozicije (s poznatom brzinom) točne na 20 m pješice, 30 m na biciklu, 40 m u autu. | ručno |
| FR-2.8 | Razmaci između pozicija popunjavaju se do 80 m pješice, 150 m na biciklu, 300 m u autu. Skok brži od 6 m/s pješice, 15 m/s na biciklu, 50 m/s u autu je greška GPS-a i ne broji se. | `TravelModeTests`, `StreetMatcherTests` |

## 3. Uparivanje pozicija s ulicama

| Oznaka | Zahtjev | Provjera |
| --- | --- | --- |
| FR-3.1 | Svaka ulica dijeli se na komadiće od najviše 20 m. Dijelovi ulice duljine nula se preskaču. Zbroj duljina komadića jednak je duljini ulice. | `StreetChunkerTests` |
| FR-3.2 | Komadić je prijeđen kad mu pozicija priđe na 20 m ili manje i kad se korisnik kreće u smjeru ulice (najviše 50° odstupanja, u bilo kojem od dva smjera). | `StreetMatcherTests` |
| FR-3.3 | Prva pozicija šetnje (ili prva nakon prekida) ništa ne popunjava, jer se iz nje ne zna smjer. Pomak kraći od 5 m ne daje smjer. | `StreetMatcherTests` |
| FR-3.4 | Poprečna ulica na raskrižju se ne popunjava. | `StreetMatcherTests` |
| FR-3.5 | Pomak se broji na ulici samo ako i početak pomaka leži unutar 20 m od te ulice (pozicija koja "luta" sa zgrade prema ulici ne popunjava je). | `StreetMatcherTests` |
| FR-3.6 | Razmak između dvije pozicije popunjava se uzorcima svakih 8 m, ako nije dulji od dopuštenog (FR-2.8) i od 60 s. Pozicija s vremenom prije prethodne ne popunjava ništa. | `StreetMatcherTests` |
| FR-3.7 | Pozicija koja se ne broji (način kretanja isključen ili nedovoljna točnost) prekida liniju: sljedeća pozicija se ne spaja s onom prije prekida. | `StreetMatcherTests` (`resetTrack`) |
| FR-3.8 | Kad stignu nove ulice, šetnja u tijeku (pamti se samo u memoriji) ponovo se uparuje s njima. | ručno |
| FR-3.9 | Prijeđeni komadići iste ulice spajaju se u linije za crtanje na karti. | `StreetMatcherTests` |

## 4. Pohrana napretka

| Oznaka | Zahtjev | Provjera |
| --- | --- | --- |
| FR-4.1 | Napredak se sprema kao mreža ćelija od ~5 m (0,00005° × 0,00007°) ispod prijeđenih komadića, a ne kao ID-jevi iz karte, pa preživi osvježavanje podataka karte. | `WalkGridTests` |
| FR-4.2 | Komadić je prijeđen ako je barem 75 % njegovih uzoraka (svakih 5 m) u prijeđenoj ćeliji ili uz nju. | `WalkGridTests` |
| FR-4.3 | Ćelije rade na svim stranama svijeta (negativne geografske širine i dužine). | `WalkGridTests` |
| FR-4.4 | GPS ruta se nikad ne sprema na disk. Spremaju se samo ćelije, datumi završetka ulica, kvartova i gradova te datumi posjeta znamenitostima. | `ProgressStoreTests` |
| FR-4.5 | Podaci se spremaju atomarno u Application Support, uz zaštitu datoteke koja dopušta spremanje dok je mobitel zaključan. | ručno |
| FR-4.6 | Oštećena ili nečitljiva datoteka napretka ne ruši aplikaciju: učitava se kao prazan napredak. | `ProgressStoreTests` |
| FR-4.7 | Napredak iz verzije 0.1 (ID-jevi oblika `<way id>:<komadić>`) pretvara se u ćelije pri pokretanju. | ručno |
| FR-4.8 | Datum završetka ulice sprema se samo prvi put; kasnija spremanja ga ne mijenjaju. | `ProgressStoreTests` |

## 5. Statistika

| Oznaka | Zahtjev | Provjera |
| --- | --- | --- |
| FR-5.1 | Statistika zbraja duljinu svih preuzetih ulica i prijeđenu duljinu. Ulice se grupiraju po imenu (OSM ulicu često dijeli na više dijelova). | `ProgressSummaryTests` |
| FR-5.2 | Ulica je završena na 90 % duljine. Postotak nikad nije veći od 100 %. Ulica duljine nula ima 0 %. | `ProgressSummaryTests` |
| FR-5.3 | Redoslijed ulica: započete (najbliže završetku prve), zatim netaknute po abecedi, zatim završene (najnovije prve). | `ProgressSummaryTests` |
| FR-5.4 | Prikazuje se broj započetih i završenih ulica, a popis se može pretraživati po imenu. Prikazuje se prvih 5 ulica, a ostale na zahtjev. | ručno (brojevi: `ProgressSummaryTests`) |
| FR-5.5 | Povlačenjem ulijevo resetira se ulica (svi dijelovi s tim imenom). Ulice koje je križaju zadržavaju svoj napredak. | ručno |

## 6. Ručno crtanje prijeđenih ulica

| Oznaka | Zahtjev | Provjera |
| --- | --- | --- |
| FR-6.1 | U načinu crtanja jedan prst crta liniju, a dva prsta pomiču kartu. Karta se približi na zoom 16,5. | ručno |
| FR-6.2 | Popunjavaju se komadići koji još nisu prijeđeni, kojima su oba kraja i sredina unutar tolerancije od linije (najviše 20 m) i koji idu u smjeru linije (najviše 50°). Poprečne ulice se ne popunjavaju. | `StreetMatcherTests` |
| FR-6.3 | Linija s manje od dvije točke se zanemaruje. | `StreetMatcherTests` |
| FR-6.4 | Nacrtano se prikazuje plavo dok se ne spremi. Zadnja linija se može poništiti, a sve odbaciti. Gumb *Save* je onemogućen dok ništa nije nacrtano. | ručno |

## 7. Kvartovi, gradovi i medalje

| Oznaka | Zahtjev | Provjera |
| --- | --- | --- |
| FR-7.1 | Kvartovi su mjesta tipa `suburb` i `quarter`. Kvart pripada najbližem gradu (`city` ili `town`) do 10 km. | `NeighbourhoodTests` |
| FR-7.2 | Grad koji ima kvartove ne broji se zasebno. Sela i gradovi bez kvartova broje se kao zaseban kvart. | `NeighbourhoodTests` |
| FR-7.3 | Svaka ulica pripada kvartu čija je točka najbliža sredini ulice. Bez ijednog mjesta ulice nemaju kvart. | `NeighbourhoodTests` |
| FR-7.4 | Kvart je završen kad je preuzeto svih 8 tileova oko svakog tilea s njegovim ulicama i kad je svaka ulica u njemu završena. | `NeighbourhoodTests` |
| FR-7.5 | Grad je završen kad ima barem 2 kvarta i svi su završeni. | `NeighbourhoodTests` |
| FR-7.6 | Za završen kvart ili grad jednom se prikaže medalja (zelena za kvart, zlatna za grad). Grad se prikazuje nakon kvarta koji ga je završio. Medalja se ne prikazuje ponovo nakon uvoza napretka. | ručno |
| FR-7.7 | Za kvartove u kojima se hodalo i ostale kvartove istog grada preuzimaju se okolni tileovi, najviše 80 odjednom. | ručno |

## 8. Znamenitosti

| Oznaka | Zahtjev | Provjera |
| --- | --- | --- |
| FR-8.1 | Znamenitosti su imenovani POI-jevi tipa: atrakcija, dvorac, muzej, kazalište, spomenik, zoološki vrt, akvarij. Vjerski objekti samo ako im ime sadrži katedrala, bazilika, sinagoga, džamija (hrvatski ili engleski, bez obzira na velika i mala slova). | `SightTests` |
| FR-8.2 | Znamenitost je posjećena kad joj se priđe na 35 m preciznom pozicijom u načinu kretanja koji se broji. Posjet se bilježi samo prvi put. | `ProgressStoreTests` (prvi posjet), ručno |
| FR-8.3 | Redoslijed: neposjećene prvo (najbliže prve ako je lokacija poznata, inače važnije vrste), zatim posjećene (najnovije prve). | `SightTests` |
| FR-8.4 | ID znamenitosti je ime i položaj zaokružen na 4 decimale, pa je stabilan kad se tileovi osvježe. | `SightTests` |

## 9. Preuzimanje karte i ulica

| Oznaka | Zahtjev | Provjera |
| --- | --- | --- |
| FR-9.1 | Ulice, mjesta i znamenitosti čitaju se iz vektorskih tileova OpenFreeMapa na zoomu 14 (isti koje crta karta). Drugi servisi se ne kontaktiraju. | ručno |
| FR-9.2 | Preuzimaju se tileovi potrebni da se pokrije sve unutar 300 m od korisnika, samo oni kojih još nema. | `StreetStoreTests` |
| FR-9.3 | Ulice su imenovane linije klase `primary`, `secondary`, `tertiary`, `minor` i pješačke ulice (`path`/`pedestrian`). | `VectorTileTests` |
| FR-9.4 | Linije se režu na rubu tilea, pa se ulica koja prelazi u susjedni tile ne broji dvaput. Mjesta i znamenitosti izvan tilea se preskaču. | `VectorTileTests` |
| FR-9.5 | Neispravan ili skraćen tile javlja grešku i ne ruši aplikaciju. | `VectorTileTests` |
| FR-9.6 | Ponovo preuzet tile zamjenjuje svoje stare ulice. | `StreetStoreTests` |
| FR-9.7 | Neuspjelo preuzimanje ponavlja se nakon 15 s, 30 s, 1 min, … najviše 5 min. Šetnja se i dalje bilježi u memoriji. | `RetryDelayTests` |
| FR-9.8 | Ako server vrati 404 (nova verzija podataka), adresa tileova se ponovo dohvaća. | ručno |
| FR-9.9 | ID ulice sadrži tile iz kojeg je pročitana, pa se tile može odrediti iz ID-ja. | `VectorTileTests` |

## 10. Postavke, sigurnosna kopija i brisanje

| Oznaka | Zahtjev | Provjera |
| --- | --- | --- |
| FR-10.1 | Izgled: sustav, svijetli ili tamni. Izbor se pamti. | ručno |
| FR-10.2 | Izvoz sprema napredak u JSON datoteku koju korisnik sam sprema (Files, iCloud Drive). | `ProgressStoreTests` |
| FR-10.3 | Uvoz samo dodaje: ćelije se spajaju, a za datume vrijedi raniji. Ništa se ne briše. | `ProgressStoreTests` |
| FR-10.4 | Datoteka koja nije izvoz Walkarounda odbija se porukom i ne mijenja postojeći napredak. | `ProgressStoreTests` |
| FR-10.5 | *Delete walked streets* briše napredak, a preuzete ulice ostaju. *Delete all data* briše i preuzete ulice. Oboje traži potvrdu. | `ProgressStoreTests`, `StreetStoreTests` |
| FR-10.6 | Stranica privatnosti navodi da nema accounta ni analitike, da podaci ostaju na uređaju i da je izvor karte OpenFreeMap / OpenStreetMap. | ručno |

## 11. Widgeti i kontrole

| Oznaka | Zahtjev | Provjera |
| --- | --- | --- |
| FR-11.1 | Mali widget na početnom zaslonu prikazuje prijeđenu udaljenost, broj završenih ulica i gumb *Start walk* / *Stop*. | ručno |
| FR-11.2 | Okrugli widget na zaključanom zaslonu otvara aplikaciju i pokazuje je li šetnja u tijeku. | ručno |
| FR-11.3 | Kontrola *Walk* (iOS 18) na zaključanom zaslonu ili u Control Centeru pokreće i zaustavlja šetnju bez otvaranja aplikacije. | ručno |
| FR-11.4 | Aplikacija i widgeti dijele samo tri vrijednosti preko App Groupa: je li šetnja u tijeku, prijeđene metre i broj završenih ulica. Lokacija se ne dijeli. | ručno |
