package kr.co.burgernews.burgerking;

import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.io.TempDir;

import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.time.LocalDate;
import java.util.List;

import static org.junit.jupiter.api.Assertions.assertTrue;
import static org.junit.jupiter.api.Assertions.assertEquals;

class CsvMenuWriterTest {
    @TempDir
    Path tempDir;

    @Test
    void writesUtf8CsvAndEscapesCommaAndQuote() throws Exception {
        Path output = tempDir.resolve("menus.csv");
        MenuItem menu = new MenuItem(
                "A001", "와퍼, \"특선\"", "https://img/2026/11/01/a.png",
                LocalDate.of(2026, 11, 1), MenuClassification.NEW, true);

        new CsvMenuWriter().write(output, List.of(menu));

        String csv = Files.readString(output, StandardCharsets.UTF_8);
        assertTrue(csv.startsWith("menuCd,menuNm,menuImgPath,imageDate,classification,newTag"));
        assertTrue(csv.contains("\"와퍼, \"\"특선\"\"\""));
        assertTrue(csv.contains("신메뉴,Y"));
        assertTrue(csv.lines().findFirst().orElseThrow().endsWith(",menuKey,description,imageUrl"));
        assertTrue(csv.contains(",,https://img/2026/11/01/a.png"));
    }

    @Test
    void keepsAllOriginalNamesAndCodesInSeparateRawCsv() throws Exception {
        Path output = tempDir.resolve("menus.csv");
        Path rawOutput = CsvMenuWriter.rawOutputPath(output);
        List<RawMenuItem> raw = List.of(
                new RawMenuItem("1", "한정 후추 버거", "https://img/single.png", false),
                new RawMenuItem("2", "한정후추버거 세트", "https://img/set.png", true));
        new CsvMenuWriter().writeRaw(rawOutput, raw);
        List<String> lines = Files.readAllLines(rawOutput, StandardCharsets.UTF_8);
        assertEquals(3, lines.size());
        assertTrue(lines.get(1).contains("1,한정 후추 버거,"));
        assertTrue(lines.get(2).contains("2,한정후추버거 세트,"));
    }

    @Test
    void neverPersistsLargeVariantsInEitherCsv() throws Exception {
        Path output = tempDir.resolve("filtered.csv");
        CsvMenuWriter writer = new CsvMenuWriter();
        writer.write(output, List.of(
                new MenuItem("1", "음료(R)", "", null, MenuClassification.UNKNOWN_DATE, false),
                new MenuItem("2", "음료 (L)", "", null, MenuClassification.UNKNOWN_DATE, false)));
        writer.writeRaw(CsvMenuWriter.rawOutputPath(output), List.of(
                new RawMenuItem("1", "음료(R)", "", false),
                new RawMenuItem("2", "음료 ( L ) 세트", "", false)));
        assertEquals(2, Files.readAllLines(output, StandardCharsets.UTF_8).size());
        assertEquals(2, Files.readAllLines(CsvMenuWriter.rawOutputPath(output), StandardCharsets.UTF_8).size());
    }
}
