# Translation file for the statistics
stat_lang<- Sys.getenv("STAT_LANG", "de")
if (!stat_lang%in% c("de", "fr", "it", "en")) stat_lang<- "en"

# Month translations in german, englisch, french and italian
.months <- list(
  de = c("Januar","Februar","März","April","Mai","Juni","Juli","August","September","Oktober","November","Dezember"),
  en = c("January","February","March","April","May","June","July","August","September","October","November","December"),
  fr = c("janvier","février","mars","avril","mai","juin","juillet","août","septembre","octobre","novembre","décembre"),
  it = c("gennaio","febbraio","marzo","aprile","maggio","giugno","luglio","agosto","settembre","ottobre","novembre","dicembre")
)

# German translations
.tr <- list(
  de = list(
    count_title      = "Anzahl übersetzte Konzepte pro Sprache",
    count_caption    = "Es werden nur aktive übersetzte Konzepte gezählt | Stand %s",
    pct_title        = "Anzahl übersetzte Konzepte pro Sprache",
    pct_caption      = "Basis: Aktive internationale SNOMED CT Konzepte (n = %s) | Stand %s",
    heat_title       = "Übersetzungsgrad pro Hierarchie und Sprache",
    heat_caption     = "Übersetzungsgrad pro Hierarchie und Sprache, wobei ein aktives SNOMED Konzept mindestens eine Übersetzung in der jeweiligen Sprache haben muss. Basis: (n = %s) | Stand %s",
    heat_legend      = "Übersetzt (%)",
    desc_title       = "Anzahl Übersetzungen pro Sprache",
    desc_all_caption = "Stand %s",
    timeline_title   = "Verlauf Anzahl Übersetzungen pro Sprache",
	timeline_caption = "Gesamtanzahl Übersetzungen (aktive und inaktive) | Stand %s",
	timeline_concepts_title   = "Verlauf Anzahl übersetzte Konzepte pro Sprache",
	timeline_concepts_caption = "Aktive Konzepte mit mindestens einer aktiven Übersetzung in der jeweiligen Sprache | Stand %s",
    decimal          = ","
  ),
  en = list(
    count_title      = "Number of translated concepts per language",
    count_caption    = "Only active translated concepts are counted | As of %s",
    pct_title        = "Number of translated concepts per language",
    pct_caption      = "Basis: Active international SNOMED CT concepts (n = %s) | As of %s",
    heat_title       = "Translation coverage by hierarchy and language",
    heat_caption     = "Translation coverage per hierarchy and language, where an active SNOMED concept must have at least one translation in the respective language. Basis: (n = %s) | As of %s",
    heat_legend      = "Translated (%)",
    desc_title       = "Number of translations per language",
    desc_all_caption = "s of %s",
    timeline_title   = "Development of translations per language",
	timeline_caption = "Total number of translations (active and inactive) | As of %s",
	timeline_concepts_title   = "Development of translated concepts per language",
	timeline_concepts_caption = "Active concepts with at least one active translation in the respective language | As of %s",
    decimal          = "."
  ),
  # French translations
  fr = list(
    count_title      = "Nombre de concepts traduits par langue",
    count_caption    = "Seuls les concepts actifs traduits sont comptés | État : %s",
    pct_title        = "Nombre de concepts traduits par langue",
    pct_caption      = "Base : Concepts SNOMED CT internationaux actifs (n = %s) | État : %s",
    heat_title       = "Degré de traduction par hiérarchie et par langue",
    heat_caption     = "Taux de traduction par hiérarchie et par langue, sachant qu'un concept SNOMED actif doit comporter au moins une traduction dans la langue concernée. Base : (n = %s) | État : %s",
    heat_legend      = "Traduit (%)",
    desc_title       = "Nombre de traductions par langue",
    desc_all_caption = "État : %s",
    timeline_title   = "Évolution du nombre de traductions par langue",
	timeline_caption = "Nombre total de traductions (actives et inactives) | État : %s",
	timeline_concepts_title   = "Évolution du nombre de concepts traduits par langue",
	timeline_concepts_caption = "Concepts actifs comportant au moins une traduction active dans la langue concernée | État : %s",
    decimal          = ","
  ),
  # Italian translations
  it = list(
    count_title      = "Numero di concetti tradotti per lingua",
    count_caption    = "Vengono conteggiati solo i concetti attivi tradotti | Stato: %s",
    pct_title        = "Numero di concetti tradotti per lingua",
    pct_caption      = "Base: Concetti SNOMED CT internazionali attivi (n = %s) | Stato: %s",
    heat_title       = "Grado di traduzione per gerarchia e lingua",
    heat_caption     = "Grado di traduzione per gerarchia e lingua; un concetto SNOMED attivo deve avere almeno una traduzione nella rispettiva lingua. Base: (n = %s) | Stato: %s",
    heat_legend      = "Tradotto (%)",
    desc_title       = "Numero di traduzioni per lingua",
    desc_all_caption = "Stato: %s",
    timeline_title   = "Andamento del numero di traduzioni per lingua",
	timeline_caption = "Numero totale di traduzioni (attive e inattive) | Stato: %s",
	timeline_concepts_title   = "Andamento del numero di concetti tradotti per lingua",
	timeline_concepts_caption = "Concetti attivi con almeno una traduzione attiva nella rispettiva lingua | Stato: %s",
    decimal          = ","
  )
)

# Get text, fallback english
tr <- function(key, ...) {
  txt <- .tr[[stat_lang]][[key]]
  if (is.null(txt)) txt <- .tr[["en"]][[key]]
  if (length(list(...)) > 0) sprintf(txt, ...) else txt
}

stand_label_for <- function(date) {
  paste(.months[[stat_lang]][as.integer(format(date, "%m"))], format(date, "%Y"))
}