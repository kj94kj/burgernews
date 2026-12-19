# 버거뉴스

맥도날드·버거킹·롯데리아의 공식 메뉴를 정기적으로 수집해 신메뉴를 감지하고, 텔레그램으로 알린 뒤
각 브랜드의 대표 메뉴와 가격·중량을 비교한 보고서를 웹 페이지로 보여 주는 개인 프로젝트입니다.

## 해결하려는 문제

햄버거 신메뉴는 브랜드마다 따로 공지되고, 새로 나온 메뉴가 기존 대표 메뉴에 비해 얼마나 비싸고
얼마나 큰지는 직접 찾아 계산해야 알 수 있습니다. 버거뉴스는 다음을 자동으로 처리합니다.

- 3사 메뉴 목록을 수집해 처음 등장한 메뉴만 신메뉴로 골라 냅니다.
- 신메뉴를 텔레그램으로 하루 한 번 묶어서 알립니다.
- 같은 브랜드의 대표 메뉴(빅맥, 와퍼, 리아 불고기)와 가격·중량·100g당 가격을 비교합니다.
- 비교 수치를 바탕으로 메뉴별 구매 가이드 보고서를 만들고 웹 페이지에 게시합니다.

## 전체 흐름

`scripts/collect-menus.ps1` 한 번의 실행이 아래 단계를 순서대로 수행합니다.
한 단계가 실패해도 나머지 단계는 계속 진행합니다.

```text
1. 메뉴 수집        맥도날드 · 버거킹 · 롯데리아 수집기(Java)가 각각 CSV 생성
2. 구독 처리        텔레그램 봇이 받은 /start, /stop 을 읽어 구독자 목록 갱신
3. 신메뉴 감지·알림  처음 본 메뉴를 판정해 텔레그램 발송 (대표 메뉴 대비 중량 포함)
                    맥도날드는 판매 종료 하루 전 알림도 발송
4. 가격·중량 비교    단품 가격과 중량을 확보해 대표 메뉴와 비교, 업데이트 알림 발송
5. 설명·이미지 저장  신메뉴와 대표 메뉴의 공식 설명, 이미지 URL 정리
6. 보고서 생성      가격·중량이 모두 확보된 신메뉴만 GPT-4o로 보고서 작성
7. 웹 페이지 생성    docs/index.html 생성, 설정되어 있으면 Supabase에 카드 업로드
8. 실행 상태 알림    실패한 단계와 경고를 모아 관리자 채팅에만 한 메시지로 발송
```

단계별 주요 규칙은 다음과 같습니다.

| 단계 | 내용 |
| --- | --- |
| 수집 | 맥도날드는 공식 사이트의 메뉴 목록 JSON API, 버거킹은 메뉴 페이지가 사용하는 JSON 응답, 롯데리아는 롯데잇츠 페이지의 HTML을 읽습니다. 로그인·CAPTCHA 등 접근 제한은 우회하지 않습니다. |
| 신메뉴 판정 | 맥도날드·버거킹은 메뉴 이름을 장기 기록해 재등장 메뉴를 제외하고, 처음 본 이름 중 출시일이 최근 45일 이내인 것을 신메뉴로 봅니다. 롯데리아는 `NEW` 배지가 붙은 상품을 대상으로 합니다. 첫 실행은 기준선만 저장하고 알리지 않습니다. |
| 메뉴 식별 | 이름 대신 `Brand + Key`로 저장합니다. 키는 HTML 엔티티 해제, Unicode NFKC 정규화, 공백 제거, 소문자 변환으로 만들어 띄어쓰기만 다른 이름을 한 메뉴로 처리합니다. |
| 알림 | 여러 메뉴를 한 메시지로 묶어 하루 최대 한 번 보냅니다. 전송에 실패하면 후보를 지우지 않고 다음 실행에서 다시 시도합니다. |
| 중량 | 각 브랜드의 공식 영양 정보(맥도날드·버거킹 공개 API, 롯데리아 영양성분표)에서 읽습니다. |
| 가격 | 수집 CSV에 단품 가격이 없으면 네이버 블로그 검색 API 결과의 제목·요약문에서 단품 가격을 찾아 최빈값을 씁니다. 판매 채널(매장·배달)이 다르면 대표 메뉴 대비 가격 비교는 생략합니다. |
| 보고서 | 차이·증감률·100g당 가격은 Java `BigDecimal`로 계산하고, LLM은 문장 작성에만 사용합니다. 입력이 같으면 호출을 생략하며 자동 재호출은 하지 않습니다. |
| 웹 | 현재 신메뉴이면서 정상 보고서가 있는 메뉴만 카드로 보여 줍니다. 알림 신청 버튼은 텔레그램 봇으로 연결됩니다. |

## 구조

```text
mcdonalds-menu-collector/   맥도날드 메뉴 수집기 (Java, Gradle)
burgerking-menu-collector/  버거킹 메뉴 수집기 (Java, Gradle)
lotteria-menu-collector/    롯데리아 메뉴 수집기 (Java, Gradle)
menu-report-generator/      신메뉴 보고서 생성기 (Java, Gradle, OpenAI API)
scripts/                    전체 흐름을 묶는 PowerShell 스크립트와 모듈
  collect-menus.ps1           정기 실행 진입점
  new-menu-alert.ps1          신메뉴 감지와 텔레그램 알림
  price-comparison-alert.ps1  가격·중량 비교와 업데이트 알림
  telegram-subscribers.ps1    구독 신청·해지 처리
  build-site.ps1              웹 페이지 생성과 Supabase 업로드
  register-task.ps1           Windows 작업 스케줄러 등록
  tests/                      PowerShell 테스트
prompts/                    보고서 시스템 프롬프트
supabase/site_snapshot.sql  웹 페이지용 표와 읽기 전용 정책
docs/index.html             생성된 정적 웹 페이지 (GitHub Pages 게시용)
.github/workflows/          수집 주소 접속 시험 워크플로 (수동 실행)
AUTOMATION.md               운영 문서
```

