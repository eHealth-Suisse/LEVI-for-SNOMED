# R Script to count all translated concepts per hierarchy

# Import Libraries
library(DBI)
library(RMariaDB)
library(glue)
library(dplyr)
library(ggplot2)
library(scales)
library(tidyr)
library(tibble)

script_dir <- dirname(sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE)[1]))
source(file.path(script_dir, "statistics_i18n.R"), encoding = "UTF-8")

args <- commandArgs(trailingOnly = TRUE)

host      <- args[1]
port      <- as.integer(args[2])
user      <- args[3]
password  <- args[4]
dbname    <- args[5]
outputDir <- args[6]
cutoff    <- if (length(args) >= 7) args[7] else "2026-06-07"
languages <- if (length(args) >= 8) strsplit(args[8], ",")[[1]] else c("de", "fr", "it")

# Parameter for international modules
international_modules <- c("900000000000207008",   # SNOMED CT core module
                           "900000000000012004")   # SNOMED CT model component module


stopifnot(!is.na(as.Date(cutoff)),
          all(grepl("^[a-z]{2,3}$", languages)))

dir.create(outputDir, showWarnings = FALSE, recursive = TRUE)



# Connection to DB
con <- dbConnect(
  RMariaDB::MariaDB(),
  host     = host,
  port     = port,
  user     = user,
  password = password,
  dbname   = dbname
)
on.exit(dbDisconnect(con), add = TRUE)

top_level <- tribble(
  ~top_id,              ~category,
  "138875005",          "SNOMED CT Concept",
  "123037004",          "Body structure",
  "404684003",          "Clinical finding",
  "308916002",          "Environment or geographical location",
  "272379006",          "Event",
  "363787002",          "Observable entity",
  "410607006",          "Organism",
  "373873005",          "Pharmaceutical / biologic product",
  "78621006",           "Physical force",
  "260787004",          "Physical object",
  "71388002",           "Procedure",
  "362981000",          "Qualifier value",
  "419891008",          "Record artifact",
  "243796009",          "Situation with explicit context",
  "900000000000441003", "SNOMED CT Model Component",
  "48176007",           "Social context",
  "370115009",          "Special concept",
  "123038009",          "Specimen",
  "254291000",          "Staging and scales",
  "105590001",          "Substance"
)

cutoff_ts <- paste(as.character(as.Date(cutoff)), "00:00:00")

for (t in c("tmp_c", "tmp_r", "tmp_top", "tmp_tree", "tmp_pharma", "tmp_cat", "tmp_d"))
  dbExecute(con, paste("DROP TEMPORARY TABLE IF EXISTS", t))

