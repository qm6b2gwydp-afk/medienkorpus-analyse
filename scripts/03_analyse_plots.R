# ============================================================
#  Medienkorpus Sentiment-Analyse mit OpenAI Batch API
#  Optimiert für ~48.000 Texte | Checkpoint-System inklusive
# ============================================================
#
#  WORKFLOW:
#  1. Korpus einlesen & vorbereiten
#  2. JSONL Batch-Dateien erstellen (max. 50k requests/Batch)
#  3. Batch bei OpenAI einreichen
#  4. Status pollen & Ergebnisse abrufen
#  5. Ergebnisse parsen & in Dataframe zusammenführen
#  6. Visualisierung & Export
#
# ============================================================

library(tidyverse)
library(httr2)
library(jsonlite)
library(readxl)
library(writexl)

# ─────────────────────────────────────────────
# 0. KONFIGURATION – hier anpassen!
# ─────────────────────────────────────────────

CONFIG <- list(
  api_key        = "sk-...",              # <- deinen OpenAI API Key hier eintragen
  input_file     = "korpus.csv",          # <- Pfad zu deiner CSV/XLSX-Datei
  text_column    = "text",                # <- Name der Spalte mit den Texten
  id_column      = "id",                  # <- eindeutige ID-Spalte (oder NULL für Zeilennummer)
  output_dir     = "output/",             # <- Ausgabeordner
  checkpoint_dir = "checkpoints/",        # <- Ordner für Fortschrittsspeicherung
  batch_size     = 45000,                 # <- max 50.000 pro Batch (Puffer eingebaut)
  model          = "gpt-4o-mini",         # <- günstigstes GPT-4 Modell
  poll_interval  = 60,                    # <- Sekunden zwischen Status-Checks
  max_tokens     = 150                    # <- reicht für strukturiertes JSON-Ergebnis
)

# Ordner anlegen
dir.create(CONFIG$output_dir,     showWarnings = FALSE, recursive = TRUE)
dir.create(CONFIG$checkpoint_dir, showWarnings = FALSE, recursive = TRUE)

# ─────────────────────────────────────────────
# 1. DATEN EINLESEN
# ─────────────────────────────────────────────

load_corpus <- function(path, text_col, id_col = NULL) {
  ext <- tools::file_ext(path)
  
  df <- if (ext %in% c("xlsx", "xls")) {
    read_excel(path)
  } else {
    read_csv(path, show_col_types = FALSE)
  }
  
  # ID-Spalte sicherstellen
  if (is.null(id_col) || !id_col %in% names(df)) {
    df <- df |> mutate(.row_id = row_number())
    id_col <- ".row_id"
  }
  
  df <- df |>
    rename(text = all_of(text_col), doc_id = all_of(id_col)) |>
    mutate(
      doc_id = as.character(doc_id),
      text   = str_squish(as.character(text))
    ) |>
    filter(!is.na(text), text != "")
  
  cat(sprintf("✓ Korpus geladen: %d Texte\n", nrow(df)))
  return(df)
}

# ─────────────────────────────────────────────
# 2. SYSTEM-PROMPT
# ─────────────────────────────────────────────

SYSTEM_PROMPT <- '
Du bist ein Experte für Medien- und Diskursanalyse.
Analysiere den folgenden Medientext und antworte NUR mit einem validen JSON-Objekt.
Kein Fließtext, keine Erklärungen außerhalb des JSONs.

JSON-Format (exakt so):
{
  "sentiment": "positiv" | "negativ" | "neutral" | "ambivalent",
  "valenz": <Zahl von -1.0 bis 1.0>,
  "konnotation": "<z.B. bedrohlich, hoffnungsvoll, kritisch, sachlich, alarmierend, emphatisch>",
  "framing": "<dominantes Frame: z.B. Konflikt, Fortschritt, Opfer, Bedrohung, Lösung>",
  "schlagwoerter": ["<Begriff1>", "<Begriff2>", "<Begriff3>"],
  "begruendung": "<1 Satz Begründung>"
}
'

# ─────────────────────────────────────────────
# 3. JSONL BATCH-DATEIEN ERSTELLEN
# ─────────────────────────────────────────────

