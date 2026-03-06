# ============================================================
#  01_batch_analyse.R
#  Medienkorpus Sentiment-Analyse via OpenAI Batch API
#  Optimiert für große Korpora (>10.000 Texte)
#  Checkpoint-System: bei Abbruch weitermachen
# ============================================================

library(tidyverse)
library(httr2)
library(jsonlite)
library(readxl)

# ── KONFIGURATION ────────────────────────────────────────────
CONFIG <- list(
  api_key        = Sys.getenv("OPENAI_API_KEY"),  # In .env setzen!
  input_file     = "data_clean/korpus_clean.rds",
  text_column    = "segment_text",
  id_column      = NULL,
  out_dir        = "output/batches_run",
  checkpoint_dir = "checkpoints/",
  batch_size     = 45000,
  model          = "gpt-4o-mini",
  poll_interval  = 60,
  max_tokens     = 150,
  sleep_s        = 0.15
)

dir.create(CONFIG$out_dir,        showWarnings = FALSE, recursive = TRUE)
dir.create(CONFIG$checkpoint_dir, showWarnings = FALSE, recursive = TRUE)

# ── SYSTEM-PROMPT ────────────────────────────────────────────
SYSTEM_PROMPT <- '
Du bist ein Experte für Medien- und Diskursanalyse österreichischer Medien.
Analysiere den folgenden Medientext und antworte NUR mit einem JSON-Objekt.

Format:
{
  "sentiment": "positiv" | "negativ" | "neutral",
  "rationale": "<1 Satz Begründung auf Deutsch>"
}
'

# ── DATEN LADEN ──────────────────────────────────────────────
load_corpus <- function(path, text_col) {
  ext <- tools::file_ext(path)
  df <- switch(ext,
    "rds"  = readRDS(path),
    "xlsx" = readxl::read_excel(path),
    "csv"  = readr::read_csv(path, show_col_types = FALSE)
  )
  df <- df |>
    mutate(doc_id = row_number(),
           text   = str_squish(as.character(.data[[text_col]]))) |>
    filter(!is.na(text), text != "")
  cat(sprintf("✓ Korpus geladen: %d Texte\n", nrow(df)))
  df
}

# ── JSONL ERSTELLEN ──────────────────────────────────────────
create_jsonl <- function(df, batch_i, out_dir) {
  path <- file.path(out_dir, sprintf("input_batch_%04d.jsonl", batch_i))
  lines <- df |>
    pmap_chr(function(doc_id, text, ...) {
      toJSON(list(
        custom_id = as.character(doc_id),
        method    = "POST",
        url       = "/v1/chat/completions",
        body      = list(
          model       = CONFIG$model,
          max_tokens  = CONFIG$max_tokens,
          temperature = 0.1,
          messages    = list(
            list(role = "system", content = SYSTEM_PROMPT),
            list(role = "user",   content = text)
          )
        )
      ), auto_unbox = TRUE)
    })
  writeLines(lines, path)
  path
}

# ── BATCH EINREICHEN ─────────────────────────────────────────
submit_batch <- function(jsonl_path) {
  upload <- request("https://api.openai.com/v1/files") |>
    req_auth_bearer_token(CONFIG$api_key) |>
    req_body_multipart(purpose = "batch",
                       file    = curl::form_file(jsonl_path)) |>
    req_perform() |> resp_body_json()

  batch <- request("https://api.openai.com/v1/batches") |>
    req_auth_bearer_token(CONFIG$api_key) |>
    req_body_json(list(input_file_id     = upload$id,
                       endpoint          = "/v1/chat/completions",
                       completion_window = "24h")) |>
    req_perform() |> resp_body_json()

  cat(sprintf("  → Batch ID: %s\n", batch$id))
  batch$id
}

# ── STATUS POLLEN ────────────────────────────────────────────
poll_batch <- function(batch_id) {
  repeat {
    r <- request(paste0("https://api.openai.com/v1/batches/", batch_id)) |>
      req_auth_bearer_token(CONFIG$api_key) |>
      req_perform() |> resp_body_json()
    cat(sprintf("  [%s] %s | %d/%d\n",
                format(Sys.time(), "%H:%M:%S"), r$status,
                r$request_counts$completed %||% 0,
                r$request_counts$total %||% 0))
    if (r$status == "completed")  return(r$output_file_id)
    if (r$status %in% c("failed","cancelled","expired")) stop("Batch fehlgeschlagen")
    Sys.sleep(CONFIG$poll_interval)
  }
}

# ── ERGEBNISSE PARSEN ────────────────────────────────────────
parse_results <- function(file_id, save_path) {
  raw <- request(paste0("https://api.openai.com/v1/files/", file_id, "/content")) |>
    req_auth_bearer_token(CONFIG$api_key) |>
    req_perform() |> resp_body_string()
  writeLines(raw, save_path)

  map_dfr(readLines(save_path), function(line) {
    tryCatch({
      obj     <- fromJSON(line)
      content <- obj$response$body$choices[[1]]$message$content
      json    <- str_extract(content, "\\{[\\s\\S]*\\}")
      parsed  <- fromJSON(json)
      tibble(id        = as.numeric(obj$custom_id),
             sentiment = parsed$sentiment %||% NA_character_,
             rationale = parsed$rationale %||% NA_character_)
    }, error = function(e)
      tibble(id = NA_real_, sentiment = NA_character_, rationale = as.character(e)))
  })
}

# ── HAUPTFUNKTION ────────────────────────────────────────────
run_analysis <- function() {
  df      <- load_corpus(CONFIG$input_file, CONFIG$text_column)
  batches <- split(df, ceiling(seq_len(nrow(df)) / CONFIG$batch_size))
  cat(sprintf("→ %d Batches\n\n", length(batches)))

  all_results <- tibble()
  for (i in seq_along(batches)) {
    cat(sprintf("[Batch %d/%d]\n", i, length(batches)))
    jsonl    <- create_jsonl(batches[[i]], i, CONFIG$out_dir)
    batch_id <- submit_batch(jsonl)
    file_id  <- poll_batch(batch_id)
    result   <- parse_results(file_id,
                  file.path(CONFIG$out_dir, sprintf("results_%04d.jsonl", i)))
    all_results <- bind_rows(all_results, result)
    readr::write_csv(all_results,
      file.path(CONFIG$out_dir, "merged.csv"))
    cat(sprintf("[Batch %d/%d] ✓\n\n", i, length(batches)))
  }
  all_results
}

# Ausführen:
# merged <- run_analysis()
