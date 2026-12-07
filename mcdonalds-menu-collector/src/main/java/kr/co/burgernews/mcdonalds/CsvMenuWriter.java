package kr.co.burgernews.mcdonalds;

import kr.co.burgernews.mcdonalds.model.MenuItem;

import java.io.BufferedWriter;
import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.nio.file.AtomicMoveNotSupportedException;
import java.nio.file.AccessDeniedException;
import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.file.StandardCopyOption;
import java.util.List;

/** UTF-8 BOM CSV를 임시 파일에 완성한 후 교체해 중간 파일이 남는 일을 줄인다. */
public final class CsvMenuWriter {
    public void write(Path output, List<MenuItem> menus) throws IOException {
        Path absolute = output.toAbsolutePath().normalize();
        Path parent = absolute.getParent();
        if (parent != null) {
            Files.createDirectories(parent);
        }
        Path temporary = absolute.resolveSibling(absolute.getFileName() + ".tmp");

        try (BufferedWriter writer = Files.newBufferedWriter(temporary, StandardCharsets.UTF_8)) {
            writer.write('\uFEFF');
            writer.write("메뉴 이름,openTimeStart,openTimeEnd,description,imageUrl");
            writer.newLine();
            for (MenuItem menu : menus) {
                writer.write(csv(menu.normalizedName()));
                writer.write(',');
                writer.write(csv(menu.openTimeStart()));
                writer.write(',');
                writer.write(csv(menu.openTimeEnd()));
                writer.write(',');
                writer.write(csv(menu.description()));
                writer.write(',');
                writer.write(csv(menu.imageUrl()));
                writer.newLine();
            }
        }

        try {
            Files.move(temporary, absolute, StandardCopyOption.REPLACE_EXISTING,
                    StandardCopyOption.ATOMIC_MOVE);
        } catch (AtomicMoveNotSupportedException | AccessDeniedException e) {
            Files.move(temporary, absolute, StandardCopyOption.REPLACE_EXISTING);
        }
    }

    private static String csv(String value) {
        String safe = value == null ? "" : value;
        if (safe.indexOf(',') >= 0 || safe.indexOf('"') >= 0
                || safe.indexOf('\r') >= 0 || safe.indexOf('\n') >= 0) {
            return '"' + safe.replace("\"", "\"\"") + '"';
        }
        return safe;
    }
}
