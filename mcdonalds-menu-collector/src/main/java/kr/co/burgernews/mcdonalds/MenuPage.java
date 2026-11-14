package kr.co.burgernews.mcdonalds;

import kr.co.burgernews.mcdonalds.model.RawMenuItem;

import java.util.List;

/** totalCount가 응답에 없으면 null이다. */
public record MenuPage(Integer totalCount, List<RawMenuItem> items) {
    public MenuPage {
        items = List.copyOf(items);
    }
}
