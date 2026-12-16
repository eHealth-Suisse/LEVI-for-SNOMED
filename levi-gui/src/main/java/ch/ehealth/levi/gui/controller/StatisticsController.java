package ch.ehealth.levi.gui.controller;

import ch.ehealth.levi.gui.model.AppConfig;
import ch.ehealth.levi.gui.service.ConfigService;
import ch.ehealth.levi.gui.util.DialogUtil;
import ch.ehealth.levi.gui.util.I18nUtil;
import javafx.concurrent.Task;
import javafx.fxml.FXML;
import javafx.scene.control.*;
import javafx.scene.image.Image;
import javafx.scene.image.ImageView;
import javafx.scene.layout.HBox;
import javafx.stage.FileChooser;
import javafx.stage.Stage;
import javafx.util.StringConverter;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;

import java.io.File;
import java.io.IOException;
import java.nio.file.Files;
import java.nio.file.StandardCopyOption;
import java.sql.Connection;
import java.sql.DriverManager;
import java.sql.ResultSet;
import java.sql.Statement;
import java.time.LocalDate;
import java.time.format.DateTimeFormatter;
import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.List;

public class StatisticsController {

    private static final Logger logger = LoggerFactory.getLogger(StatisticsController.class);

    private static final String RSCRIPT_EXECUTABLE = "Rscript";
    private static final DateTimeFormatter RELEASE_FMT = DateTimeFormatter.ofPattern("dd.MM.yyyy");

    private static File scriptFile(String relativePath) {
        return new File(System.getProperty("user.dir"), relativePath);
    }

    private record Plot(String labelKey, String fileName) {}

    private static final class StatisticsType {
        final String id;          
        final String nameKey;       
        final String scriptPath;
        final List<Plot> plots;
        final boolean parameterized;

        StatisticsType(String id, String nameKey, String scriptRelativePath,
                       List<Plot> plots, boolean parameterized) {
            this.id = id;
            this.nameKey = nameKey;
            this.scriptPath = scriptFile(scriptRelativePath).getAbsolutePath();
            this.plots = plots;
            this.parameterized = parameterized;
        }
    }

    private static final List<StatisticsType> STATISTICS_TYPES = List.of(
        new StatisticsType("concepts", "statistics.type.concepts",
            "R/SNOMEDStatConcepts_forLEVI.R",
            List.of(new Plot("statistics.plot.count", "concepts_onlyActive.png"),
                    new Plot("statistics.plot.percentage", "concepts_percentage.png")),
            true),
        new StatisticsType("descriptions", "statistics.type.descriptions",
        	    "R/SNOMEDStatDescr_forLEVI.R",
        	    List.of(new Plot("statistics.plot.allDescriptions", "descriptions_pro_sprache_all.png")),
        	    true),
        new StatisticsType("hierarchy", "statistics.type.hierarchy",
            "R/SNOMEDStatConceptsPerHierarchy_forLEVI.R",
            List.of(new Plot("statistics.plot.perHierarchy", "translations_pro_hierarchy.png")),
            true),
        new StatisticsType("descriptionsTimeline", "statistics.type.descriptionsTimeline",
        	    "R/SNOMEDStatDescrTimeline_forLEVI.R",
        	    List.of(new Plot("statistics.plot.timeline", "descriptions_timeline.png")),
        	    true),
        new StatisticsType("conceptsTimeline", "statistics.type.conceptsTimeline",
        	    "R/SNOMEDStatConceptsTimeline_forLEVI.R",
        	    List.of(new Plot("statistics.plot.timeline", "concepts_timeline.png")),
        	    true)
    );

    // ---------- FXML ----------