# Get active international concepts
dbExecute(con, glue_sql("
  CREATE TEMPORARY TABLE tmp_c (PRIMARY KEY (id)) AS
  SELECT fc.id
  FROM full_concept fc
  INNER JOIN (
      SELECT id, MAX(effectiveTime) AS mt
      FROM full_concept WHERE effectiveTime <= {cutoff_ts} GROUP BY id
  ) l ON fc.id = l.id AND fc.effectiveTime = l.mt
  WHERE fc.active = 1 AND fc.moduleId IN ({international_modules*})
", .con = con))

# Get active is-a relationships
dbExecute(con, glue_sql("
  CREATE TEMPORARY TABLE tmp_r (INDEX (destinationId), INDEX (sourceId)) AS
  SELECT fr.sourceId, fr.destinationId
  FROM full_relationship fr
  INNER JOIN (
      SELECT id, MAX(effectiveTime) AS mt
      FROM full_relationship WHERE effectiveTime <= {cutoff_ts} GROUP BY id
  ) l ON fr.id = l.id AND fr.effectiveTime = l.mt
  WHERE fr.active = 1
    AND fr.typeId = 116680003
    AND fr.characteristicTypeId = 900000000000011006
    AND fr.moduleId IN ({international_modules*})
", .con = con))

# Get top-level concepts
dbExecute(con, "
  CREATE TEMPORARY TABLE tmp_top AS
  SELECT DISTINCT sourceId AS id FROM tmp_r WHERE destinationId = 138875005
")

# Get children per top level
dbExecute(con, "
  CREATE TEMPORARY TABLE tmp_tree (INDEX (conceptId), INDEX (top_id)) AS
  WITH RECURSIVE tree (conceptId, top_id) AS (
      SELECT id, id FROM tmp_top
      UNION
      SELECT r.sourceId, t.top_id
      FROM tree t
      INNER JOIN tmp_r r ON r.destinationId = t.conceptId
  )
  SELECT DISTINCT conceptId, top_id FROM tree
")

# Count concepts that are in pharma AND physical object only for pharma to avoid doublettes
dbExecute(con, "
  CREATE TEMPORARY TABLE tmp_pharma (PRIMARY KEY (conceptId)) AS
  SELECT DISTINCT conceptId FROM tmp_tree WHERE top_id = 373873005
")
dbExecute(con, "
  CREATE TEMPORARY TABLE tmp_cat (INDEX (conceptId), INDEX (top_id)) AS
  SELECT t.conceptId, t.top_id
  FROM tmp_tree t
  INNER JOIN tmp_c c ON c.id = t.conceptId
  WHERE NOT (t.top_id = 260787004
             AND t.conceptId IN (SELECT conceptId FROM tmp_pharma))
")
# Root concept
dbExecute(con, "
  INSERT INTO tmp_cat SELECT id, 138875005 FROM tmp_c WHERE id = 138875005
")

# Active descriptions per language
dbExecute(con, glue_sql("
  CREATE TEMPORARY TABLE tmp_d (INDEX (conceptId)) AS
  SELECT DISTINCT fd.conceptId, fd.languageCode
  FROM full_description fd
  INNER JOIN (
      SELECT id, MAX(effectiveTime) AS mt
      FROM full_description
      WHERE effectiveTime <= {cutoff_ts} AND languageCode IN ({languages*})
      GROUP BY id
  ) l ON fd.id = l.id AND fd.effectiveTime = l.mt
  WHERE fd.active = 1 AND fd.languageCode IN ({languages*})
", .con = con))

# International concepts and translated concepts per language for the percentage
df_total <- dbGetQuery(con, "
  SELECT top_id, COUNT(DISTINCT conceptId) AS international
  FROM tmp_cat GROUP BY top_id
")
df_transl <- dbGetQuery(con, "
  SELECT ca.top_id, d.languageCode AS language,
         COUNT(DISTINCT ca.conceptId) AS translated
  FROM tmp_cat ca
  INNER JOIN tmp_d d ON d.conceptId = ca.conceptId
  GROUP BY ca.top_id, d.languageCode
")

# Combine all the hierachy-language combinations
df_result <- df_total %>%
  mutate(top_id = as.character(top_id)) %>%
  tidyr::crossing(language = toupper(languages)) %>%
  left_join(df_transl %>% mutate(top_id = as.character(top_id),
                                 language = toupper(language)),
            by = c("top_id", "language")) %>%
  mutate(translated = coalesce(translated, 0L),
         pct = round(100 * translated / international, 1)) %>%
  left_join(top_level, by = "top_id") %>%
  mutate(category = coalesce(category, paste("Unbekannt", top_id)),
         release_date = as.Date(cutoff)) %>%
  select(release_date, category, language, international, translated, pct)

# Overview
df_uebersicht <- df_result %>%
  pivot_wider(names_from = language,
              values_from = c(translated, pct),
              names_glue = "{language}_{.value}") %>%
  arrange(desc(international))

df_uebersicht

# Label of the cutoff date
stand_datum <- as.Date(cutoff)
stand_label <- stand_label_for(as.Date(cutoff))
                     
fmt <- scales::label_number(big.mark = "'")
total_intl <- as.numeric(dbGetQuery(con, "SELECT COUNT(*) AS n FROM tmp_c")$n)

# Data for the plot
df_heat <- df_result %>%
  mutate(
    language = factor(language, levels = toupper(languages)),
    category = factor(category,
                      levels = rev(sort(unique(category)))),
label = paste0(format(pct, nsmall = 1, decimal.mark = tr("decimal")), " %"),
    text_col = ifelse(pct >= 50, "white", "grey20")
  )

plot_heatmap <- ggplot(df_heat, aes(x = language, y = category, fill = pct)) +
  geom_tile(color = "white", linewidth = 0.8) +
  geom_text(aes(label = label, color = text_col), fontface = "bold", size = 3.6) +
  scale_color_identity() +
scale_fill_gradient(low = "#E8F4EE", high = "#259462", limits = c(0, 100),
                    name = tr("heat_legend")) +
labs(title = tr("heat_title"),
     caption = tr("heat_caption", fmt(total_intl), stand_label)) +
  theme_minimal() +
  theme(
    plot.title = element_text(hjust = 0.5, face = "bold"),
    plot.caption = element_text(size = 8, color = "grey40"),
    axis.title = element_blank(),
    axis.text.x = element_text(face = "bold", size = 11),
    axis.text.y = element_text(size = 10),
    panel.grid = element_blank(),
    legend.position = "right",
    plot.background = element_rect(fill = "white", color = NA),
    plot.margin = margin(10, 15, 10, 15)
  )

plot_heatmap

df_log <- df_result %>%
  mutate(cell = sprintf("%s (%5.1f%%)",
                        format(translated, big.mark = "'", trim = TRUE),
                        pct)) %>%
  select(category, international, language, cell) %>%
  pivot_wider(names_from = language, values_from = cell) %>%
  arrange(desc(international)) %>%
  mutate(international = format(international, big.mark = "'", trim = TRUE))

cat("\n===== Resultat pro Hierarchie (Stand ", cutoff, ") =====\n", sep = "")
print(as.data.frame(df_log), row.names = FALSE, right = FALSE)

# Sum over all hierarchies
df_sum <- df_result %>%
  group_by(language) %>%
  summarise(translated = sum(translated), .groups = "drop")
cat("\nSumme über alle Hierarchien (Konzepte mit Mehrfachzuordnung zählen mehrfach):\n")
cat("  international:", format(sum(df_total$international), big.mark = "'"), "\n")
for (i in seq_len(nrow(df_sum)))
  cat("  ", df_sum$language[i], ":", format(df_sum$translated[i], big.mark = "'"), "\n")


ggsave(file.path(outputDir, "translations_pro_hierarchy.png"), plot_heatmap,
       width = 9, height = 7, dpi = 300, bg = "white")
dbDisconnect(con)

