package kr.co.burgernews.burgerking;

import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.io.TempDir;

import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.time.LocalDate;
import java.util.List;

import static org.junit.jupiter.api.Assertions.assertTrue;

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
    }
}
