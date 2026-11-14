package kr.co.burgernews.burgerking;

import java.io.BufferedWriter;
import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.time.format.DateTimeFormatter;
import java.util.List;

public final class CsvMenuWriter {
    private static final String[] HEADER = {
            "menuCd", "menuNm", "menuImgPath", "imageDate", "classification", "newTag"
    };

    public void write(Path output, List<MenuItem> menus) throws MenuCollectionException {
        try {
            Path parent = output.toAbsolutePath().getParent();
            if (parent != null) {
                Files.createDirectories(parent);
            }
            try (BufferedWriter writer = Files.newBufferedWriter(output, StandardCharsets.UTF_8)) {
                writeRow(writer, HEADER);
                for (MenuItem menu : menus) {
                    writeRow(writer, new String[]{
                            menu.menuCode(),
                            menu.menuName(),
                            menu.imageUrl(),
                            menu.imageDate() == null
                                    ? ""
                                    : menu.imageDate().format(DateTimeFormatter.ISO_LOCAL_DATE),
                            menu.classification().displayName(),
                            menu.newTag() ? "Y" : "N"
                    });
                }
            }
        } catch (IOException e) {
            throw new MenuCollectionException("CSV 파일을 저장할 수 없습니다: " + output, e);
        }
    }

    private void writeRow(BufferedWriter writer, String[] values) throws IOException {
        for (int i = 0; i < values.length; i++) {
            if (i > 0) {
                writer.write(',');
            }
            writer.write(escape(values[i]));
        }
        writer.newLine();
    }

    private String escape(String value) {
        String safe = value == null ? "" : value;
        if (safe.indexOf(',') >= 0 || safe.indexOf('"') >= 0
                || safe.indexOf('\n') >= 0 || safe.indexOf('\r') >= 0) {
            return '"' + safe.replace("\"", "\"\"") + '"';
        }
        return safe;
    }
}
