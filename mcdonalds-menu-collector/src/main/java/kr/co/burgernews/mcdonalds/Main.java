package kr.co.burgernews.mcdonalds;

import kr.co.burgernews.mcdonalds.model.MenuItem;
import kr.co.burgernews.mcdonalds.model.RawMenuItem;

import java.nio.file.Path;
import java.util.List;
import java.util.logging.Logger;

public final class Main {
    private static final Logger LOGGER = Logger.getLogger(Main.class.getName());

    private Main() {
    }

    public static void main(String[] args) {
        int exitCode = run(args);
        if (exitCode != 0) {
            System.exit(exitCode);
        }
    }

    static int run(String[] args) {
        try {
            Options options = Options.parse(args);
            if (options.help()) {
                printHelp();
                return 0;
            }

            MenuCollector collector = new MenuCollector(new McDonaldsApiClient(), options.delayMillis());
            List<RawMenuItem> rawMenus = collector.collectAll();
            MenuProcessor processor = new MenuProcessor(
                    new MenuNameNormalizer(), new MenuDateParser(),
                    new MenuClassifier(options.regularCutoffYear(), options.regularMinYears()));
            List<MenuItem> menus = processor.process(rawMenus);

            new ConsoleReporter().print(menus);
            new CsvMenuWriter().write(options.output(), menus);
            System.out.println(System.lineSeparator() + "CSV 저장 완료: "
                    + options.output().toAbsolutePath().normalize());
            return 0;
        } catch (IllegalArgumentException e) {
            LOGGER.severe("실행 옵션 오류: " + e.getMessage());
            printHelp();
            return 2;
        } catch (InterruptedException e) {
            Thread.currentThread().interrupt();
            LOGGER.severe("수집 작업이 중단되었습니다.");
            return 1;
        } catch (Exception e) {
            LOGGER.severe("메뉴 수집/저장 실패: " + e.getMessage());
            return 1;
        }
    }

    private static void printHelp() {
        System.out.println("""
                사용법: java -jar target/mcdonalds-menu-collector-1.0.0-all.jar [옵션]
                  --output=<경로>                CSV 경로 (기본: data/mcdonalds-menu.csv)
                  --delay-ms=<밀리초>            페이지 요청 간격 (기본: 500)
                  --regular-cutoff-year=<연도>   이 연도 이상 종료는 일반 메뉴 (기본: 2090)
                  --regular-min-years=<연수>     이 기간 이상 판매는 일반 메뉴 (기본: 5)
                  --help                         도움말
                """);
    }

    record Options(Path output, long delayMillis, int regularCutoffYear,
                   int regularMinYears, boolean help) {
        static Options parse(String[] args) {
            Path output = Path.of("data", "mcdonalds-menu.csv");
            long delayMillis = 500;
            int regularCutoffYear = 2090;
            int regularMinYears = 5;
            boolean help = false;
            for (String arg : args) {
                if (arg.startsWith("--output=")) {
                    output = Path.of(arg.substring("--output=".length()));
                } else if (arg.startsWith("--delay-ms=")) {
                    delayMillis = Long.parseLong(arg.substring("--delay-ms=".length()));
                } else if (arg.startsWith("--regular-cutoff-year=")) {
                    regularCutoffYear = Integer.parseInt(
                            arg.substring("--regular-cutoff-year=".length()));
                } else if (arg.startsWith("--regular-min-years=")) {
                    regularMinYears = Integer.parseInt(
                            arg.substring("--regular-min-years=".length()));
                } else if (arg.equals("--help")) {
                    help = true;
                } else {
                    throw new IllegalArgumentException("알 수 없는 옵션: " + arg);
                }
            }
            if (delayMillis < 0) {
                throw new IllegalArgumentException("--delay-ms는 0 이상이어야 합니다.");
            }
            if (regularCutoffYear < 2020 || regularCutoffYear > 9999) {
                throw new IllegalArgumentException("--regular-cutoff-year 범위가 올바르지 않습니다.");
            }
            if (regularMinYears < 1 || regularMinYears > 100) {
                throw new IllegalArgumentException("--regular-min-years 범위가 올바르지 않습니다.");
            }
            return new Options(output, delayMillis, regularCutoffYear, regularMinYears, help);
        }
    }
}
