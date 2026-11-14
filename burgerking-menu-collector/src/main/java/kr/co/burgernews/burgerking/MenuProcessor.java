package kr.co.burgernews.burgerking;

import java.time.LocalDate;
import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;

public final class MenuProcessor {
    private final MenuNameNormalizer nameNormalizer;
    private final ImageDateParser dateParser;
    private final MenuClassifier classifier;

    public MenuProcessor() {
        this(new MenuNameNormalizer(), new ImageDateParser(), new MenuClassifier());
    }

    MenuProcessor(MenuNameNormalizer nameNormalizer,
                  ImageDateParser dateParser,
                  MenuClassifier classifier) {
        this.nameNormalizer = nameNormalizer;
        this.dateParser = dateParser;
        this.classifier = classifier;
    }

    public List<MenuItem> process(List<RawMenuItem> rawMenus, LocalDate executionDate) {
        Map<String, RawMenuItem> uniqueByCode = new LinkedHashMap<>();
        for (RawMenuItem menu : rawMenus) {
            uniqueByCode.putIfAbsent(menu.menuCode(), menu);
        }

        List<MenuItem> result = new ArrayList<>(uniqueByCode.size());
        for (RawMenuItem raw : uniqueByCode.values()) {
            LocalDate imageDate = dateParser.parse(raw.imageUrl()).orElse(null);
            result.add(new MenuItem(
                    raw.menuCode(),
                    nameNormalizer.normalize(raw.menuName()),
                    raw.imageUrl(),
                    imageDate,
                    classifier.classify(imageDate, executionDate),
                    raw.newTag()));
        }
        return List.copyOf(result);
    }
}
