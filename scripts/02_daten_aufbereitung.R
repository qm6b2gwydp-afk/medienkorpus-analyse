# ============================================================
#  02_daten_aufbereitung.R
#  Batch-Ergebnisse zusammenführen & Daten aufbereiten
# ============================================================

library(tidyverse)
library(lubridate)
library(readxl)

# ── 1. BATCH-CSVS ZUSAMMENFÜHREN ─────────────────────────────
# Falls merged.csv noch nicht existiert:
merge_batches <- function(out_dir = "output/batches_run") {
  files <- list.files(out_dir, pattern = "batch_\\d+\\.csv$", full.names = TRUE)
  cat(sprintf("→ %d Batch-Dateien gefunden\n", length(files)))
  merged <- files |>
    lapply(read_csv, show_col_types = FALSE) |>
    bind_rows()
  write_csv(merged, file.path(out_dir, "merged.csv"))
  cat(sprintf("✓ merged.csv erstellt: %d Zeilen\n", nrow(merged)))
  merged
}

# ── 2. DATEN LADEN ───────────────────────────────────────────
merged <- read_csv("output/batches_run/merged.csv", show_col_types = FALSE)
korpus <- readRDS("data_clean/korpus_clean.rds")

# ── 3. METADATEN EXTRAHIEREN ─────────────────────────────────
# Format metainfo: QUELLE_YYYYMMDD_HASH
merged <- merged |>
  mutate(
    quelle = str_extract(metainfo, "^[^_]+"),
    datum  = str_extract(metainfo, "(?<=_)\\d{8}"),
    datum  = as.Date(datum, format = "%Y%m%d"),
    jahr   = year(datum),
    monat  = month(datum, label = TRUE, abbr = FALSE),
    monat_n = month(datum)
  )

# ── 4. KORPUS JOINEN ─────────────────────────────────────────
merged_voll <- merged |>
  left_join(
    korpus |>
      select(metainfo, segment_text) |>
      distinct(metainfo, .keep_all = TRUE),
    by = "metainfo"
  )

cat(sprintf("✓ Joined: %d Zeilen, %d Spalten\n", nrow(merged_voll), ncol(merged_voll)))

# ── 5. QUALITÄTSKONTROLLE ────────────────────────────────────
cat("\nSentiment-Verteilung:\n")
print(count(merged_voll, sentiment, sort = TRUE))

cat("\nNA-Analyse:\n")
cat(sprintf("  Fehlende Sentiments : %d\n", sum(is.na(merged_voll$sentiment))))
cat(sprintf("  Fehlende Datumsangaben: %d\n", sum(is.na(merged_voll$datum))))

# ── 6. FEHLER-TEXTE FÜR RETRY IDENTIFIZIEREN ────────────────
retry_df <- merged_voll |>
  filter(is.na(sentiment)) |>
  select(id, metainfo, segment_text)

cat(sprintf("\n→ %d Texte für Retry-Run\n", nrow(retry_df)))
# write_csv(retry_df, "output/retry_texte.csv")

# ── 7. TABELLEN EXPORTIEREN ───────────────────────────────────
library(writexl)

# Sentiment nach Jahr
tab_jahr <- merged_voll |>
  filter(!is.na(sentiment), !is.na(jahr)) |>
  count(jahr, sentiment) |>
  pivot_wider(names_from = sentiment, values_from = n, values_fill = 0) |>
  mutate(gesamt      = negativ + neutral + positiv,
         pct_negativ = round(negativ / gesamt * 100, 1),
         pct_neutral = round(neutral / gesamt * 100, 1),
         pct_positiv = round(positiv / gesamt * 100, 1))

# Sentiment nach Quelle
tab_quelle <- merged_voll |>
  filter(!is.na(sentiment)) |>
  count(quelle, sentiment) |>
  pivot_wider(names_from = sentiment, values_from = n, values_fill = 0) |>
  mutate(gesamt      = negativ + neutral + positiv,
         pct_negativ = round(negativ / gesamt * 100, 1)) |>
  arrange(desc(gesamt))

# Sentiment nach Monat
tab_monat <- merged_voll |>
  filter(!is.na(sentiment), !is.na(monat_n)) |>
  count(monat_n, monat, sentiment) |>
  pivot_wider(names_from = sentiment, values_from = n, values_fill = 0) |>
  mutate(gesamt      = negativ + neutral + positiv,
         pct_negativ = round(negativ / gesamt * 100, 1),
         pct_neutral = round(neutral / gesamt * 100, 1),
         pct_positiv = round(positiv / gesamt * 100, 1)) |>
  arrange(monat_n) |>
  select(monat, negativ, neutral, positiv, gesamt,
         pct_negativ, pct_neutral, pct_positiv)

write_xlsx(list(
  "Nach Jahr"   = tab_jahr,
  "Nach Quelle" = tab_quelle,
  "Nach Monat"  = tab_monat
), "output/sentiment_tabellen.xlsx")

cat("✓ Tabellen exportiert: output/sentiment_tabellen.xlsx\n")
