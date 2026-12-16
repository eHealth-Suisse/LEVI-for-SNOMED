# R Script to create a timeline of all translated concepts

suppressPackageStartupMessages({
  library(DBI); library(RMariaDB); library(glue)
  library(dplyr); library(tidyr); library(ggplot2); library(scales)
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
cutoff_day <- args[7]                          # obere Grenze des Verlaufs
languages  <- strsplit(args[8], ",")[[1]]

stopifnot(!is.na(as.Date(cutoff_day)),
          all(grepl("^[a-z]{2,3}$", languages)))

cutoff <- paste(cutoff_day, "00:00:00")
dir.create(output_dir, showWarnings = FALSE, recursive = TRUE)

con <- dbConnect(RMariaDB::MariaDB(), host = db_host, port = db_port,
                 user = db_user, password = db_pass, dbname = db_name)

# Release dates
sql_dates <- glue_sql("
  SELECT DISTINCT DATE(effectiveTime) AS release_date
  FROM full_description
  WHERE effectiveTime IS NOT NULL
    AND effectiveTime <= {cutoff}
    AND languageCode IN ({languages*})
  ORDER BY release_date
", .con = con)
release_dates <- as.Date(dbGetQuery(con, sql_dates)$release_date)
cat("Release-Daten im Verlauf:", length(release_dates), "\n")

# Get translated concepts
count_translated <- function(day) {
  cutoff_d <- paste(day, "00:00:00")
  sql <- glue_sql("
    WITH cur_c AS (
        SELECT fc.id
        FROM full_concept fc
        INNER JOIN (
            SELECT id, MAX(effectiveTime) AS max_time
            FROM full_concept
            WHERE effectiveTime <= {cutoff_d}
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
            WHERE effectiveTime <= {cutoff_d}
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
  res <- dbGetQuery(con, sql)
  if (nrow(res) == 0) return(NULL)
  res$release_date <- day
  res
}

df_raw <- bind_rows(lapply(release_dates, function(d) {
  cat("  berechne", format(d), "...\n")
  count_translated(d)
}))
dbDisconnect(con)

# Cutoff date
stand_label <- stand_label_for(as.Date(cutoff_day))
fmt <- scales::label_number(big.mark = "'")

df_timeline <- df_raw %>%
  mutate(language            = toupper(language),
         translated_concepts = as.numeric(translated_concepts)) %>%
  complete(language, release_date, fill = list(translated_concepts = 0)) %>%
  arrange(language, release_date) %>%
  mutate(language = factor(language, levels = toupper(languages)))

# Control output to console
cat("\n===== Verlauf übersetzte Konzepte (", min(df_timeline$release_date),
    " bis ", max(df_timeline$release_date), ") =====\n", sep = "")
print(as.data.frame(df_timeline %>% select(release_date, language, translated_concepts)),
      row.names = FALSE)

palette_language <- setNames(c("#259462", "#257394", "#E08A1E", "#7B5EA7")[seq_along(languages)],
                             toupper(languages))

# Plot
last_date <- max(df_timeline$release_date)
df_labels <- df_timeline %>%
  filter(translated_concepts > 0) %>%
  mutate(label    = fmt(translated_concepts),
         fontface = ifelse(release_date == last_date, "bold", "plain"))

plot_timeline <- ggplot(df_timeline, aes(x = release_date, y = translated_concepts,
                                         color = language, group = language)) +
  geom_line(linewidth = 1) +
  geom_point(size = 2) +
  geom_text(data = df_labels, aes(label = label, fontface = fontface),
            vjust = -1, size = 3, show.legend = FALSE, check_overlap = TRUE) +
  scale_color_manual(values = palette_language) +
  scale_x_date(breaks = sort(unique(df_timeline$release_date)),
               date_labels = "%d.%m.%Y",
               expand = expansion(mult = c(0.05, 0.05)),
               guide = guide_axis(angle = 45)) +
  scale_y_continuous(labels = fmt, limits = c(0, NA),
                     expand = expansion(mult = c(0, 0.12))) +
  labs(title = tr("timeline_concepts_title"),
       caption = tr("timeline_concepts_caption", stand_label),
       color = NULL) +
  theme_minimal() +
  theme(
    plot.title = element_text(hjust = 0.5, face = "bold"),
    plot.caption = element_text(size = 8, color = "grey40"),
    axis.title = element_blank(),
    legend.position = "top",
    panel.grid.minor = element_blank(),
    plot.background = element_rect(fill = "white", color = NA),
    plot.margin = margin(10, 15, 10, 15)
  )

ggsave(file.path(output_dir, "concepts_timeline.png"),
       plot_timeline, width = 11, height = 6, dpi = 150, bg = "white")