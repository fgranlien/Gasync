# Data-mapping

## Garmin Personal API til Apple Helse

| Garmin-data | HealthKit | Merknad |
| --- | --- | --- |
| Daglige skritt | `stepCount` | Dagssum |
| Aktive kalorier | `activeEnergyBurned` | `burnedActive`, ikke total eller BMR |
| Hvilepuls | `restingHeartRate` | Detaljert døgnendpoint overstyrer sammendraget ved samme dato |
| Pulsmålinger | `heartRate` | Tidsstemplede rader fra `dailyHeartRate` |
| HRV | `heartRateVariabilityRMSSD` | Bare når RMSSD er tilgjengelig, normalt iOS 27; individuelle målinger eller nattens gjennomsnitt. Ellers hoppes HRV over |
| Søvn | `sleepAnalysis` | `inBed` for hele vinduet og `asleepUnspecified` for total søvntid |
| SpO₂ | `oxygenSaturation` | Rå målinger når tilgjengelig, ellers daglig gjennomsnitt |
| Respirasjon | `respiratoryRate` | Daglig gjennomsnitt med min/maks/siste i metadata |
| Væske | `dietaryWater` | Daglig inntak i ml |
| Vekt | `bodyMass` | Kilogram konverteres til gram |
| BMI | `bodyMassIndex` | Tidsstemplet måling |
| Kroppsfett | `bodyFatPercentage` | Prosent konverteres til fraksjon |
| Aktiviteter | `HKWorkout` | Type, varighet og distanse; kalorier lagres som metadata for å unngå dobbeltelling med daglige aktive kalorier |

## Søvnnøyaktighet

`DailySleepDTO` inneholder bekreftet start/slutt og totaler for dyp, lett, REM, våken og umålbar søvn, men ikke tidsstempler for hvert stadium. Gasync derfor:

1. Skriver `inBed` fra Garmins bekreftede start til slutt.
2. Skriver total `sleepTimeSeconds` som ett `asleepUnspecified`-sample som slutter samtidig som sengevinduet.
3. Lagrer stage-totalene som `Gasync*`-metadata.
4. Setter `GasyncTimingPrecision=aggregate-end-aligned` på søvnsamplet.

Dette bevarer total søvntid, men er ikke en rekonstruksjon av når hvert stadium inntraff. Separate `asleepDeep`-, `asleepCore`-, `asleepREM`- og `awake`-samples skrives ikke uten tidsstemplede kildedata.

## HRV-nøyaktighet

Garmin beskriver RMSSD som standardmålet for HRV-status. Apple har både SDNN og RMSSD; Gasync bruker kun RMSSD og aldri SDNN som erstatning. Appen slår opp RMSSD-typen når den kjører. Hvis telefonens HealthKit ikke eksponerer den, hoppes både HRV-henting og HRV-eksport over mens andre datatyper synkroniseres. Dette gjelder normalt iOS 26. Om en app bygget med Xcode 26 kan skrive RMSSD på en iOS 27-telefon, må verifiseres på den fysiske telefonen.

## Ikke eksportert i denne versjonen

| Data | Årsak |
| --- | --- |
| Body Battery | Ingen presis HealthKit-type |
| Stress og stresscore | Ingen presis HealthKit-type |
| Sleep score og søvnstadier | Score mangler HealthKit-type; stadier mangler tidsstempler |
| Training Readiness | Ingen presis HealthKit-type |
| GPS-ruter og FIT-detaljer | Ikke implementert ennå |
| Detaljerte puls-, effekt- og kadensserier i aktiviteter | Krever FIT-parsing og workout-series |
| VO₂ maks, ernæring og kvinnehelse | Ikke implementert ennå |
| Intensitetsminutter og etasjer | Ikke implementert ennå |

## Deduplisering og oppdatering

Hver prøve får en stabil identitet basert på type og Garmin-nøkkel, for eksempel dato for daglige summer eller aktivitets-ID for treningsøkter. Gasync lagrer identitet og fingeravtrykk i egne metadata.

Ved neste synk:

- Uendret prøve hoppes over.
- Endret prøve fra Gasync erstattes.
- Flere eksemplarer av samme Gasync-identitet ryddes.
- Prøver fra andre kilder ignoreres.

## Kilder

- [Garmin Connect Developer Program](https://developer.garmin.com/gc-developer-program/overview/)
- [Garmin Personal API FAQ](https://developer.garmin.com/gc-developer-program/personal/personal-faq/)
- [Garmin Personal API Swagger](https://developer.garmin.com/gc-developer-program/personal/swagger-docs/)
- [Garmin HRV Status](https://www.garmin.com/en-US/garmin-technology/health-science/hrv-status/)
- [Apple HealthKit HRV RMSSD](https://developer.apple.com/documentation/healthkit/hkquantitytypeidentifier/heartratevariabilityrmssd)
- [Apple HealthKit sleep analysis](https://developer.apple.com/documentation/healthkit/hkcategoryvaluesleepanalysis)
