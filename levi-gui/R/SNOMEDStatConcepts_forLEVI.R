# R Script to count all translated concepts

suppressPackageStartupMessages({
  library(DBI); library(RMariaDB); library(glue)
  library(dplyr); library(ggplot2); library(scales)
})

script_dir <- dirname(sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE)[1]))
source(file.path(script_dir, "statistics_i18n.R"), encoding = "UTF-8")

args <- commandArgs(trailingOnly = TRUE)
db_host    <- args[1]
db_port    <- as.integer(args[2])
db_user    <- args[3]
db_pass    <- args[4]
db_name    <- args[5]
output_dir <- args[6]
cutoff_day <- args[7]                          # z. B. "2026-06-07"
languages  <- strsplit(args[8], ",")[[1]]      # z. B. c("de", "fr", "it")

cutoff      <- paste(cutoff_day, "00:00:00")
int_modules <- c("900000000000207008", "900000000000012004")

dir.create(output_dir, showWarnings = FALSE, recursive = TRUE)

con <- dbConnect(RMariaDB::MariaDB(), host = db_host, port = db_port,
                 user = db_user, password = db_pass, dbname = db_name)

# Get translated concepts per language
sql_onlyActiveConcepts <- glue_sql("
  WITH cur_c AS (
      SELECT fc.id
      FROM full_concept fc
      INNER JOIN (
          SELECT id, MAX(effectiveTime) AS max_time
          FROM full_concept
          WHERE effectiveTime <= {cutoff}
          GROUP BY id
      ) l ON fc.id = l.id AND fc.effectiveTime = l.max_time
      WHERE fc.active = 1
  ),
  cur_d AS (
      SELECT fd.conceptId, fd.languageCode
      FROM full_description fd
      INNER JOIN (
          SELECT id, MAX(effectiveTime) AS max_time
          FROM full_description
          WHERE effectiveTime <= {cutoff}
          GROUP BY id
      ) l ON fd.id = l.id AND fd.effectiveTime = l.max_time
      WHERE fd.active = 1
        AND fd.languageCode IN ({languages*})
  )
  SELECT d.languageCode AS language,
         COUNT(DISTINCT d.conceptId) AS translated_concepts
  FROM cur_d d
  INNER JOIN cur_c c ON c.id = d.conceptId
  GROUP BY d.languageCode
", .con = con)
df_translated <- dbGetQuery(con, sql_onlyActiveConcepts)

# Get active international concepts
sql_intConcepts <- glue_sql("
  SELECT COUNT(*) AS n
  FROM full_concept fc
  INNER JOIN (
      SELECT id, MAX(effectiveTime) AS max_time
      FROM full_concept
      WHERE effectiveTime <= {cutoff}
      GROUP BY id
  ) l ON fc.id = l.id AND fc.effectiveTime = l.max_time
  WHERE fc.active = 1
    AND fc.moduleId IN ({int_modules*})
", .con = con)
total_concepts <- as.numeric(dbGetQuery(con, sql_intConcepts)$n)

dbDisconnect(con)

# Clean the data for visualization
stand_datum <- as.Date(cutoff_day)
stand_label <- stand_label_for(as.Date(cutoff_day))

fmt <- scales::label_number(big.mark = "'")

df_plot <- df_translated %>%
  mutate(
    language            = factor(toupper(language), levels = toupper(languages)),
    translated_concepts = as.numeric(translated_concepts),
    total               = total_concepts,
    pct                 = translated_concepts / total * 100,
    label_count         = fmt(translated_concepts),
    label_pct           = paste0(fmt(translated_concepts), "\n(",
                                 format(round(pct, 1), nsmall = 1), "%)")
  )

palette_language <- setNames(rep("#259462", length(languages)), toupper(languages))

theme_sct <- theme_minimal() +
  theme(
    plot.title = element_text(hjust = 0.5, face = "bold"),
    legend.position = "none",
    axis.title = element_blank(),
    axis.text.y = element_blank(),
    axis.ticks.y = element_blank(),
    panel.grid = element_blank(),
    panel.background = element_rect(fill = "grey95", color = NA),
    plot.background = element_rect(fill = "white", color = NA),
    plot.margin = margin(10, 15, 10, 15)
  )

# Plot for active translated concepts
plot_onlyActiveConcepts <- ggplot(df_plot, aes(x = language, y = translated_concepts, fill = language)) +
  geom_col(width = 0.65) +
  geom_text(aes(label = label_count), vjust = -0.5, fontface = "bold") +
  scale_fill_manual(values = palette_language) +
  scale_y_continuous(expand = expansion(mult = c(0, 0.1))) +
labs(title = tr("pct_title"),
     caption = tr("pct_caption", fmt(total_concepts), stand_label)) +
  theme_sct

# Plot for percentage
plot_concepts_percentage <- ggplot(df_plot, aes(x = language)) +
  geom_col(aes(y = total), width = 0.65, fill = "grey85") +
  geom_col(aes(y = translated_concepts, fill = language), width = 0.65) +
  geom_text(aes(y = translated_concepts, label = label_pct),
            vjust = -0.5, fontface = "bold") +
  scale_fill_manual(values = palette_language) +
  scale_y_continuous(expand = expansion(mult = c(0, 0.15))) +
labs(title = tr("pct_title"),
     caption = tr("pct_caption", fmt(total_concepts), stand_label)) +
  theme_sct

ggsave(file.path(output_dir, "concepts_onlyActive.png"),
       plot_onlyActiveConcepts, width = 8, height = 5, dpi = 150)
ggsave(file.path(output_dir, "concepts_percentage.png"),
       plot_concepts_percentage, width = 8, height = 5, dpi = 150)