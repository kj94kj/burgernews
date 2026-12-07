package kr.co.burgernews.burgerking;

import java.io.BufferedWriter;
import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.time.format.DateTimeFormatter;
import java.util.List;

public final class CsvMenuWriter {
    private final MenuNameNormalizer nameNormalizer = new MenuNameNormalizer();
    private static final String[] HEADER = {
            "menuCd", "menuNm", "menuImgPath", "imageDate", "classification", "newTag", "menuKey", "description", "imageUrl"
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
                    if (nameNormalizer.isLargeVariant(menu.menuName())) {
                        continue;
                    }
                    writeRow(writer, new String[]{
                            menu.menuCode(),
                            menu.menuName(),
                            menu.imageUrl(),
                            menu.imageDate() == null
                                    ? ""
                                    : menu.imageDate().format(DateTimeFormatter.ISO_LOCAL_DATE),
                            menu.classification().displayName(),
                            menu.newTag() ? "Y" : "N",
                            nameNormalizer.key(menu.menuName()),
                            "",
                            menu.imageUrl()
                    });
                }
            }
        } catch (IOException e) {
            throw new MenuCollectionException("CSV 파일을 저장할 수 없습니다: " + output, e);
        }
    }

    public void writeRaw(Path output, List<RawMenuItem> menus) throws MenuCollectionException {
        try {
            Path parent = output.toAbsolutePath().getParent();
            if (parent != null) {
                Files.createDirectories(parent);
            }
            try (BufferedWriter writer = Files.newBufferedWriter(output, StandardCharsets.UTF_8)) {
                writeRow(writer, new String[]{"menuCd", "menuNm", "menuImgPath", "newTag"});
                for (RawMenuItem menu : menus) {
                    if (nameNormalizer.isLargeVariant(menu.menuName())) {
                        continue;
                    }
                    writeRow(writer, new String[]{menu.menuCode(), menu.menuName(),
                            menu.imageUrl(), menu.newTag() ? "Y" : "N"});
                }
            }
        } catch (IOException e) {
            throw new MenuCollectionException("원본 CSV 파일을 저장할 수 없습니다: " + output, e);
        }
    }

    public static Path rawOutputPath(Path output) {
        String filename = output.getFileName().toString();
        int extension = filename.lastIndexOf('.');
        String rawName = extension > 0
                ? filename.substring(0, extension) + "-raw" + filename.substring(extension)
                : filename + "-raw.csv";
        return output.resolveSibling(rawName);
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