    @FXML private ComboBox<String> statisticsDbListComboBox;
    @FXML private Button statisticsDbListButton;
    @FXML private Button statisticsDbTestButton;
    @FXML private ComboBox<StatisticsType> statisticsTypeComboBox;
    @FXML private ComboBox<Plot> statisticsPlotComboBox;
    @FXML private HBox statisticsParamBox;
    @FXML private ComboBox<LocalDate> statisticsReleaseComboBox;
    @FXML private CheckBox statisticsLangDe;
    @FXML private CheckBox statisticsLangFr;
    @FXML private CheckBox statisticsLangIt;
    @FXML private Button createStatisticsButton;
    @FXML private Button exportStatisticsButton;
    @FXML private ProgressIndicator statisticsProgressIndicator;
    @FXML private Label statisticsStatusLabel;
    @FXML private ImageView statisticsImageView;


    private Stage stage;
    private ConfigService configService;
    private Runnable syncConfigFromUi;  
    private Runnable onDbList;           
    private Runnable onDbTest;          

    public void init(ConfigService configService, Runnable syncConfigFromUi,
                     Runnable onDbList, Runnable onDbTest) {
        this.configService = configService;
        this.syncConfigFromUi = syncConfigFromUi;
        this.onDbList = onDbList;
        this.onDbTest = onDbTest;
    }

    public void setStage(Stage stage) {
        this.stage = stage;
    }

    public void bindDatabaseSelection(ComboBox<String> mainDbCombo) {
        statisticsDbListComboBox.setItems(mainDbCombo.getItems());

        statisticsDbListComboBox.valueProperty().addListener((obs, oldValue, newValue) -> {
            if (newValue != null && !newValue.isBlank()) {
                logger.info("Database changed to: {}", newValue);
                loadReleaseDates(newValue);
            } else {
                statisticsReleaseComboBox.getItems().clear();
                statisticsReleaseComboBox.setValue(null);
            }
        });

        statisticsDbListComboBox.valueProperty().bindBidirectional(mainDbCombo.valueProperty());
        statisticsDbListComboBox.getEditor().textProperty()
                .bindBidirectional(mainDbCombo.getEditor().textProperty());
    }

    @FXML
    private void initialize() {
        setupReleaseComboBox();

        statisticsTypeComboBox.setConverter(new StringConverter<>() {
            @Override public String toString(StatisticsType t) {
                return t == null ? "" : I18nUtil.get(t.nameKey);
            }
            @Override public StatisticsType fromString(String s) { return null; }
        });

        statisticsPlotComboBox.setConverter(new StringConverter<>() {
            @Override public String toString(Plot p) {
                return p == null ? "" : I18nUtil.get(p.labelKey());
            }
            @Override public Plot fromString(String s) { return null; }
        });

        statisticsTypeComboBox.getItems().setAll(STATISTICS_TYPES);
        statisticsTypeComboBox.valueProperty().addListener((o, a, b) -> onTypeChanged());
        statisticsPlotComboBox.valueProperty().addListener((o, a, b) -> showSelectedPlot());
        statisticsTypeComboBox.getSelectionModel().selectFirst();
    }

    private void onTypeChanged() {
        statisticsPlotComboBox.getItems().clear();
        statisticsPlotComboBox.setDisable(true);
        exportStatisticsButton.setDisable(true);
        statisticsImageView.setImage(null);
        updateParamBoxState();
    }

    private void setupReleaseComboBox() {
        statisticsReleaseComboBox.setConverter(new StringConverter<>() {
            @Override public String toString(LocalDate d) {
                return d == null ? "" : d.format(RELEASE_FMT);
            }
            @Override public LocalDate fromString(String s) {
                return (s == null || s.isBlank()) ? null : LocalDate.parse(s, RELEASE_FMT);
            }
        });
    }

    private StatisticsType getSelectedStatisticsType() {
        return statisticsTypeComboBox.getValue();
    }

    private String getStatisticsOutputDir() {
        return configService.getCurrentConfig().getPaths().getOutputDirectory()
                + File.separator + "statistics"
                + File.separator + getSelectedStatisticsType().id;
    }

    private List<String> getSelectedLanguages() {
        List<String> langs = new ArrayList<>();
        for (CheckBox cb : List.of(statisticsLangDe, statisticsLangFr, statisticsLangIt)) {
            if (cb.isSelected()) langs.add(cb.getText().toLowerCase());
        }
        return langs;
    }

