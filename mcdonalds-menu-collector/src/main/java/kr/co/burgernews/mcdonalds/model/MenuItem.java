package kr.co.burgernews.mcdonalds.model;

import java.time.LocalDateTime;
import java.util.Optional;

/** 출력값과 추적용 원본값을 함께 보관한다. */
public record MenuItem(
        String id,
        String originalName,
        String normalizedName,
        String openTimeStart,
        String openTimeEnd,
        Optional<LocalDateTime> parsedOpenTimeStart,
        Optional<LocalDateTime> parsedOpenTimeEnd,
        MenuType type,
        String description,
        String imageUrl
) {
    public MenuItem(String id, String originalName, String normalizedName,
                    String openTimeStart, String openTimeEnd,
                    Optional<LocalDateTime> parsedOpenTimeStart,
                    Optional<LocalDateTime> parsedOpenTimeEnd, MenuType type) {
        this(id, originalName, normalizedName, openTimeStart, openTimeEnd,
                parsedOpenTimeStart, parsedOpenTimeEnd, type, "", "");
    }

    public MenuItem {
        parsedOpenTimeStart = parsedOpenTimeStart == null ? Optional.empty() : parsedOpenTimeStart;
        parsedOpenTimeEnd = parsedOpenTimeEnd == null ? Optional.empty() : parsedOpenTimeEnd;
    }
}
