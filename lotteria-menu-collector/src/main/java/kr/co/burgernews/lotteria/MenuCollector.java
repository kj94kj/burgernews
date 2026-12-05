package kr.co.burgernews.lotteria;

import java.net.URI;
import java.util.List;

public final class MenuCollector {
    private final MenuHtmlFetcher fetcher;
    private final MenuHtmlParser parser;
    private final URI pageUrl;

    public MenuCollector(MenuHtmlFetcher fetcher, MenuHtmlParser parser, URI pageUrl) {
        this.fetcher = fetcher;
        this.parser = parser;
        this.pageUrl = pageUrl;
    }

    public List<MenuItem> collect() throws MenuCollectionException {
        return parser.parse(fetcher.fetchMenuHtml(), pageUrl);
    }
}
