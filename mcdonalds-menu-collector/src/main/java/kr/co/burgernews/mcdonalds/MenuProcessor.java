package kr.co.burgernews.mcdonalds;

import kr.co.burgernews.mcdonalds.model.MenuItem;
import kr.co.burgernews.mcdonalds.model.RawMenuItem;

import java.time.LocalDateTime;
import java.util.List;
import java.util.Optional;

public final class MenuProcessor {
    private final MenuNameNormalizer normalizer;
    private final MenuDateParser dateParser;
    private final MenuClassifier classifier;

    public MenuProcessor(MenuNameNormalizer normalizer, MenuDateParser dateParser,
                         MenuClassifier classifier) {
        this.normalizer = normalizer;
        this.dateParser = dateParser;
        this.classifier = classifier;
    }

    public List<MenuItem> process(List<RawMenuItem> rawMenus) {
        return rawMenus.stream().map(raw -> {
            Optional<LocalDateTime> parsedStart = dateParser.parse(raw.openTimeStart());
            Optional<LocalDateTime> parsedEnd = dateParser.parse(raw.openTimeEnd());
            return new MenuItem(
                    raw.id(), raw.korName(), normalizer.normalize(raw.korName()),
                    raw.openTimeStart(), raw.openTimeEnd(), parsedStart, parsedEnd,
                    classifier.classify(parsedStart, parsedEnd), raw.description(), raw.imageUrl());
        }).toList();
    }
}
