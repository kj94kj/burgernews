# 신메뉴 보고서 생성

저장된 신메뉴 판별 결과를 읽어 맥도날드·버거킹·롯데리아 신메뉴의 GPT-4o 구매 가이드를 메뉴별로 생성합니다.
Java 17과 기존 버거킹 수집기의 Gradle 래퍼·Jackson 의존성을 재사용합니다.
정기 수집 후 가격·중량이 확보된 신메뉴의 보고서를 자동 생성합니다. 웹·서버·DB는 추가하지 않습니다.

## 실행

프로젝트 루트에서 실행합니다. API 키는 루트의 `.env`에 `OPENAI_API_KEY`로 저장합니다.
프로세스 환경변수에 키가 있으면 환경변수를 우선합니다.

```powershell
# 빌드하고 저장된 전체 신메뉴를 검사: OpenAI·이미지 다운로드·웹 검색·키 로딩 모두 없음
.\scripts\generate-new-menu-reports.ps1 -DryRun

# 실제 전체 생성: 메뉴별 최대 1회 호출, 변경 없는 정상 보고서는 건너뜀
.\scripts\generate-new-menu-reports.ps1 -SkipBuild

# 맥도날드만 생성·갱신 (다른 브랜드 보고서와 색인은 유지)
.\scripts\generate-new-menu-reports.ps1 -SkipBuild -Brand McDonalds

# 정상 생성 후 해당 메뉴의 이전 본문·원시 응답을 삭제 (과거 실행에는 새 보고서 경로만 유지)
.\scripts\generate-new-menu-reports.ps1 -SkipBuild -Brand McDonalds -RemovePreviousReports

# 소스를 변경했거나 실행 파일이 없다면 빌드 포함 실행
.\scripts\generate-new-menu-reports.ps1

# Java 단위 테스트: 실제 API·네트워크 호출 없음
.\burgerking-menu-collector\gradlew.bat -p menu-report-generator --offline test
```

의존성 캐시가 없는 환경에서는 처음 한 번 아래 명령으로 빌드합니다.

```powershell
.\burgerking-menu-collector\gradlew.bat -p menu-report-generator installDist
```

`-StateDirectory`로 저장 데이터 폴더, `-OutputDirectory`로 보고서 폴더를 지정할 수 있습니다.
기본 출력은 `artifacts/reports/menus/`이며, 중복 방지를 위해 매번 같은 출력 경로를 사용합니다.
기존 `test-new-menu-report.ps1 -SkipBuild`도 공통 Java 코드를 사용하는 해장 와퍼 단일 메뉴 시험으로 유지됩니다.
기존 단일 시험의 `-PrepareOnly`도 이제 네트워크 없는 dry-run으로 동작합니다.

## 대상과 입력

`401 (expired_secret_key)`는 API 키 만료를 뜻합니다. 키를 재발급하여 루트 `.env`의
`OPENAI_API_KEY`를 교체합니다. 프로세스 환경변수가 우선하므로 `.env`를 사용할 때는
현재 PowerShell에서 `Remove-Item Env:OPENAI_API_KEY -ErrorAction SilentlyContinue`로
오래된 프로세스 값을 제거한 뒤 실행합니다. 실패 시 기존 정상 보고서는 삭제하지 않습니다.

- `state/menu-content.csv`에서 저장된 `Role=New` 행만 대상으로 사용합니다. 날짜·NEW 배지로 다시 판별하거나 메뉴를 추가 수집하지 않습니다.
- 같은 `Brand|Key`의 `state/menu-records.csv` 행에서 가격·중량을 읽습니다. 신메뉴와 대표 메뉴의 가격·중량이 모두 있어야 생성합니다.
- 하나라도 누락되면 `waiting_for_data`로 기록하고 이미지 다운로드와 OpenAI 호출을 모두 생략합니다. 가격이 없으면 정기 수집에서 다음 날 다시 찾고, 필요한 값이 확보된 실행에서 보고서를 생성합니다.
- `state/representative-menus.csv`를 브랜드별로 연결합니다. 대표 메뉴의 현재 실제 이름을 사용합니다.
  예를 들어 롯데리아 신메뉴 행의 과거 비교 이름이 불고기버거여도 대표 메뉴 파일의 리아 불고기를 사용합니다.
- 대표 메뉴는 `Role`과 저장된 대표 메뉴 식별 키로 제외합니다. 메뉴별 식별 키가 같으면 한 번만 처리합니다.
- 가격 데이터 행이 없으면 신메뉴 콘텐츠 행으로 입력을 기록하되 생성은 보류합니다.
  대표 메뉴 파일 행이 없으면 저장된 대표 콘텐츠를 사용하고, 그 행에 가격·중량 열 자체가 없으면 신메뉴 행의 기존 대표 비교 수치를 활용합니다.
- 현재 콘텐츠 행에서 빈 설명·이미지는 누락으로 취급합니다. 필드 자체가 없는 경우에만 같은 메뉴의 기존 수집 행을 보조로 읽습니다.

