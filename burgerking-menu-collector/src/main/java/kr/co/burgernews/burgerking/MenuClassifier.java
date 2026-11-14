package kr.co.burgernews.burgerking;

import java.time.LocalDate;

public final class MenuClassifier {
    public static final int NEW_MENU_DAYS = 60;

    public MenuClassification classify(LocalDate imageDate, LocalDate executionDate) {
        if (imageDate == null || imageDate.isAfter(executionDate)) {
            return MenuClassification.UNKNOWN_DATE;
        }
        LocalDate boundary = executionDate.minusDays(NEW_MENU_DAYS);
        return imageDate.isBefore(boundary)
                ? MenuClassification.DEFAULT
                : MenuClassification.NEW;
    }
}