create_batch_jsonl <- function(df, batch_index, output_dir) {
  filepath <- file.path(output_dir, sprintf("batch_%03d.jsonl", batch_index))
  
  lines <- df |>
    pmap_chr(function(doc_id, text, ...) {
      request_obj <- list(
        custom_id = doc_id,
        method    = "POST",
        url       = "/v1/chat/completions",
        body      = list(
          model      = CONFIG$model,
          max_tokens = CONFIG$max_tokens,
          temperature = 0.1,
          messages   = list(
            list(role = "system", content = SYSTEM_PROMPT),
            list(role = "user",   content = text)
          )
        )
      )
      toJSON(request_obj, auto_unbox = TRUE)
    })
  
  writeLines(lines, filepath)
  cat(sprintf("✓ JSONL erstellt: %s (%d Requests)\n", filepath, nrow(df)))
  return(filepath)
}

# ─────────────────────────────────────────────
# 4. BATCH EINREICHEN
# ─────────────────────────────────────────────

submit_batch <- function(jsonl_path, api_key) {
  # Datei hochladen
  cat("  → Lade Datei hoch...\n")
  
  upload_resp <- request("https://api.openai.com/v1/files") |>
    req_auth_bearer_token(api_key) |>
    req_body_multipart(
      purpose = "batch",
      file    = curl::form_file(jsonl_path)
    ) |>
    req_perform() |>
    resp_body_json()
  
  file_id <- upload_resp$id
  cat(sprintf("  → File ID: %s\n", file_id))
  
  # Batch erstellen
  batch_resp <- request("https://api.openai.com/v1/batches") |>
    req_auth_bearer_token(api_key) |>
    req_body_json(list(
      input_file_id     = file_id,
      endpoint          = "/v1/chat/completions",
      completion_window = "24h"
    )) |>
    req_perform() |>
    resp_body_json()
  
  cat(sprintf("  → Batch ID: %s | Status: %s\n", batch_resp$id, batch_resp$status))
  return(batch_resp$id)
}

# ─────────────────────────────────────────────
# 5. STATUS POLLEN
# ─────────────────────────────────────────────

poll_batch <- function(batch_id, api_key, interval = 60) {
  cat(sprintf("  → Warte auf Batch %s...\n", batch_id))
  
  repeat {
    status_resp <- request(paste0("https://api.openai.com/v1/batches/", batch_id)) |>
      req_auth_bearer_token(api_key) |>
      req_perform() |>
      resp_body_json()
    
    status    <- status_resp$status
    completed <- status_resp$request_counts$completed %||% 0
    total     <- status_resp$request_counts$total     %||% 0
    
    cat(sprintf("  [%s] Status: %-12s | %d / %d abgeschlossen\n",
                format(Sys.time(), "%H:%M:%S"), status, completed, total))
    
    if (status == "completed")  return(status_resp$output_file_id)
    if (status %in% c("failed", "cancelled", "expired")) {
      stop(sprintf("Batch fehlgeschlagen: %s", status))
    }
    
    Sys.sleep(interval)
  }
}

# ─────────────────────────────────────────────
# 6. ERGEBNISSE ABRUFEN
# ─────────────────────────────────────────────

download_results <- function(output_file_id, api_key, save_path) {
  raw <- request(paste0("https://api.openai.com/v1/files/", output_file_id, "/content")) |>
    req_auth_bearer_token(api_key) |>
    req_perform() |>
    resp_body_string()
  
  writeLines(raw, save_path)
  cat(sprintf("  ✓ Ergebnisse gespeichert: %s\n", save_path))
  return(save_path)
}

# ─────────────────────────────────────────────
# 7. ERGEBNISSE PARSEN
# ─────────────────────────────────────────────