실행 결과인 `artifacts/`(수집 CSV, 보고서), `state/`(감지·발송·비교 기록), `logs/`와 `.env`는
Git에서 제외합니다.

## 기술 스택

- Java 17, Gradle Wrapper, Jackson, Jsoup, JUnit 5
- Windows PowerShell, Windows 작업 스케줄러
- Telegram Bot API, NAVER API HUB 블로그 검색 API, OpenAI Chat Completions API(GPT-4o)
- Supabase(행 수준 보안을 켠 표 한 개, 공개 키로는 읽기만 가능), 정적 HTML 페이지
- GitHub Actions(수집 주소 접속 시험용, 수동 실행)

수집과 알림은 서버 없이 개인 Windows PC의 작업 스케줄러로 실행합니다.

## 실행 방법

Java 17 이상과 Windows PowerShell이 필요합니다. Gradle은 각 프로젝트의 Wrapper를 사용합니다.

1. 수집기와 보고서 생성기를 빌드합니다.

   ```powershell
   cd mcdonalds-menu-collector;  .\gradlew.bat test installDist; cd ..
   cd burgerking-menu-collector; .\gradlew.bat test installDist; cd ..
   cd lotteria-menu-collector;   .\gradlew.bat test installDist; cd ..
   .\burgerking-menu-collector\gradlew.bat -p menu-report-generator installDist
   ```

2. 아래 환경 변수를 설정합니다.

3. 프로젝트 루트에서 한 번 실행합니다.

   ```powershell
   powershell.exe -NoProfile -ExecutionPolicy Bypass -File ".\scripts\collect-menus.ps1"
   ```

   수집만 하고 알림·보고서·웹 단계를 건너뛰려면 `-DisableNewMenuAlert`를 붙입니다.

4. 매일 실행하도록 작업 스케줄러에 등록합니다.

   ```powershell
   .\scripts\register-task.ps1 -At '07:00'
   ```

### 환경 변수

값은 저장소에 넣지 않습니다. 텔레그램 값은 Windows 사용자 환경 변수로, 나머지는 프로젝트 루트의
`.env`에 둡니다.

| 이름 | 용도 | 필수 여부 |
| --- | --- | --- |
| `TELEGRAM_BOT_TOKEN` | 텔레그램 봇 토큰 | 알림에 필요 |
| `TELEGRAM_CHAT_ID` | 관리자 알림을 받을 채팅 ID | 알림에 필요 |
| `NAVER_CLIENT_ID`, `NAVER_CLIENT_SECRET` | 네이버 블로그 검색 API | 가격 검색에 필요 |
| `OPENAI_API_KEY` | 보고서 생성 | 보고서에 필요 |
| `SUPABASE_URL`, `SUPABASE_PUBLISHABLE_KEY`, `SUPABASE_SECRET_KEY` | 웹 페이지 카드 업로드와 읽기 | 선택 |
| `TELEGRAM_BOT_USERNAME` | 알림 신청 버튼의 봇 이름 (없으면 토큰으로 조회) | 선택 |
| `BURGERNEWS_SITE_URL` | 구독 확인·알림 끝에 붙일 웹 주소 | 선택 |

### 테스트

```powershell
# Java 단위 테스트 (각 수집기 폴더에서)
.\gradlew.bat test

# PowerShell 테스트 예시
powershell.exe -NoProfile -ExecutionPolicy Bypass -File ".\scripts\tests\new-menu-alert.tests.ps1"
```

테스트는 외부 통신 없이 저장된 응답과 테스트 대역으로 동작합니다. 전체 목록은 `scripts/tests/`에 있습니다.

## 알아 둘 점

- 버거킹의 출시일은 이미지 URL의 날짜로 추정한 값이며 실제 출시일과 다를 수 있습니다.
- 네이버 검색으로 찾은 가격은 블로그 글에 적힌 값의 최빈값이므로 공식 가격과 다를 수 있습니다.
  검색 API 약관상 이 용도가 허용되는지는 운영 전에 확인이 필요합니다([AUTOMATION.md](AUTOMATION.md) 참고).
- 공식 사이트의 응답 구조가 바뀌면 수집기를 고쳐야 합니다. 메뉴 수가 절반 이하로 줄면 경고를 보냅니다.

## 더 자세한 문서

- [AUTOMATION.md](AUTOMATION.md): 판정 규칙, 상태 파일, 작업 스케줄러 등록, 구독·웹·Supabase 설정, 실행 상태 알림
- [mcdonalds-menu-collector/README.md](mcdonalds-menu-collector/README.md)
- [burgerking-menu-collector/README.md](burgerking-menu-collector/README.md)
- [lotteria-menu-collector/README.md](lotteria-menu-collector/README.md)
- [menu-report-generator/README.md](menu-report-generator/README.md)
