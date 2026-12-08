# Walkaround

**Walkaround** je iPhone aplikacija koja prati koje si dijelove grada prošao pješice. Dok hodaš, ulice kojima si prošao postupno se "popunjavaju" na karti, pa s vremenom vidiš koliki si dio svoje četvrti ili cijelog grada istražio.

## Ideja

- Otvoriš aplikaciju i kreneš u šetnju.
- Aplikacija bilježi tvoju rutu putem GPS-a.
- Ulice (segmenti ulica) kojima si prošao označavaju se kao posjećene.
- Na karti vidiš koje su ulice popunjene, a koje još čekaju da ih otkriješ.
- Statistika pokazuje postotak istraženih ulica po četvrti i gradu.

## Privatnost na prvom mjestu

- **Bez accounta i bez logina** — aplikacija se odmah koristi, bez registracije.
- **Sve ostaje na uređaju** — lokacije, rute i napredak spremaju se isključivo lokalno na iPhoneu.
- **Nema servera, analitike ni praćenja** — podaci o kretanju nikad ne napuštaju uređaj.
- Korisnik u svakom trenutku može obrisati sve svoje podatke.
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
4. Napredak se sprema kao mreža ćelija od ~5 m ispod prijeđenih ulica, pa ostaje točan i kad se podaci karte osvježe.
5. Prijeđeni dijelovi crtaju se na karti bojom, a statistika pokazuje koliko si prošao po ulici i ukupno.

### Hodanje, bicikl i auto

Aplikacija za svaku GPS poziciju procijeni kako se krećeš: senzori pokreta (Core Motion) kažu hodaš li, voziš li bicikl ili si u autu, a brzina to potvrđuje (iznad ~43 km/h je uvijek vožnja). Ako senzori nisu sigurni, odlučuje sama brzina. Hodanje i trčanje uvijek se broje, a bicikl i auto imaju svaki svoj prekidač u postavkama (*Also count streets when*). Podaci o pokretu čitaju se samo na uređaju i nikamo se ne šalju.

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
3. U postavkama targeta *Walkaround → Signing & Capabilities* odaberi svoj Team (dovoljan je besplatni Apple ID).
4. Spoji iPhone i pokreni aplikaciju (⌘R).

Struktura koda:

```
Walkaround/
  WalkaroundApp.swift, ContentView.swift   početni ekran s kartom
  AppModel.swift                           povezuje lokaciju, ulice i napredak
  ProgressScreen.swift                     statistika po ulicama
  SettingsScreen.swift                     postavke, privatnost, brisanje podataka
  Location/LocationTracker.swift           Core Location
  Location/TravelMode.swift                hodanje, bicikl ili auto (Core Motion + brzina)
  Map/MapView.swift                        MapLibre karta i slojevi ulica
  Streets/                                 geometrija, vektorski tileovi, uparivanje, pohrana
```

## Status

Projekt je u ranoj fazi razvoja.
