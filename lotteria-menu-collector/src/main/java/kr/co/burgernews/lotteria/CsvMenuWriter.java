package kr.co.burgernews.lotteria;

import java.io.BufferedWriter;
import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.List;

public final class CsvMenuWriter {
    public void write(Path output, List<MenuItem> menus) throws MenuCollectionException {
        try {
            Path parent = output.toAbsolutePath().getParent();
            if (parent != null) {
                Files.createDirectories(parent);
            }
            try (BufferedWriter writer = Files.newBufferedWriter(output, StandardCharsets.UTF_8)) {
                writeRow(writer, "menuCd", "menuNm", "price", "menuImgPath", "newTag", "description", "imageUrl");
                for (MenuItem menu : menus) {
                    writeRow(writer, menu.menuCode(), menu.menuName(), menu.price(),
                            menu.imageUrl(), menu.newTag() ? "Y" : "N", "", menu.imageUrl());
                }
            }
        } catch (IOException e) {
            throw new MenuCollectionException("CSV 파일을 저장할 수 없습니다: " + output, e);
        }
    }

    private void writeRow(BufferedWriter writer, String... values) throws IOException {
        for (int i = 0; i < values.length; i++) {
            if (i > 0) {
                writer.write(',');
            }
            String value = values[i];
            if (value.indexOf(',') >= 0 || value.indexOf('"') >= 0
                    || value.indexOf('\n') >= 0 || value.indexOf('\r') >= 0) {
                writer.write('"');
                writer.write(value.replace("\"", "\"\""));
                writer.write('"');
            } else {
                writer.write(value);
            }
        }
        writer.newLine();
    }
}
