package kr.co.burgernews.mcdonalds;

import kr.co.burgernews.mcdonalds.model.MenuItem;
import kr.co.burgernews.mcdonalds.model.MenuType;
import org.junit.jupiter.api.Test;

import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.List;
import java.util.Optional;

import static org.junit.jupiter.api.Assertions.assertEquals;

class CsvMenuWriterTest {
    @Test
    void writesRequestedThreeColumnsAndEscapesCsv() throws Exception {
        Path output = Path.of("target", "test-output", "menu.csv");
        MenuItem item = new MenuItem("1", "원본", "쉼표, 버거", "start", "end",
                Optional.empty(), Optional.empty(), MenuType.UNKNOWN);

        new CsvMenuWriter().write(output, List.of(item));

        List<String> lines = Files.readAllLines(output, StandardCharsets.UTF_8);
        assertEquals("\uFEFF메뉴 이름,openTimeStart,openTimeEnd,description,imageUrl", lines.get(0));
        assertEquals("\"쉼표, 버거\",start,end,,", lines.get(1));
    }
}
