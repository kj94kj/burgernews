package kr.co.burgernews.report;

import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;

final class DotEnv {
    static String readKey(Path path) throws IOException {
        String environment = System.getenv("OPENAI_API_KEY");
        if (environment != null && !environment.isBlank()) return validate(environment.strip());
        if (Files.exists(path)) return parseKey(Files.readString(path, StandardCharsets.UTF_8));
        throw new IllegalArgumentException("OPENAI_API_KEY is missing from environment and .env.");
    }

    static String parseKey(String content) {
        for (String raw : content.replace("\uFEFF", "").split("\\R")) {
            String line = raw.strip();
            if (line.startsWith("export ")) line = line.substring(7).strip();
            int equals = line.indexOf('=');
            if (equals < 0 || !line.substring(0, equals).strip().equals("OPENAI_API_KEY")) continue;
            String value = line.substring(equals + 1).strip();
            if (value.startsWith("\"") || value.startsWith("'")) {
                char quote = value.charAt(0);
                int end = value.indexOf(quote, 1);
                if (end < 0) throw new IllegalArgumentException("Unclosed OPENAI_API_KEY quote in .env.");
                value = value.substring(1, end);
            } else {
                value = value.replaceFirst("\\s+#.*$", "").strip();
            }
            return validate(value);
        }
        throw new IllegalArgumentException("OPENAI_API_KEY is missing from .env.");
    }

    private static String validate(String value) {
        if (value.isBlank() || value.chars().anyMatch(Character::isWhitespace)) {
            throw new IllegalArgumentException("OPENAI_API_KEY is empty or contains whitespace.");
        }
        return value;
    }
}
