package kr.co.burgernews.burgerking;

import java.net.URI;
import java.nio.file.Path;
import java.time.LocalDate;
import java.util.List;

public final class Main {
    private Main() {
    }

    public static void main(String[] args) {
        try {
            Options options = Options.parse(args);
            BurgerKingApiClient client = new BurgerKingApiClient(options.endpoint());
            List<RawMenuItem> rawMenus = new MenuJsonParser().parse(client.fetchMenuJson());
            List<MenuItem> menus = new MenuProcessor().process(rawMenus, LocalDate.now());

            new ConsoleReporter().print(menus, System.out);
            CsvMenuWriter writer = new CsvMenuWriter();
            Path rawOutput = CsvMenuWriter.rawOutputPath(options.output());
            writer.writeRaw(rawOutput, rawMenus);
            writer.write(options.output(), menus);
            System.out.println("CSV 저장 완료: " + options.output().toAbsolutePath());
            System.out.println("원본 CSV 저장 완료: " + rawOutput.toAbsolutePath());
        } catch (IllegalArgumentException e) {
            System.err.println("입력 오류: " + e.getMessage());
            printUsage();
            System.exit(2);
        } catch (MenuCollectionException e) {
            System.err.println("수집 실패: " + e.getMessage());
            System.exit(1);
        }
    }

    private static void printUsage() {
        System.err.println("사용법: ./gradlew run --args=\"[--output 경로] [--endpoint URL]\"");
    }

    record Options(Path output, URI endpoint) {
        static Options parse(String[] args) {
            Path output = Path.of("data", "burgerking-menu.csv");
            URI endpoint = BurgerKingApiClient.DEFAULT_ENDPOINT;
            for (int i = 0; i < args.length; i++) {
                switch (args[i]) {
                    case "--output" -> output = Path.of(requireValue(args, ++i, "--output"));
                    case "--endpoint" -> endpoint = URI.create(requireValue(args, ++i, "--endpoint"));
                    default -> throw new IllegalArgumentException("알 수 없는 옵션: " + args[i]);
                }
            }
            if (!"https".equalsIgnoreCase(endpoint.getScheme())
                    && !"http".equalsIgnoreCase(endpoint.getScheme())) {
                throw new IllegalArgumentException("endpoint는 http 또는 https URL이어야 합니다.");
            }
            return new Options(output, endpoint);
        }

        private static String requireValue(String[] args, int index, String option) {
            if (index >= args.length || args[index].startsWith("--")) {
                throw new IllegalArgumentException(option + " 값이 필요합니다.");
            }
            return args[index];
        }
    }
}
