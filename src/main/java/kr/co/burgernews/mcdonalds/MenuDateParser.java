package kr.co.burgernews.mcdonalds;

import java.time.LocalDateTime;
import java.time.format.DateTimeFormatter;
import java.time.format.DateTimeFormatterBuilder;
import java.time.format.DateTimeParseException;
import java.time.format.ResolverStyle;
import java.util.Locale;
import java.util.Optional;

/** 예: 2026.October.22nd 00:12. 원문은 MenuItem에 따로 보존한다. */
public final class MenuDateParser {
    private static final DateTimeFormatter FORMATTER = new DateTimeFormatterBuilder()
            .parseCaseInsensitive()
            .appendPattern("uuuu.MMMM.d HH:mm")
            .toFormatter(Locale.ENGLISH)
            .withResolverStyle(ResolverStyle.STRICT);

    public Optional<LocalDateTime> parse(String raw) {
        if (raw == null || raw.isBlank()) {
            return Optional.empty();
        }
        String withoutOrdinal = raw.trim().replaceFirst(
                "(?i)(?<=\\.)(\\d{1,2})(st|nd|rd|th)(?=\\s)", "$1");
        try {
            return Optional.of(LocalDateTime.parse(withoutOrdinal, FORMATTER));
        } catch (DateTimeParseException e) {
            return Optional.empty();
        }
    }
}
