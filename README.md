# Gasync

Gasync er en native iOS-app som henter egne data fra Garmin Connect Personal API og skriver kompatible målinger til Apple Helse via HealthKit. Appen er laget for personlig, ikke-kommersiell bruk og har ingen egen backend.

## Funksjoner

- Garmin Personal API med API-nøkkel og access token lagret i Keychain
- Automatisk tokenfornyelse og én ny prøving ved `401`
- Manuell synk og best-effort bakgrunnssynk styrt av iOS
- Aktiviteter, skritt, aktive kalorier, puls, hvilepuls, HRV/RMSSD, søvn, SpO₂, respirasjon, væske, vekt, BMI og kroppsfett
- Oppdatering av egne tidligere HealthKit-prøver uten duplikater
- Delvis resultat med advarsler når enkeltendepunkter feiler
- Ingen Garmin-legitimasjon eller helsedata i source control

Se [docs/data-mapping.md](docs/data-mapping.md) for nøyaktig datadekning og begrensninger.

## Krav

- Mac med Xcode 26 eller nyere. Xcode 27 krever Apple silicon; på en Intel-Mac bruker du Xcode 26 med en macOS-versjon som støttes.
- iPhone med iOS 26 eller nyere. HRV krever at HealthKit på telefonen har RMSSD-typen, normalt iOS 27 eller nyere.
- Garmin Connect Personal API-nøkkel opprettet i Garmin Connect
- Apple Developer-team for signering på fysisk enhet

Garmin Personal API er kun for egne data og personlig, ikke-kommersiell bruk. Kontroller Garmins gjeldende vilkår før bruk.

## Kom i gang

1. Opprett en nøkkel på [Garmin Connect Personal API Tokens](https://connect.garmin.com/app/settings/personalApiToken).
2. Åpne `Gasync.xcodeproj` i Xcode 26 eller Xcode 27.
3. Velg utviklingsteam under **Signing & Capabilities**. Endre bundle identifier hvis `no.fgranlien.Gasync` ikke kan brukes av teamet. Hvis bundle identifier endres, må også `no.fgranlien.Gasync.sync` endres i `Gasync/Info.plist` og `BackgroundSyncManager.swift`.
4. Kjør appen på en iPhone med iOS 26 eller nyere. HRV synkroniseres bare når telefonen støtter RMSSD.
5. Lim inn API-nøkkelen under **Innstillinger**. Nøkkelen vises ikke igjen etter lagring.
6. Velg periode og trykk **Synkroniser nå**. Gi appen tilgang til alle forespurte HealthKit-typer.

Appen kommuniserer direkte med `personal.connectapi.garmin.com` og Apple HealthKit. API-nøkkelen og tokenet lagres med Keychain-beskyttelse `AfterFirstUnlockThisDeviceOnly` for å tillate bakgrunnssynk.

## Bygg og test

Åpne prosjektet i Xcode og kjør `Gasync`-schemet, eller bruk:

```bash
xcodebuild -project Gasync.xcodeproj -scheme Gasync -showdestinations
xcodebuild -project Gasync.xcodeproj -scheme Gasync -destination 'platform=iOS Simulator,name=iPhone 16 Pro' test
```

Velg en tilgjengelig simulator fra `showdestinations`. Test på fysisk enhet før deling fordi HealthKit-tillatelser, Keychain og bakgrunnsjobber har reelle systemavhengigheter.

Statisk prosjektvalidering uten Xcode:

```bash
python3 scripts/validate_project.py
```

GitHub Actions kjører samme validator samt `xcodebuild test` med både Xcode 26 på Intel og Xcode 27 for pushes og pull requests. Workflowen ligger i `.github/workflows/ci.yml`.

## Arkitektur

- `GarminPersonalAPIClient`: autentisering og Garmin-endepunkter
- `SyncEngine`: perioder, paginering, delvise feil og orkestrering
- `HealthDataMapper`: plattformnøytral konvertering og stabile identiteter
- `HealthKitStore`: tillatelser, HealthKit-konvertering og deduplisering
- `CredentialStore`: Keychain for API-nøkkel og token
- `BackgroundSyncManager`: best-effort `BGAppRefreshTask`
- `SyncViewModel` og SwiftUI-visninger: status og brukerinteraksjon

Bare prøver med Gasyncs egne metadata og appens HealthKit-kilde leses ved deduplisering. Data fra Apple Watch eller andre apper endres ikke.

## Viktige begrensninger

- HRV bruker kun HealthKit-typen `heartRateVariabilityRMSSD` og aldri SDNN som erstatning. Typen slås opp når appen kjører; uten støtte hoppes HRV over. Om et Xcode 26-bygg kan bruke RMSSD på en iOS 27-telefon, må verifiseres på fysisk enhet.
- Garmin Personal API gir søvnstadier som totaler, ikke tidsstemplede stadier. Gasync skriver hele sengevinduet som `inBed` og total søvntid som ett end-justert `asleepUnspecified`-sample. Stage-totaler ligger i metadata; appen fabrikkerer ikke separate stadier.
- Body Battery, stress, sleep score og treningsberedskap har ikke presise HealthKit-typer og eksporteres ikke som egne målinger.
- Aktiviteter eksporteres foreløpig som sammendrag. GPS-ruter og detaljerte puls-/effektserier fra FIT-filer er ikke implementert.
- iOS bestemmer når bakgrunnssynk faktisk kjører. Manuell synk er alltid tilgjengelig.
