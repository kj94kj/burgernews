package kr.co.burgernews.burgerking;

import org.junit.jupiter.api.Test;

import java.time.LocalDate;

import static org.junit.jupiter.api.Assertions.assertEquals;

class MenuClassifierTest {
    private final MenuClassifier classifier = new MenuClassifier();
    private final LocalDate executionDate = LocalDate.of(2026, 11, 14);

    @Test
    void treatsSixtyDaysAsNewAndSixtyOneDaysAsDefault() {
        assertEquals(MenuClassification.NEW,
                classifier.classify(executionDate.minusDays(60), executionDate));
        assertEquals(MenuClassification.DEFAULT,
                classifier.classify(executionDate.minusDays(61), executionDate));
    }

    @Test
    void separatesMissingAndFutureDates() {
        assertEquals(MenuClassification.UNKNOWN_DATE,
                classifier.classify(null, executionDate));
        assertEquals(MenuClassification.UNKNOWN_DATE,
                classifier.classify(executionDate.plusDays(1), executionDate));
    }
}
