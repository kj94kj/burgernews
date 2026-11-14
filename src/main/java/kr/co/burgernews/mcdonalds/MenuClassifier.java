package kr.co.burgernews.mcdonalds;

import kr.co.burgernews.mcdonalds.model.MenuType;

import java.time.LocalDateTime;
import java.util.Optional;

/** 먼 미래 종료 연도 또는 충분히 긴 판매 기간을 상시 상품의 sentinel 값으로 본다. */
public final class MenuClassifier {
    private final int regularCutoffYear;
    private final int regularMinDurationYears;

    public MenuClassifier(int regularCutoffYear, int regularMinDurationYears) {
        this.regularCutoffYear = regularCutoffYear;
        this.regularMinDurationYears = regularMinDurationYears;
    }

    public MenuType classify(Optional<LocalDateTime> parsedStart,
                             Optional<LocalDateTime> parsedEnd) {
        if (parsedEnd.isEmpty()) {
            return MenuType.UNKNOWN;
        }
        LocalDateTime end = parsedEnd.get();
        if (end.getYear() >= regularCutoffYear) {
            return MenuType.REGULAR;
        }
        if (parsedStart.isEmpty() || end.isBefore(parsedStart.get())) {
            return MenuType.UNKNOWN;
        }
        return !end.isBefore(parsedStart.get().plusYears(regularMinDurationYears))
                ? MenuType.REGULAR : MenuType.LIMITED;
    }
}