시스템 프롬프트는 `prompts/new-menu-report-system.txt`를 매 실행마다 읽으며 기존 개선본과 예시를 그대로 사용합니다.
가격·중량 차이, 변화율, 배수, 100g당 가격은 기존 Java BigDecimal 계산을 재사용합니다.
변화율은 소수점 한 자리, 배수는 두 자리, 단가는 원 단위 HALF_UP 반올림입니다.
가격·중량 누락은 관련 계산을 `null`로 남깁니다. 잘못된 숫자와 0 이하는 해당 메뉴의 입력 오류로 기록합니다.
판매 채널·가격 출처 주의사항은 JSON 메타데이터에만 저장하고 본문에는 쓰지 않도록 합니다.

실제 생성에서는 저장된 공식 이미지 URL만 GET하여 바이트·형식·SHA-256을 확인한 후 Base64 멀티모달 입력으로 전달합니다.
PNG/JPEG/GIF를 지원하며 메뉴 페이지 수집·외부 검색·이미지 검색은 하지 않습니다.
이미지 URL 자체가 없으면 이미지 누락을 명시한 입력과 나머지 수집 데이터로 생성합니다.
이미지 URL이 있는데 다운로드나 디코딩에 실패하면 해당 메뉴만 실패 처리하며 조용히 이미지를 빼고 호출하지 않습니다.
공식 설명이 없으면 그 사실을 입력하고 재료나 맛을 만들어내지 않도록 합니다.

## 파일 구조와 JSON

- `Brand/식별키SHA256/report.json`, `report.txt`: 마지막으로 정상 생성된 메뉴별 보고서입니다.
- `runs/실행시각-식별자/메뉴SHA256/`: 해당 실행의 입력·JSON·응답·TXT·이미지·측정값·실패 기록입니다.
- `runs/실행시각-식별자/summary.json`, `results.jsonl`: 메뉴별 상태·경로·오류·호출 수와 실행 요약입니다.
- `index.json`: 메뉴별 현재 상태와 보고서 경로입니다. 브랜드를 골라 실행해도 다른 메뉴는 유지하고, `lastRun`에 마지막 실제 실행 요약을 저장합니다. dry-run은 이를 덮어쓰지 않습니다.

| report.json 필드 | 내용 |
| --- | --- |
| menuKey, brand, menuName, representativeMenuName | 식별 키·브랜드·신메뉴명·실제 대표 메뉴명 |
| generatedAt, attemptedAt, status | 생성·시도 시각(한국 시간 ISO 8601), 상태 |
| newMenu, representative, comparison | Java에서 읽고 계산한 원본 수치와 비교값 |
| menuFeatures | 메뉴 특징 |
| priceAnalysis | 가격 비교 분석 |
| weightAnalysis | 중량 비교 분석 |
| valueAnalysis | 가성비 분석 |
| overallAssessment | 종합 평가 |
| priceComparisonWarnings | 가격 비교 주의사항 배열(본문 미출력) |
| model, responseModel, tokenUsage | 요청 모델·응답 모델·API가 반환한 usage |
| metrics, reportText, inputFingerprint | 응답 시간·호출 수 등, 원문, 입력 지문 |

LLM이 작성한 숫자에서 원본 데이터를 추출하지 않습니다. JSON의 숫자는 항상 Java 계산 데이터입니다.
텍스트 응답의 다섯 소제목 아래 본문만 각 분석 필드로 분리합니다.
토큰 사용량은 API의 `prompt_tokens`, `completion_tokens`, `total_tokens`를 그대로 저장합니다.
dry-run 및 생성 전 실패에서는 생성 시각·토큰 사용량을 임의로 채우지 않고 `null`로 둡니다.

## 중복·실패 처리

입력 지문에는 메뉴·대표 메뉴 수치, 설명, 이미지 URL 및 실제 이미지 바이트의 SHA-256, 프롬프트 원문, 모델 설정과 계산 버전을 포함합니다.
단순 수집 시각 변경은 제외합니다. 같은 URL에서 이미지 파일이 교체되는 경우도 감지하기 위해 실제 실행에서는 이미지 GET을 수행하지만,
입력이 같고 정상 보고서가 있으면 OpenAI 요청은 생략합니다. dry-run은 이미지 바이트를 확인하지 않으며 중복 생략을 확정하지 않습니다.
같은 출력 경로의 동시 실행은 파일 잠금으로 막습니다.

상태는 `prepared`(dry-run), `waiting_for_data`(가격·중량 대기), `success`, `skipped`, `needs_review`, `failed`입니다.
400~600자 범위나 다섯 항목 구성을 지키지 않은 응답은 원문·JSON을 보존하고 `needs_review`로 표시합니다.
자동 API 재호출은 없습니다. 실패한 메뉴가 있어도 나머지를 계속 처리하고, 끝난 후 실패/검토 대상이 있으면 종료 코드 1을 반환합니다.
실패·검토 결과는 성공 캐시를 덮어쓰지 않으며, 이전 정상 보고서는 그대로 남깁니다.
실패 원인과 현재 상태는 실행별 로그 및 `index.json`으로 확인할 수 있습니다.
준비·실패·검토 결과를 정상 보고서로 캐시하지 않습니다.

단위 테스트는 실제 수집 데이터 스냅샷과 명시적인 테스트 대역을 사용합니다.
대역이 반환하는 토큰·응답은 저장 및 오류 흐름 검증용이며 실제 OpenAI 응답이 아닙니다.
