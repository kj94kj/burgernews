package kr.co.burgernews.mcdonalds;

import kr.co.burgernews.mcdonalds.model.MenuType;
import org.junit.jupiter.api.Test;

import java.time.LocalDateTime;
import java.util.Optional;

import static org.junit.jupiter.api.Assertions.assertEquals;

class MenuClassifierTest {
    private final MenuClassifier classifier = new MenuClassifier(2090, 5);

    @Test
    void classifiesFarFutureSentinelAsRegular() {
        assertEquals(MenuType.REGULAR,
                classifier.classify(Optional.empty(),
                        Optional.of(LocalDateTime.of(2099, 8, 31, 23, 11))));
    }

    @Test
    void classifiesNearEndDateAsLimited() {
        assertEquals(MenuType.LIMITED,
                classifier.classify(Optional.of(LocalDateTime.of(2026, 10, 22, 0, 12)),
                        Optional.of(LocalDateTime.of(2026, 12, 27, 23, 11))));
    }

    @Test
    void longDurationIsRegularEvenBeforeCutoffYear() {
        assertEquals(MenuType.REGULAR,
                classifier.classify(Optional.of(LocalDateTime.of(2024, 6, 13, 0, 12)),
                        Optional.of(LocalDateTime.of(2055, 6, 30, 0, 12))));
    }

    @Test
    void unparseableDateIsUnknown() {
        assertEquals(MenuType.UNKNOWN,
                classifier.classify(Optional.empty(), Optional.empty()));
    }
}
