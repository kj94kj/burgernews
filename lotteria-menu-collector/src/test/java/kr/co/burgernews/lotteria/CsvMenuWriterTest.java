package kr.co.burgernews.lotteria;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertTrue;

import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.List;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.io.TempDir;

class CsvMenuWriterTest {
    @TempDir
    Path tempDir;

    @Test
    void writesConsistentColumnsAndEscapesCommaInPrice() throws Exception {
        Path file = tempDir.resolve("nested/menu.csv");
        new CsvMenuWriter().write(file, List.of(
                new MenuItem("REP_1", "버거", "7,900원", "https://example.test/a.png", true)));
        String csv = Files.readString(file, StandardCharsets.UTF_8);
        assertEquals("menuCd,menuNm,price,menuImgPath,newTag,description,imageUrl", csv.lines().findFirst().orElseThrow());
        assertTrue(csv.contains(",Y,,https://example.test/a.png"));
        assertTrue(csv.contains("REP_1,버거,\"7,900원\",https://example.test/a.png,Y"));
        assertEquals(2, csv.lines().count());
    }
}
