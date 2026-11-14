package kr.co.burgernews.burgerking;

import java.time.LocalDate;

public record MenuItem(
        String menuCode,
        String menuName,
        String imageUrl,
        LocalDate imageDate,
        MenuClassification classification,
        boolean newTag
) {
}
