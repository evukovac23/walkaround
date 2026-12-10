# Walkaround

**Walkaround** je iPhone aplikacija koja prati koje si dijelove grada prošao pješice. Dok hodaš, ulice kojima si prošao postupno se "popunjavaju" na karti, pa s vremenom vidiš koliki si dio svoje četvrti ili cijelog grada istražio.

## Ideja

- Otvoriš aplikaciju i kreneš u šetnju.
- Aplikacija bilježi tvoju rutu putem GPS-a.
- Ulice (segmenti ulica) kojima si prošao označavaju se kao posjećene.
- Na karti vidiš koje su ulice popunjene, a koje još čekaju da ih otkriješ.
- Statistika pokazuje postotak istraženih ulica po kvartu i gradu.
- Kad završiš cijeli kvart ili grad, dobiješ medalju.

## Privatnost na prvom mjestu

- **Bez accounta i bez logina** — aplikacija se odmah koristi, bez registracije.
- **Sve ostaje na uređaju** — lokacije, rute i napredak spremaju se isključivo lokalno na iPhoneu.
- **Nema servera, analitike ni praćenja** — podaci o kretanju nikad ne napuštaju uređaj.
- Korisnik u svakom trenutku može obrisati sve svoje podatke.
- U postavkama se napredak može **ručno izvesti** u datoteku (npr. u Files ili iCloud Drive) i kasnije **uvesti** natrag, pa preživi i brisanje aplikacije. Ništa se ne sprema niti šalje automatski; uvoz samo dodaje, ništa ne briše.
- Napredak pojedine ulice briše se povlačenjem ulijevo u statistici (npr. kad je GPS krivo popunio ulicu).
- Ulice koje si već prošao (npr. prije instalacije aplikacije) možeš **nacrtati prstom na karti**, bez da ideš tamo ponovo: gumb s olovkom, pa jednim prstom povlačiš po ulicama, a s dva prsta pomičeš kartu. Popune se dijelovi ulica uz liniju koji idu u njenom smjeru (poprečne ulice ne), prvo plavo dok ne spremiš. Zadnju liniju možeš poništiti, a sve odustati.
- **Sama GPS ruta se ne sprema** — pamti se samo koji su dijelovi ulica prijeđeni.

Aplikacija se spaja na internet samo zbog javnih, otvorenih podataka o karti, i to na jedan jedini servis:

