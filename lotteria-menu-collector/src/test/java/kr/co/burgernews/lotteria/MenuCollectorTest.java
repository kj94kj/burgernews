package kr.co.burgernews.lotteria;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;

import java.net.URI;
import org.junit.jupiter.api.Test;

class MenuCollectorTest {
    private static final URI PAGE = URI.create("https://www.lotteeatz.com/brand/ria");

    @Test
    void zeroNewMenusIsNotACollectionFailure() throws Exception {
        String html = """
                <section class="mn-section"><h2 class="mn-section-title">버거</h2>
                  <div class="mn-card"><img class="mn-card-img" src="/image.png">
                    <div class="mn-card-body" id="REP_1">
                      <span class="mn-badge">BEST</span>
                      <p class="mn-card-name">기존 버거</p>
                      <span class="mn-card-price">5,100원</span>
                    </div>
                  </div>
                </section>
                """;
        MenuCollector collector = new MenuCollector(() -> html, new MenuHtmlParser(), PAGE);
        assertEquals(0, collector.collect().stream().filter(MenuItem::newTag).count());
    }

    @Test
    void fetchFailurePropagates() {
        MenuCollector collector = new MenuCollector(() -> {
            throw new MenuCollectionException("HTTP 503");
        }, new MenuHtmlParser(), PAGE);
        assertThrows(MenuCollectionException.class, collector::collect);
    }
}
