# Medienkorpus-Analyse: Sentiment & Konnotation österreichischer Medien (2014–2024)

Masterarbeit | Automatisierte Inhaltsanalyse mittels LLM (GPT-4o-mini)

---

## Projektübersicht

Dieses Repository enthält den vollständigen Analysecode für die automatisierte Sentiment- und Konnotationsanalyse eines österreichischen Medienkorpus (n = 41.182 Textsegmente, 2014–2024).

Die Analyse wurde mittels der OpenAI Batch API (GPT-4o-mini) durchgeführt und umfasst:
- Sentiment-Klassifikation (positiv / negativ / neutral)
- Konnotationsanalyse mit qualitativer Begründung
- Schlagwortanalyse (Klimakleber, Greta Thunberg, Klimawandel, Fridays for Future, Letzte Generation)
- Automatisch generierter Word-Report

---

## Projektstruktur

```
medienkorpus-analyse/
├── scripts/
│   ├── 01_batch_analyse.R        # Batch-API Analyse (Hauptskript)
│   ├── 02_daten_aufbereitung.R   # Daten laden, bereinigen, zusammenführen
│   ├── 03_analyse_plots.R        # Statistische Analyse & Visualisierungen
│   └── 04_create_report.js       # Word-Dokument Generierung (Node.js)
├── output/
│   └── plots/                    # Generierte Plots (PNG)
├── .gitignore
└── README.md
```

---

## Voraussetzungen

### R (Version 4.5+)
```r
install.packages(c(
  "tidyverse",   # dplyr, ggplot2, stringr, tidyr
  "httr2",       # API-Calls
  "jsonlite",    # JSON parsing
  "readxl",      # Excel einlesen
  "writexl",     # Excel exportieren
  "lubridate"    # Datumsverarbeitung
))
```

### Node.js
```bash
npm install -g docx
```

---

## Workflow

```
1. 01_batch_analyse.R      →  Texte an OpenAI Batch API senden
                               Ergebnisse als CSV speichern (output/batches_run/)

2. 02_daten_aufbereitung.R →  Batch-CSVs zusammenführen (merged.csv)
                               Metadaten extrahieren (Quelle, Datum)
                               Korpus joinen

3. 03_analyse_plots.R      →  Statistische Auswertung
                               Plots generieren (output/plots/)

4. 04_create_report.js     →  Word-Report mit allen Plots erstellen
```

---

## Konfiguration

In `01_batch_analyse.R` die folgenden Parameter anpassen:

```r
CONFIG <- list(
  api_key     = "sk-...",          # OpenAI API Key (NICHT ins Repo!)
  input_file  = "korpus.csv",      # Pfad zur Korpus-Datei
  text_column = "segment_text",    # Spalte mit Texten
  model       = "gpt-4o-mini"      # Modell
)
```

> ⚠️ **API-Key niemals ins Repository pushen!** Nutze eine `.env`-Datei oder Umgebungsvariablen.

---

## Ergebnisse

| Kennzahl | Wert |
|---|---|
| Gesamte Texte | 41.182 |
| Erfolgreich analysiert | 32.753 |
| Analysezeitraum | 2014–2024 |
| Medienquellen | 68 |
| Dominantes Sentiment | Neutral (43,7%) |
| Negativanteil gesamt | 38,1% |

---

## Technologie-Stack

| Tool | Verwendung |
|---|---|
| R 4.5 | Datenanalyse, Visualisierung |
| ggplot2 | Plots |
| httr2 | OpenAI API-Calls |
| GPT-4o-mini | Sentiment-Klassifikation |
| Node.js + docx | Word-Report |

---

## Lizenz

Dieses Repository dient ausschließlich akademischen Zwecken (Masterarbeit).