    private void updateParamBoxState() {
        StatisticsType type = getSelectedStatisticsType();
        statisticsParamBox.setDisable(type == null || !type.parameterized);
    }

    @FXML private void onDbList() { if (onDbList != null) onDbList.run(); }
    @FXML private void onDbTest() { if (onDbTest != null) onDbTest.run(); }

    @FXML
    private void createStatistics() {
        syncConfigFromUi.run();
        AppConfig.DatabaseConfig db = configService.getCurrentConfig().getDatabase();

        StatisticsType type = getSelectedStatisticsType();
        if (type == null) return;
        String outputDir = getStatisticsOutputDir();

        final String cutoff;
        final String languagesArg;
        if (type.parameterized) {
            LocalDate date = statisticsReleaseComboBox.getValue();
            List<String> langs = getSelectedLanguages();
            if (date == null) {
                DialogUtil.showError(I18nUtil.get("error.title"), I18nUtil.get("statistics.error.nodate"));
                return;
            }
            if (langs.isEmpty()) {
                DialogUtil.showError(I18nUtil.get("error.title"), I18nUtil.get("statistics.error.nolanguage"));
                return;
            }
            cutoff = date.toString();                
            languagesArg = String.join(",", langs);  
        } else {
            cutoff = null;
            languagesArg = null;
        }

        createStatisticsButton.setDisable(true);
        exportStatisticsButton.setDisable(true);
        statisticsTypeComboBox.setDisable(true);
        statisticsPlotComboBox.setDisable(true);
        statisticsParamBox.setDisable(true);
        statisticsProgressIndicator.setVisible(true);
        statisticsStatusLabel.setText(I18nUtil.get("statistics.status.running"));

        Task<Boolean> task = new Task<>() {
            @Override
            protected Boolean call() throws Exception {
                List<String> cmd = new ArrayList<>();
                cmd.add(RSCRIPT_EXECUTABLE);
                cmd.add(type.scriptPath);
                cmd.add("127.0.0.1");
                cmd.add(String.valueOf(db.getDbPort()));
                cmd.add(db.getUsername() != null ? db.getUsername() : "");
                cmd.add(db.getPassword() != null ? db.getPassword() : "");
                cmd.add(db.getDbName());
                cmd.add(outputDir);
                if (type.parameterized) {
                    cmd.add(cutoff);
                    cmd.add(languagesArg);
                }

                ProcessBuilder pb = new ProcessBuilder(cmd);
                pb.environment().put("STAT_LANG", I18nUtil.getCurrentLocale().getLanguage());
                pb.redirectErrorStream(true);
                Process process = pb.start();

                try (var reader = new java.io.BufferedReader(
                        new java.io.InputStreamReader(process.getInputStream()))) {
                    String line;
                    while ((line = reader.readLine()) != null) {
                        System.out.println("[R] " + line);
                    }
                }
                return process.waitFor() == 0;
            }
        };

        task.setOnSucceeded(e -> {
            createStatisticsButton.setDisable(false);
            statisticsTypeComboBox.setDisable(false);
            statisticsProgressIndicator.setVisible(false);
            updateParamBoxState();

            boolean anyFileFound = type.plots.stream()
                    .anyMatch(p -> new File(outputDir, p.fileName()).exists());

            if (task.getValue() && anyFileFound) {
                statisticsPlotComboBox.getItems().setAll(type.plots);
                statisticsPlotComboBox.setDisable(false);
                statisticsPlotComboBox.getSelectionModel().selectFirst();
                showSelectedPlot();
                exportStatisticsButton.setDisable(false);
                statisticsStatusLabel.setText(I18nUtil.get("statistics.status.done"));
            } else {
                statisticsStatusLabel.setText(I18nUtil.get("statistics.status.error"));
                DialogUtil.showError(I18nUtil.get("error.title"), I18nUtil.get("statistics.status.error"));
            }
        });

        task.setOnFailed(e -> {
            createStatisticsButton.setDisable(false);
            statisticsTypeComboBox.setDisable(false);
            statisticsProgressIndicator.setVisible(false);
            updateParamBoxState();
            statisticsStatusLabel.setText(I18nUtil.get("statistics.status.error"));
            Throwable ex = task.getException();
            DialogUtil.showError(I18nUtil.get("error.title"), ex != null ? ex.getMessage() : "unknown error");
        });

        Thread thread = new Thread(task);
        thread.setDaemon(true);
        thread.start();
    }