parse_results <- function(jsonl_path) {
  lines <- readLines(jsonl_path)
  
  map_dfr(lines, function(line) {
    tryCatch({
      obj     <- fromJSON(line)
      doc_id  <- obj$custom_id
      content <- obj$response$body$choices[[1]]$message$content
      
      # JSON aus Antwort extrahieren (robust gegen Markdown-Blöcke)
      json_str <- str_extract(content, "\\{[\\s\\S]*\\}")
      parsed   <- fromJSON(json_str)
      
      tibble(
        doc_id      = doc_id,
        sentiment   = parsed$sentiment   %||% NA_character_,
        valenz      = parsed$valenz      %||% NA_real_,
        konnotation = parsed$konnotation %||% NA_character_,
        framing     = parsed$framing     %||% NA_character_,
        schlagwoerter = paste(parsed$schlagwoerter %||% "", collapse = ", "),
        begruendung = parsed$begruendung %||% NA_character_,
        parse_error = FALSE
      )
    }, error = function(e) {
      tibble(doc_id = NA_character_, sentiment = NA_character_,
             valenz = NA_real_, konnotation = NA_character_,
             framing = NA_character_, schlagwoerter = NA_character_,
             begruendung = NA_character_, parse_error = TRUE)
    })
  })
}

# ─────────────────────────────────────────────
# 8. CHECKPOINT-SYSTEM
# ─────────────────────────────────────────────

save_checkpoint <- function(state, checkpoint_dir) {
  path <- file.path(checkpoint_dir, "state.rds")
  saveRDS(state, path)
  cat(sprintf("  ✓ Checkpoint gespeichert: %s\n", path))
}

load_checkpoint <- function(checkpoint_dir) {
  path <- file.path(checkpoint_dir, "state.rds")
  if (file.exists(path)) {
    state <- readRDS(path)
    cat(sprintf("  ✓ Checkpoint geladen: %d Batches bereits verarbeitet\n",
                length(state$completed_batches)))
    return(state)
  }
  return(NULL)
}

# ─────────────────────────────────────────────
# 9. HAUPTFUNKTION
# ─────────────────────────────────────────────

run_analysis <- function() {
  cat("\n========================================\n")
  cat("  Medienkorpus Sentiment-Analyse\n")
  cat("========================================\n\n")
  
  # Checkpoint laden (falls vorhanden)
  state <- load_checkpoint(CONFIG$checkpoint_dir)
  
  if (is.null(state)) {
    # Frischer Start
    df <- load_corpus(CONFIG$input_file, CONFIG$text_column, CONFIG$id_column)
    
    # In Batches aufteilen
    batch_indices <- ceiling(seq_len(nrow(df)) / CONFIG$batch_size)
    batches       <- split(df, batch_indices)
    
    state <- list(
      df               = df,
      batches          = batches,
      n_batches        = length(batches),
      completed_batches = list(),
      all_results      = tibble()
    )
    cat(sprintf("→ %d Texte in %d Batch(es) aufgeteilt\n\n",
                nrow(df), length(batches)))
  }
  
  # Batches verarbeiten
  for (i in seq_len(state$n_batches)) {
    batch_key <- as.character(i)
    
    if (batch_key %in% names(state$completed_batches)) {
      cat(sprintf("[Batch %d/%d] Bereits abgeschlossen – übersprungen\n",
                  i, state$n_batches))
      next
    }
    
    cat(sprintf("\n[Batch %d/%d] Starte Verarbeitung...\n", i, state$n_batches))
    
    # JSONL erstellen
    jsonl_path <- create_batch_jsonl(
      state$batches[[i]], i, CONFIG$checkpoint_dir
    )
    
    # Einreichen
    batch_id <- submit_batch(jsonl_path, CONFIG$api_key)
    
    # Warten
    output_file_id <- poll_batch(batch_id, CONFIG$api_key, CONFIG$poll_interval)
    
    # Herunterladen
    result_path <- file.path(CONFIG$checkpoint_dir,
                             sprintf("results_%03d.jsonl", i))
    download_results(output_file_id, CONFIG$api_key, result_path)
    
    # Parsen
    batch_results <- parse_results(result_path)
    state$all_results <- bind_rows(state$all_results, batch_results)
    state$completed_batches[[batch_key]] <- batch_id
    
    # Checkpoint speichern
    save_checkpoint(state, CONFIG$checkpoint_dir)
    
    cat(sprintf("[Batch %d/%d] ✓ Fertig\n", i, state$n_batches))
  }
  
  # ── Ergebnisse zusammenführen ──────────────
  cat("\n→ Füge Ergebnisse mit Korpus zusammen...\n")
  
  df_final <- state$df |>
    left_join(state$all_results, by = "doc_id")
  
  # ── Export ────────────────────────────────
  output_path <- file.path(CONFIG$output_dir, "sentiment_ergebnisse.xlsx")
  write_xlsx(df_final, output_path)
  cat(sprintf("✓ Ergebnisse gespeichert: %s\n", output_path))
  
  # ── Schnellübersicht ──────────────────────
  cat("\n--- ZUSAMMENFASSUNG ---\n")
  cat(sprintf("Gesamt analysiert : %d\n", nrow(df_final)))
  cat(sprintf("Parse-Fehler      : %d\n", sum(df_final$parse_error, na.rm = TRUE)))
  cat("\nSentiment-Verteilung:\n")
  print(count(df_final, sentiment, sort = TRUE))
  cat("\nTop Konnotationen:\n")
  print(count(df_final, konnotation, sort = TRUE) |> head(10))
  cat("\nTop Frames:\n")
  print(count(df_final, framing, sort = TRUE) |> head(10))
  
  return(df_final)
}