| Što | Kamo | Što se šalje |
| --- | --- | --- |
| Karta i popis ulica (vektorski tileovi) | [OpenFreeMap](https://openfreemap.org) | koji dio karte (tile od ~1,7 km) se učitava, kao i u svakom pregledniku karte |

Ulice se čitaju iz istih tileova koji crtaju kartu, pa nijedan drugi servis ne saznaje gdje se nalaziš. Tvoja točna lokacija i ruta nikad se ne šalju.

## Otvorene karte

Aplikacija koristi **OpenStreetMap** podatke umjesto Google Maps:

- **OpenStreetMap (OSM)** — otvoreni podaci o ulicama, slobodni za korištenje (ODbL licenca).
- Podaci o ulicama za odabrano područje preuzimaju se i spremaju lokalno, tako da se usporedba rute s ulicama radi na uređaju.
- Prikaz karte temelji se na otvorenim rješenjima (npr. MapLibre), s mogućnošću offline prikaza.

> © OpenStreetMap contributors — podaci o kartama dostupni su pod licencom [ODbL](https://www.openstreetmap.org/copyright).

## Kako radi

1. Kad pokreneš šetnju, aplikacija preuzme vektorske tileove (zoom 14) oko tebe s OpenFreeMapa, iz njih pročita imenovane ulice (sloj `transportation_name`) i spremi ih na uređaj.
2. Svaka ulica podijeli se na komadiće od najviše 20 m.
3. Komadić se označi prijeđenim kad ti GPS pozicija priđe na 20 m ili manje i kad se krećeš u smjeru ulice (da se poprečne ulice ne popune na raskrižjima).
   Broje se samo satelitske pozicije točne na 20 m ili bolje (na biciklu 30 m, u autu 40 m, jer je tada mobitel vani, a pri brzini GPS rjeđe pogodi točno; tada se popunjavaju i veći razmaci između pozicija: 150 m na biciklu, 300 m u autu). Unutra mobitel lokaciju procjenjuje preko Wi-Fi-ja i mreže, a ta procjena luta prema obližnjim ulicama, pa se ne broji. Ne broje se ni skokovi brži od trčanja ni pomaci koji ne počinju uz istu ulicu.
4. Napredak se sprema kao mreža ćelija od ~5 m ispod prijeđenih ulica, pa ostaje točan i kad se podaci karte osvježe.
5. Prijeđeni dijelovi crtaju se na karti bojom, a statistika pokazuje koliko si prošao po ulici i ukupno.

### Kvartovi i medalje

Iz istih tileova aplikacija čita i imena mjesta (sloj `place`): gradove, sela i kvartove (u OSM-u označene kao `suburb` ili `quarter`, npr. Đurek, Varteks, Banfica ili Texas u Varaždinu). Karta daje samo točku s imenom kvarta, ne i njegove granice, pa svaka ulica pripada kvartu čija joj je točka najbliža. Kvart pripada najbližem gradu do 10 km udaljenosti. Sela i manji gradovi bez kvartova broje se kao zaseban kvart.

- **Kvart je završen** kad je svaka ulica u njemu završena (90 % duljine). Tada se pojavi zelena medalja.
- **Grad je završen** kad su završeni svi njegovi kvartovi. Tada se pojavi zlatna medalja.
- Medalje se vide i u statistici, a dodirom se ponovo otvaraju.

Da bi se znalo da u kvartu nije ostala nijedna ulica, aplikacija preuzme i tileove oko kvartova u kojima si hodao, te oko ostalih kvartova istog grada (najviše 80 tileova odjednom, ostatak sljedeći put). Za Varaždin je to oko 40 tileova. Šalje se samo koji se tile preuzima, kao i inače.

### Znamenitosti

Iz sloja `poi` istih tileova aplikacija čita znamenitosti: dvorce i palače, muzeje, kazališta, spomenike, zoološke vrtove i druge turističke atrakcije. Od vjerskih objekata uzima samo katedrale, bazilike, sinagoge i džamije, jer svaki grad ima desetke župnih crkava i kapelica. OpenStreetMap nema podatke o broju posjetitelja, pa se znamenitosti biraju po vrsti, a ne po popularnosti.

- Na karti su narančaste točke, a zelene kad ih posjetiš. Imena se vide kad dovoljno približiš kartu.
- **Znamenitost je posjećena** kad joj pješice priđeš na 35 m (vrijede ista pravila točnosti GPS-a kao za ulice).
- Statistika pokazuje koliko si ih posjetio i popis najbližih neposjećenih.

### Hodanje, bicikl i auto

Aplikacija za svaku GPS poziciju procijeni kako se krećeš: senzori pokreta (Core Motion) kažu hodaš li, voziš li bicikl ili si u autu, a brzina to potvrđuje (iznad ~43 km/h je uvijek vožnja). Ako senzori nisu sigurni, odlučuje sama brzina. Hodanje i trčanje uvijek se broje, a bicikl i auto imaju svaki svoj prekidač u postavkama (*Also count streets when*). Podaci o pokretu čitaju se samo na uređaju i nikamo se ne šalju.

### Widgeti

- **Početni zaslon:** mali widget pokazuje koliko si ukupno prošao i koliko ulica si završio. Gumbom *Start walk* / *Stop* pokrećeš ili zaustavljaš šetnju.
- **Zaključani zaslon, prekidač (iOS 18):** kontrola *Walk* ide na mjesto svjetiljke ili kamere na dnu zaključanog zaslona, ili u Control Center. Dodir pokreće ili zaustavlja šetnju bez otvaranja aplikacije.
- **Zaključani zaslon, widget:** okrugli widget ispod sata otvara aplikaciju i pokazuje je li šetnja u tijeku. Widgeti na zaključanom zaslonu iPhonea ne mogu imati gumbe (dodir uvijek otvara aplikaciju), zato je prekidač izveden kao kontrola.

Iz widgeta na početnom zaslonu i iz kontrole šetnja se pokreće bez otvaranja aplikacije: iOS je pokrene u pozadini, a plava strelica u statusnoj traci pokazuje da se lokacija prati. To radi od iOS-a 18, jer se tek od tada dodir na widget ili kontrolu računa kao korištenje aplikacije, pa smije koristiti lokaciju i uz dopuštenje *While Using the App*. Na iOS-u 17 widget i dalje pokazuje napredak, ali je šetnju najsigurnije pokrenuti u aplikaciji.

Widgeti i aplikacija dijele stanje preko App Groupa `group.com.evukovac.walkaround`. Ako potpisuješ svojim Teamom, promijeni ga u oba entitlementsa u `Config/` i u `Shared/WidgetState.swift`.

## Platforma

- iPhone, iOS 17+
- Swift / SwiftUI
- [MapLibre Native](https://github.com/maplibre/maplibre-native) za kartu (Swift Package)
- Core Location za praćenje lokacije
- Core Motion za prepoznavanje hodanja, bicikla i vožnje
- JSON datoteke u Application Support za lokalnu pohranu

## Pokretanje

1. Instaliraj [Xcode](https://apps.apple.com/app/xcode/id497799835) 16 ili noviji.
2. Otvori `Walkaround.xcodeproj`. Xcode sam preuzme MapLibre paket.
3. U postavkama targeta *Walkaround* i *WalkaroundWidgets → Signing & Capabilities* odaberi svoj Team (dovoljan je besplatni Apple ID).
4. Spoji iPhone i pokreni aplikaciju (⌘R).

Struktura koda:

```
Walkaround/
  WalkaroundApp.swift, ContentView.swift   početni ekran s kartom
  AppModel.swift                           povezuje lokaciju, ulice i napredak
  ProgressScreen.swift                     statistika po kvartovima i ulicama
  AwardView.swift                          medalja i popup za završen kvart ili grad
  SettingsScreen.swift                     postavke, privatnost, brisanje podataka
  Location/LocationTracker.swift           Core Location
  Location/TravelMode.swift                hodanje, bicikl ili auto (Core Motion + brzina)
  Map/MapView.swift                        MapLibre karta i slojevi ulica
  Streets/                                 geometrija, vektorski tileovi, uparivanje, pohrana
Shared/                                    stanje i intent za pokretanje šetnje (aplikacija + widgeti)
WalkaroundWidgets/                         widgeti za početni i zaključani zaslon, kontrola
WalkaroundTests/                           unit testovi (Swift Testing)
docs/REQUIREMENTS.md                       funkcionalni zahtjevi
```

## Zahtjevi i testovi

Sve što aplikacija radi popisano je u [docs/REQUIREMENTS.md](docs/REQUIREMENTS.md), s oznakama (npr. `FR-3.2`). Testovi u `WalkaroundTests/` nose iste oznake u imenima, a uz svaki zahtjev piše koji ga test pokriva ili da se provjerava ručno na uređaju.

Testovi se pokreću u Xcodeu s ⌘U ili iz terminala:

```
xcodebuild test -project Walkaround.xcodeproj -scheme Walkaround -destination 'platform=iOS Simulator,name=iPhone 17'
```

## Status

Projekt je u ranoj fazi razvoja.
