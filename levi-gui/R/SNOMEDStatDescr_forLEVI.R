# R Script to count all descriptions per language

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

cutoff <- paste(cutoff_day, "00:00:00")
dir.create(output_dir, showWarnings = FALSE, recursive = TRUE)

con <- dbConnect(RMariaDB::MariaDB(), host = db_host, port = db_port,
                 user = db_user, password = db_pass, dbname = db_name)
                 
                 df_diag <- dbGetQuery(con, glue_sql("
  SELECT languageCode AS language,
         COUNT(*)                                                  AS zeilen_alle,
         COUNT(CASE WHEN effectiveTime <= {cutoff} THEN 1 END)     AS zeilen_bis_stichtag,
         COUNT(CASE WHEN effectiveTime >  {cutoff} THEN 1 END)     AS zeilen_nach_stichtag,
         COUNT(CASE WHEN DATE(effectiveTime) = DATE({cutoff}) THEN 1 END) AS zeilen_im_release,
         COUNT(DISTINCT id)                                        AS ids_alle,
         COUNT(DISTINCT CONCAT(id, '|', effectiveTime))            AS id_zeit_paare,
         MAX(effectiveTime)                                        AS neueste_version
  FROM full_description
  WHERE languageCode IN ({languages*})
  GROUP BY languageCode
", .con = con))
print(df_diag, row.names = FALSE)

df_module <- dbGetQuery(con, glue_sql("
  SELECT languageCode AS language, moduleId, COUNT(*) AS zeilen
  FROM full_description
  WHERE effectiveTime <= {cutoff} AND languageCode IN ({languages*})
  GROUP BY languageCode, moduleId
  ORDER BY languageCode, zeilen DESC
", .con = con))
print(df_module, row.names = FALSE)
            

# Get all active descriptions
sql_allDescriptions <- glue_sql("
  SELECT d.languageCode AS language,
         COUNT(*) AS count_descriptions
  FROM full_description d
  WHERE d.effectiveTime <= {cutoff}
    AND d.languageCode IN ({languages*})
  GROUP BY d.languageCode
  ORDER BY count_descriptions DESC
", .con = con)

df_allDescriptions <- dbGetQuery(con, sql_allDescriptions)
dbDisconnect(con)

stand_label <- stand_label_for(as.Date(cutoff_day))
fmt <- scales::label_number(big.mark = "'")

df_allDescriptions <- df_allDescriptions %>%
  mutate(language = factor(toupper(language), levels = toupper(languages)),
         count_descriptions = as.numeric(count_descriptions))

cat("\n===== Anzahl Beschreibungen pro Sprache (Stand ", cutoff_day, ") =====\n", sep = "")
print(as.data.frame(df_allDescriptions), row.names = FALSE)

palette_language <- setNames(rep("#257394", length(languages)), toupper(languages))

plot_allDescriptions <- ggplot(df_allDescriptions,
                               aes(x = language, y = count_descriptions, fill = language)) +
  geom_col(width = 0.65) +
  geom_text(aes(label = fmt(count_descriptions)), vjust = -0.5, fontface = "bold") +
  scale_fill_manual(values = palette_language) +
  scale_y_continuous(expand = expansion(mult = c(0, 0.1))) +
  labs(title = tr("desc_title"),
       caption = tr("desc_all_caption", stand_label)) +
  theme_minimal() +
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
  

ggsave(file.path(output_dir, "descriptions_pro_sprache_all.png"),
       plot_allDescriptions, width = 8, height = 5, dpi = 150)