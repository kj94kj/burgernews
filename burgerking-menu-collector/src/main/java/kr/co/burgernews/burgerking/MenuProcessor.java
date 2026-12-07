package kr.co.burgernews.burgerking;

import java.time.LocalDate;
import java.util.ArrayList;
import java.util.Comparator;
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
        Map<String, List<RawMenuItem>> byName = new LinkedHashMap<>();
        for (RawMenuItem menu : rawMenus) {
            if (nameNormalizer.isLargeVariant(menu.menuName())) {
                continue;
            }
            String key = nameNormalizer.key(menu.menuName());
            if (!key.isEmpty()) {
                byName.computeIfAbsent(key, ignored -> new ArrayList<>()).add(menu);
            }
        }

        List<MenuItem> result = new ArrayList<>(byName.size());
        Comparator<RawMenuItem> representativeOrder = Comparator
                .comparing((RawMenuItem menu) -> nameNormalizer.hasSetSuffix(menu.menuName()))
                .thenComparing(RawMenuItem::menuCode)
                .thenComparing(RawMenuItem::menuName);
        Comparator<RawMenuItem> imageOrder = Comparator
                .comparing((RawMenuItem menu) -> dateParser.parse(menu.imageUrl()).orElse(null),
                        Comparator.nullsFirst(Comparator.naturalOrder()))
                .thenComparing(RawMenuItem::imageUrl);
        for (List<RawMenuItem> group : byName.values()) {
            // Prefer a single-item source for its code/name. Preserve the latest
            // image date and any NEW flag, as the alert aggregation already does.
            RawMenuItem representative = group.stream().min(representativeOrder).orElseThrow();
            RawMenuItem imageSource = group.stream().max(imageOrder).orElseThrow();
            LocalDate imageDate = dateParser.parse(imageSource.imageUrl()).orElse(null);
            result.add(new MenuItem(
                    representative.menuCode(),
                    nameNormalizer.normalize(representative.menuName()),
                    imageSource.imageUrl(),
                    imageDate,
                    classifier.classify(imageDate, executionDate),
                    group.stream().anyMatch(RawMenuItem::newTag)));
        }
        return List.copyOf(result);
    }
}
