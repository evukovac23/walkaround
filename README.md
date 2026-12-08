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

## Otvorene karte

Aplikacija koristi **OpenStreetMap** podatke umjesto Google Maps:

- **OpenStreetMap (OSM)** — otvoreni podaci o ulicama, slobodni za korištenje (ODbL licenca).
- Podaci o ulicama za odabrano područje preuzimaju se i spremaju lokalno, tako da se usporedba rute s ulicama radi na uređaju.
- Prikaz karte temelji se na otvorenim rješenjima (npr. MapLibre), s mogućnošću offline prikaza.

> © OpenStreetMap contributors — podaci o kartama dostupni su pod licencom [ODbL](https://www.openstreetmap.org/copyright).

## Platforma

- iPhone (iOS)
- Swift / SwiftUI
- Core Location za praćenje lokacije
- Lokalna pohrana podataka na uređaju

## Status

Projekt je u ranoj fazi razvoja.
