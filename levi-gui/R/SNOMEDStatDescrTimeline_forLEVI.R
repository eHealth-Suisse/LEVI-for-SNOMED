# R Script to create a timeline for all descriptions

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

cutoff <- paste(cutoff_day, "00:00:00")
dir.create(output_dir, showWarnings = FALSE, recursive = TRUE)

con <- dbConnect(RMariaDB::MariaDB(), host = db_host, port = db_port,
                 user = db_user, password = db_pass, dbname = db_name)

sql_timeline <- glue_sql("
  SELECT DATE(d.effectiveTime) AS release_date,
         d.languageCode        AS language,
         COUNT(*)              AS n
  FROM full_description d
  WHERE d.effectiveTime <= {cutoff}
    AND d.languageCode IN ({languages*})
  GROUP BY DATE(d.effectiveTime), d.languageCode
", .con = con)

df_raw <- dbGetQuery(con, sql_timeline)
dbDisconnect(con)

stand_label <- stand_label_for(as.Date(cutoff_day))
fmt <- scales::label_number(big.mark = "'")

df_timeline <- df_raw %>%
  mutate(release_date = as.Date(release_date),
         language     = toupper(language),
         n            = as.numeric(n)) %>%
  complete(language, release_date, fill = list(n = 0)) %>%
  arrange(language, release_date) %>%
  group_by(language) %>%
  mutate(total = cumsum(n)) %>%
  ungroup() %>%
  mutate(language = factor(language, levels = toupper(languages)))

cat("\n===== Verlauf Anzahl Beschreibungen (", min(df_timeline$release_date),
    " bis ", max(df_timeline$release_date), ") =====\n", sep = "")
print(as.data.frame(df_timeline %>% select(release_date, language, n, total)),
      row.names = FALSE)

palette_language <- setNames(c("#257394", "#259462", "#E08A1E", "#7B5EA7")[seq_along(languages)],
                             toupper(languages))

last_date <- max(df_timeline$release_date)
df_labels <- df_timeline %>%
  filter(total > 0) %>%
  mutate(label    = fmt(total),
         fontface = ifelse(release_date == last_date, "bold", "plain"))

plot_timeline <- ggplot(df_timeline, aes(x = release_date, y = total,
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
  labs(title = tr("timeline_title"),
       caption = tr("timeline_caption", stand_label),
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

ggsave(file.path(output_dir, "descriptions_timeline.png"),
       plot_timeline, width = 9, height = 5.5, dpi = 150, bg = "white")