# ─────────────────────────────────────────────
# 10. VISUALISIERUNGEN
# ─────────────────────────────────────────────

create_visualizations <- function(df_final) {
  
  # Plot 1: Sentiment-Verteilung
  p1 <- df_final |>
    count(sentiment) |>
    mutate(sentiment = fct_reorder(sentiment, n)) |>
    ggplot(aes(x = sentiment, y = n, fill = sentiment)) +
    geom_col(show.legend = FALSE) +
    geom_text(aes(label = scales::comma(n)), hjust = -0.1) +
    coord_flip() +
    scale_fill_manual(values = c(
      "positiv"    = "#2ecc71",
      "negativ"    = "#e74c3c",
      "neutral"    = "#95a5a6",
      "ambivalent" = "#f39c12"
    )) +
    labs(title = "Sentiment-Verteilung im Medienkorpus",
         x = NULL, y = "Anzahl Texte") +
    theme_minimal(base_size = 13)
  
  ggsave(file.path(CONFIG$output_dir, "plot_sentiment.png"),
         p1, width = 8, height = 5, dpi = 150)
  
  # Plot 2: Top Konnotationen
  p2 <- df_final |>
    count(konnotation, sentiment) |>
    filter(!is.na(konnotation)) |>
    group_by(konnotation) |>
    mutate(total = sum(n)) |>
    ungroup() |>
    filter(total >= 50) |>
    mutate(konnotation = fct_reorder(konnotation, total)) |>
    ggplot(aes(x = konnotation, y = n, fill = sentiment)) +
    geom_col() +
    coord_flip() +
    scale_fill_manual(values = c(
      "positiv"    = "#2ecc71",
      "negativ"    = "#e74c3c",
      "neutral"    = "#95a5a6",
      "ambivalent" = "#f39c12"
    )) +
    labs(title = "Konnotationen nach Sentiment",
         x = NULL, y = "Anzahl Texte", fill = "Sentiment") +
    theme_minimal(base_size = 13)
  
  ggsave(file.path(CONFIG$output_dir, "plot_konnotationen.png"),
         p2, width = 9, height = 6, dpi = 150)
  
  # Plot 3: Valenz-Verteilung
  p3 <- df_final |>
    filter(!is.na(valenz)) |>
    ggplot(aes(x = valenz, fill = sentiment)) +
    geom_histogram(bins = 40, alpha = 0.85) +
    scale_fill_manual(values = c(
      "positiv"    = "#2ecc71",
      "negativ"    = "#e74c3c",
      "neutral"    = "#95a5a6",
      "ambivalent" = "#f39c12"
    )) +
    labs(title = "Valenz-Verteilung (-1 negativ bis +1 positiv)",
         x = "Valenz", y = "Anzahl Texte", fill = "Sentiment") +
    theme_minimal(base_size = 13)
  
  ggsave(file.path(CONFIG$output_dir, "plot_valenz.png"),
         p3, width = 9, height = 5, dpi = 150)
  
  cat("✓ Visualisierungen gespeichert in:", CONFIG$output_dir, "\n")
}

# ─────────────────────────────────────────────
# AUSFÜHREN
# ─────────────────────────────────────────────

# Schritt 1: Analyse starten (oder fortsetzen)
df_ergebnisse <- run_analysis()

# Schritt 2: Visualisierungen erstellen
create_visualizations(df_ergebnisse)