    private void showSelectedPlot() {
        StatisticsType type = getSelectedStatisticsType();
        Plot selected = statisticsPlotComboBox.getValue();
        if (type == null || selected == null) return;

        File imageFile = new File(getStatisticsOutputDir(), selected.fileName());
        if (imageFile.exists()) {
            statisticsImageView.setImage(new Image(imageFile.toURI().toString(), false));
        }
    }

    @FXML
    private void exportStatistics() {
        StatisticsType type = getSelectedStatisticsType();
        Plot selected = statisticsPlotComboBox.getValue();
        if (type == null || selected == null) return;
        File sourceFile = new File(getStatisticsOutputDir(), selected.fileName());

        FileChooser fileChooser = new FileChooser();
        fileChooser.setTitle(I18nUtil.get("statistics.button.export"));
        fileChooser.setInitialFileName(sourceFile.getName());
        fileChooser.getExtensionFilters().add(new FileChooser.ExtensionFilter("PNG", "*.png"));

        File target = fileChooser.showSaveDialog(stage);
        if (target != null) {
            if (!target.getName().toLowerCase().endsWith(".png")) {
                target = new File(target.getParentFile(), target.getName() + ".png");
            }
            try {
                Files.copy(sourceFile.toPath(), target.toPath(), StandardCopyOption.REPLACE_EXISTING);
                statisticsStatusLabel.setText(target.getAbsolutePath());
            } catch (IOException ex) {
                DialogUtil.showError(I18nUtil.get("error.title"), ex.getMessage());
            }
        }
    }

    private void loadReleaseDates(String dbName) {
        syncConfigFromUi.run();
        AppConfig.DatabaseConfig db = configService.getCurrentConfig().getDatabase();
        db.setDbName(dbName);

        Task<List<LocalDate>> task = new Task<>() {
            @Override
            protected List<LocalDate> call() throws Exception {
                String url = "jdbc:mysql://127.0.0.1:" + db.getDbPort() + "/" + dbName;
                String sql = """
                        SELECT DISTINCT DATE(effectiveTime) AS releaseDate
                        FROM full_description
                        WHERE effectiveTime IS NOT NULL
                          AND languageCode IN ('de', 'fr', 'it')
                        ORDER BY releaseDate DESC
                        """;

                List<LocalDate> result = new ArrayList<>();
                try (Connection con = DriverManager.getConnection(url,
                            db.getUsername() != null ? db.getUsername() : "",
                            db.getPassword() != null ? db.getPassword() : "");
                     Statement st = con.createStatement();
                     ResultSet rs = st.executeQuery(sql)) {
                    while (rs.next()) {
                        java.sql.Date date = rs.getDate("releaseDate");
                        if (date != null) result.add(date.toLocalDate());
                    }
                }
                logger.info("Release dates found: {}", result.size());
                return result;
            }
        };

        task.setOnSucceeded(e -> {
            List<LocalDate> dates = task.getValue();
            statisticsReleaseComboBox.getItems().setAll(dates);
            statisticsReleaseComboBox.setValue(dates.isEmpty() ? null : dates.get(0));
        });

        task.setOnFailed(e -> {
            statisticsReleaseComboBox.getItems().clear();
            statisticsReleaseComboBox.setValue(null);
            Throwable ex = task.getException();
            logger.error("Could not load release dates", ex);
            DialogUtil.showError(I18nUtil.get("error.title"), ex != null ? ex.getMessage() : "unknown error");
        });

        Thread thread = new Thread(task);
        thread.setDaemon(true);
        thread.start();
    }
}