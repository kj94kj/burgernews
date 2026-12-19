# 메뉴 수집 자동화

`scripts\collect-menus.ps1`은 맥도날드, 버거킹, 롯데리아 메뉴 수집기를 순서대로 실행하고,
실행 시각별 CSV와 로그를 생성한다. 스크립트에는 실행 시각이 정해져 있지 않다.
Windows 작업 스케줄러에서 원하는 시각과 반복 주기를 지정한다.

수집이 끝나면 신메뉴 감지도 함께 실행된다. 맥도날드와 버거킹은 메뉴 이름을 장기 기록하여 일시 품절 후
재등장한 메뉴를 제외하고, 처음 본 이름 중 출시일이 최근 45일 이내인 메뉴를 신메뉴로
판정한다. 출시일 정보가 없는 새 이름은 누락 방지를 위해 신메뉴 후보로 포함한다.
버거킹처럼 같은 이름의 단품/세트가 여러 행으로 존재하는 경우에는 한 메뉴로 합친다.
버거킹 수집 CSV는 저장 전에 `(L)` 변형을 제외하고 같은 식별 키의 메뉴를 한 행으로 합친다.
이 규칙은 수집기와 CSV 저장 코드에 적용하며, 기존 CSV를 사후 수정하지 않는다.
`(L)`을 제외한 원본 코드·상품명·이미지·NEW 태그는
`burgerking-menu-raw.csv`에 보존하고, 일반 CSV에는 대표 코드와 공백을 제거한 `menuKey`를 기록한다.
대표 코드·이름은 단품을 우선하고 코드 순으로 결정하며, NEW 태그는 하나라도 있으면 유지하고
이미지 날짜는 그룹의 가장 최신 날짜를 사용한다. `(R)`·더블 등 구성 차이는 이름 키에 남긴다.
알림에서 메뉴 이름을 비교할 때는 공백을 무시하여 `해장와퍼`와 `해장 와퍼`처럼
띄어쓰기만 다른 이름도 한 메뉴로 처리한다. 수집 대상에 남은 `(R)` 등 크기·구성 표시는 유지한다.
수집 CSV의 이름은 출처의 표기이므로 공백 차이가 남아 있을 수 있다. 앱의 감지·대기·발송·비교
기록은 이름 자체가 아니라 `Brand + Key`로 저장하고 조회한다. 맥도날드와 버거킹의 `Key`는
HTML 엔티티 해제, Unicode NFKC 정규화, 공백·보이지 않는 공백 제거, 소문자 변환으로 만든다.
롯데리아는 상품 ID를 `Key`로 사용한다. 저장 공통 함수 `Write-CsvState`에서도 이 규칙과
중복 병합을 강제하므로, 처음 수집하는 메뉴도 특정 메뉴명 치환 없이 동일하게 처리된다.
화면·메시지용 `Name`은 식별에 사용하지 않으며, 한국어 띄어쓰기를 임의로 교정하지 않는다.
원본 수집 CSV는 수정하지 않는다. 기존 감지·대기·발송·비교 기록은 알림 실행 시
새 이름 키로 합치며, 원본은 `state/backups/menu-names-*`에 보관한다.
이미 발송한 기록과 확보한 가격·중량은 유지하므로 이름 정리만으로 재알림하지 않는다.
롯데리아는 상품 ID를 기록하고 `newTag=Y`인 메뉴만 신메뉴 후보로 삼는다. 기존 상품에
`NEW` 배지가 처음 붙어도 후보에 넣는다. `BEST` 등 다른 배지와 이미지 경로 날짜는
신메뉴 판정에 사용하지 않는다.

텔레그램 알림은 여러 메뉴를 한 메시지로 묶고 하루에 최대 한 번만 보낸다. 이미 그날
알림을 보낸 뒤 발견된 메뉴는 `state`에 보관했다가 다음 날 메시지에 포함한다. 전송이
실패해도 후보를 지우지 않고 다음 실행에서 재시도한다.

신메뉴 알림에는 같은 브랜드의 고정 대표 메뉴(맥도날드 빅맥, 버거킹 와퍼,
롯데리아 리아 불고기)와 비교한 **중량**을 덧붙인다. 가격이 없어도 이 알림을 보낸다.
가격과 100g당 가격은 별도 `price-comparison-alert.ps1` 단계에서 계산하고 알린다.
롯데리아의 고정 대표 메뉴는 `리아 불고기`이며, 기존 이름 `불고기버거`는 같은 메뉴의
이름 변경으로 취급한다. CSV에 단품 가격이 없으면 Naver 블로그 검색 API의
첫 페이지에서 가격을 찾는다. 대표 메뉴와 신메뉴의 판매 채널이 모두 명시되고
같을 때만 대표 메뉴 대비 가격을 비교한다.
가격·중량 중 하나라도 없으면 그 값이 필요한 비교 항목만 생략한다.
비교 데이터 수집 오류는 신메뉴 판정과 알림 발송을 막지 않는다.

맥도날드 중량은 [공식 영양정보 화면](https://www.mcdonalds.co.kr/kor/menu/information/nutrition)이 사용하는
공개 API [`/api/v1/kor/product/nutrition`](https://www.mcdonalds.co.kr/api/v1/kor/product/nutrition)의
`resultObject.list`에서 `menuGroup`이 정확히 `버거`인 행만 사용한다. `menuName`으로 메뉴를
연결하고 `nutritionFacts`의 `중량;223g` 같은 항목에서 g 단위 중량을 읽는다. 세트·라지 세트·해피밀·
맥모닝 단품·사이드·음료는 제외하며, 같은 이름의 버거 중량이 충돌하면 해당 이름은 사용하지 않는다.
정기 수집에서는 알림 대기 목록과 별개로 3사 비교 데이터를 수집하므로, 기존 신메뉴의
누락 중량도 다음 실행에서 보완한다. 확보한 중량은 재사용하고 실패 시 기존 값은 유지한다.
롯데리아는 [공식 영양성분표](https://www.lotteeatz.com/upload/etc/ria/items.html)의
단품 행에서 메뉴명으로 찾는다. 버거킹은 공식 메뉴 상세 화면의
`원산지, 영양성분, 알레르기 유발성분` 팝업이 사용하는 공개 API
[`BKR0347.json`](https://www.burgerking.co.kr/burgerking/BKR0347.json)의
`allNutrientList`에서 단품 메뉴명과 `weight`를 조회한다. 중량 표를 읽지
못하면 CSV의 `weightG` 열이 있을 때만 대체 사용한다. 맥도날드와 버거킹의
현재 CSV에는 가격 및 판매 채널이 없으므로 별도 가격 자료가 필요하다. 공식 API에서 중량을 확인하지
못하면 해당 중량을 빈 값으로 유지하고 중량에 의존하는 비교는 표시하지 않는다.

### 보고서 생성 조건

수집·비교 단계 다음에 보고서 생성기를 실행한다. 신메뉴와 대표 메뉴의 가격·중량이 모두
확보된 메뉴만 보고서를 생성하고, 하나라도 없으면 `waiting_for_data`로 보류한다.
가격을 찾지 못하면 같은 날 반복 검색하지 않고 다음 날 다시 조회한다. 중량 누락도 다음 실행에서
보완하며, 필요한 값이 확보되면 보고서를 생성한다. 기존 정상 보고서의 입력이 같으면 LLM 호출을
생략한다. API 실패나 형식 오류를 자동 재호출하지 않는다.

### 신메뉴 발견 직후 비교 및 누락 항목 재시도

프로젝트 루트 `.env`에 `NAVER_CLIENT_ID`, `NAVER_CLIENT_SECRET`을 설정한다.
`.env`는 Git에서 제외한다. 가격 단계는 [NAVER API HUB 블로그 검색 API](https://api.ncloud-docs.com/docs/naver-api-hub-search-blog)에
`빅아치버거 단품 가격`처럼 검색하고 `display=100`, `start=1`로 상위 100건을 한 번에 조회한다.
기존 10건 검색에서 가격을 찾지 못한 메뉴는 같은 날에도 확대된 100건 검색을 한 번 수행한다.
제목과 요약문에서 메뉴명과 `단품 가격 8,900원` 형태를 찾고, 검색 결과마다 한 표씩
세어 최빈값을 사용한다. 최빈값 동률, 단품 가격 없음, API 실패는 가격 없음으로 처리한다.
같은 날 다시 찾지 않고, 가격을 찾지 못한 메뉴만 다음 날 재시도한다. CSV에 이미
가격이 있으면 검색하지 않는다. 검색으로 찾은 가격과 출처 URL은 미완료 비교 상태에
보관하여 중량 등 다른 값이 늦게 확인되어도 가격을 다시 검색하지 않는다. 비교가
완료되면 해당 상태를 제거한다. 검색 결과 원문은 저장하지 않는다.
텔레그램 가격 알림에는 출처 URL을 표시하지 않는다.
검색 가격의 기준 채널은 매장가(`store`)다. 검색 결과에 "매장"이 있거나 채널 표시가 전혀
없으면 매장가로 기록하고, "배달"만 언급한 결과만 배달가(`delivery`)로 기록한다. 같은 가격을
말하는 결과 중 하나라도 매장가이면 매장가로 본다. 검색 가격을 `unknown`으로 남기지 않는다.
신메뉴와 대표 메뉴의 채널이 서로 다르면(예: 배달가와 매장가) 메뉴 자체의 가격과 100g당
가격만 표시하며 대표 메뉴 대비 가격 비교는 생략한다.

[NAVER API HUB 검색 API 약관](https://xv-ncloud.pstatic.net/images/provision/NAVER_API_%C3%AC%C2%84%C2%9C%C3%AB%C2%B9%C2%84%C3%AC%C2%8A%C2%A4_%C3%AC%C2%9D%C2%B4%C3%AC%C2%9A%C2%A9%C3%AC%C2%95%C2%BD%C3%AA%C2%B4%C2%80_APIHUB_261001_KR_clean_v2_1791769880751.pdf#page=8)은
검색 결과의 가공과 파생 데이터 보관을 제한한다. 운영 적용 전 이 가격 추출 용도가
허용되는지 확인이 필요하다.

신메뉴·중량 알림과 비교 업데이트는 별도 스크립트로 실행되고 서로 독립적으로 실패를
처리한다. 신메뉴 알림 직후 비교 단계가 가격을 시도한다. 중량은 신메뉴 알림에서
먼저 확인하며, 실패한 항목만 다음 날 다시 확인한다. 가격·중량 중 이미 얻은 값은
미완료 비교 상태에서 재사용한다. 새로 가능한 비교만 별도 업데이트 알림으로 보내고
발송 이력을 기록한다. 필요한 값과 알림이 모두 완료되면 대기 상태를 지워 이후
실행에서 가격·중량을 다시 조회하지 않는다. 신메뉴가 없고 대기 상태도 없으면 비교
단계는 즉시 종료한다.

신메뉴별 실제 수집값과 계산 결과는 `state/menu-records.csv`에 한 행씩 갱신한다.
단품 가격·판매 채널·출처 URL, 중량, 대표 메뉴 값, 가격·중량 차이와 증감률,
각 메뉴의 100g당 가격을 기록한다. 확인되지 않은 값은 빈칸으로 남긴다.
비교가 완료되어 `pending-comparisons.csv`에서 빠져도 이 기록은 남는다.
기존에 알림을 마친 메뉴는 과거 가격·중량을 복원할 근거가 없어 자동으로 채우지 않는다.

계산 결과를 파일로 확인하려면 프로젝트 루트에서
`./scripts/tests/export-comparison-results.ps1`을 실행한다. 테스트용 요약문 가격과
가격·중량 비교가 `artifacts/test-results/`의 두 텍스트 파일에 저장된다. 실제 Naver
검색도 확인하려면 `-LiveMenuName '빅아치'`를 붙인다. 이때 실제 검색 가격은 별도의
`naver-blog-price-live.txt`에 저장되며 판매 채널이 대표 메뉴와 다르면 대표 메뉴 대비
가격 비교에 사용하지 않는다.

맥도날드 `openTimeEnd`를 기준으로 판매 종료일까지 5일 이하로 남은 메뉴는
`ending-soon-menus.csv`에 정리한다. 종료 하루 전(D-1)에는 별도의 텔레그램 알림을
보내며, 메뉴 이름과 종료일 조합별 발송 이력을 저장해 같은 알림을 중복 발송하지 않는다.
버거킹의 현재 `imageDate`는 출시일 추정값이므로 종료일로 사용하지 않는다. 버거킹은
수집 결과에 `saleEndDate`, `endDate`, `openTimeEnd` 같은 명시적 종료일이 있을 때만
종료 임박 목록과 알림에 포함한다.
롯데리아는 현재 수집 결과에 종료일이 없으므로 종료 임박 목록에 포함하지 않는다.

## 1. 최초 실행 준비

Java 17 이상이 필요하다.

### 텔레그램 설정

1. 텔레그램의 `@BotFather`에서 봇을 만들고 토큰을 받는다.
2. 생성한 봇과 채팅을 시작하고 아무 메시지나 한 번 보낸다.
3. 브라우저에서 `https://api.telegram.org/bot<토큰>/getUpdates`를 열어 최신 메시지의
   `chat.id` 값을 확인한다. 개인 채팅뿐 아니라 봇을 초대한 그룹의 ID도 사용할 수 있다.
4. PowerShell에서 다음 두 값을 사용자 환경 변수로 저장한다.

```powershell
[Environment]::SetEnvironmentVariable('TELEGRAM_BOT_TOKEN', '<봇 토큰>', 'User')
[Environment]::SetEnvironmentVariable('TELEGRAM_CHAT_ID', '<chat.id>', 'User')
```

토큰은 저장소의 파일이나 작업 스케줄러 인수에 넣지 않는다. 알림 코드는 현재 프로세스와
Windows 사용자 환경 변수 양쪽을 확인하므로, 이미 등록된 예약 작업에도 적용된다.

세 수집기는 각각 독립된 Gradle 프로젝트다. Gradle을 별도로 설치하지 않고 각 프로젝트의
Wrapper로 테스트와 실행 배포본 생성을 함께 수행한다. 소스를 변경했을 때도 해당 명령을
다시 실행한다.

```powershell
cd C:\Users\a394550030\Documents\ChatGPT\버거뉴스\mcdonalds-menu-collector
.\gradlew.bat test installDist
```

```powershell
cd C:\Users\a394550030\Documents\ChatGPT\버거뉴스\burgerking-menu-collector
.\gradlew.bat test installDist
```

```powershell
cd C:\Users\a394550030\Documents\ChatGPT\버거뉴스\lotteria-menu-collector
.\gradlew.bat test installDist
```

작업 스케줄러는 Gradle을 매번 실행하지 않고 각 `build\install` 아래에 생성된 실행
스크립트를 사용한다.

## 2. 수동 실행과 확인

프로젝트 루트에서 다음 명령을 실행한다.

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass `
  -File ".\scripts\collect-menus.ps1"
```

한 수집기만 실행할 수도 있다.

```powershell
# 맥도날드만 실행
.\scripts\collect-menus.ps1 -Collector McDonalds

# 버거킹만 실행
.\scripts\collect-menus.ps1 -Collector BurgerKing

# 롯데리아만 실행
.\scripts\collect-menus.ps1 -Collector Lotteria

# 맥도날드 페이지 요청 간격 변경
.\scripts\collect-menus.ps1 -McDonaldsDelayMs 800

# 수집만 실행하고 신메뉴/판매 종료 감지와 알림은 생략
.\scripts\collect-menus.ps1 -DisableNewMenuAlert
```

신메뉴 감지를 처음 실행할 때는 현재 목록을 기준선으로 저장하며 알림을 보내지 않는다.
설정 직후 현재 목록에 있는 최근 메뉴(롯데리아는 현재 `NEW` 배지 메뉴)도 한 번 받고
싶다면 최초 실행에만 다음 옵션을 쓴다.

```powershell
.\scripts\collect-menus.ps1 -NotifyExistingRecent
```

텔레그램을 실제로 보내지 않고 현재 CSV로 판정 결과를 확인할 수도 있다. 이 명령은
테스트 상태 폴더를 별도로 사용하므로 운영 상태에 영향을 주지 않는다.

```powershell
.\scripts\new-menu-alert.ps1 `
  -McDonaldsCsv .\artifacts\latest\mcdonalds-menu.csv `
  -BurgerKingCsv .\artifacts\latest\burgerking-menu.csv `
  -LotteriaCsv .\artifacts\latest\lotteria-menu.csv `
  -StateDirectory .\artifacts\alert-preview `
  -NotifyExistingRecent `
  -SkipTelegram
```

산출물은 다음 구조로 생성된다.

```text
artifacts\yyyy-MM-dd\HHmmss-fff\mcdonalds-menu.csv
artifacts\yyyy-MM-dd\HHmmss-fff\burgerking-menu.csv
artifacts\yyyy-MM-dd\HHmmss-fff\burgerking-menu-raw.csv
artifacts\yyyy-MM-dd\HHmmss-fff\lotteria-menu.csv
artifacts\yyyy-MM-dd\HHmmss-fff\ending-soon-menus.csv
artifacts\latest\mcdonalds-menu.csv
artifacts\latest\burgerking-menu.csv
artifacts\latest\burgerking-menu-raw.csv
artifacts\latest\lotteria-menu.csv
artifacts\latest\ending-soon-menus.csv
logs\collect-yyyy-MM-dd-HHmmss-fff.log
state\known-menus.csv
state\pending-new-menus.csv
state\notification.json
state\ending-alerted.csv
state\naver-price-attempts.csv
state\pending-comparisons.csv
state\menu-records.csv
```

시각별 폴더는 실행 이력을 보존한다. `artifacts\latest`에는 검증에 성공한 각 수집기의
가장 최근 CSV만 저장된다. 한 수집기가 실패해도 다른 수집기는 계속 실행되며, 하나라도
실패하면 스크립트 종료 코드는 `1`이 된다.

## 가격·중량·비교 CSV만 수집하기

버거킹은 `올데이스낵&올데이킹`, `사이드`, `음료&디저트` 카테고리의 메뉴를
수집 대상에서 제외한다. 공식 카테고리 코드와 이름으로 판별하고, 해당 메뉴의
코드·정규화 이름이 다른 카테고리(추천메뉴 등)에 중복 등장해도 제외한다.
일반 메뉴 CSV와 원본 CSV 모두 이 규칙을 적용하므로 신메뉴 감지·가격 수집에서도 빠진다.
기존 최신 CSV를 사용하는 경우에는 먼저 버거킹 메뉴 수집을 다시 실행한다.

신메뉴별 비교 결과는 `state/menu-records.csv`에 계속 누적된다. 신메뉴와 대표 메뉴의
가격·판매 채널·가격 출처 URL·중량, 가격 차이와 증감률, 중량 차이와 증감률,
각 메뉴의 100g당 가격과 그 증감률을 저장한다. 확인하지 못한 값은 빈칸이며,
판매 채널이 서로 다르면 가격 차이·증감률은 계산하지 않는다.
대표 메뉴 자체의 가격·중량·100g당 가격은 `state/representative-menus.csv`에
브랜드별 한 행으로 저장한다. 일반 자동 수집의 비교 단계에서도 이 파일을 갱신한다.

메뉴 목록을 다시 수집하거나 텔레그램을 발송하지 않고, 기존 최신 메뉴 CSV에서
가격·중량 수집과 비교 결과 저장만 실행하려면 다음 명령을 사용한다.

```powershell
.\scripts\collect-comparisons.ps1

# 한 브랜드만 실행
.\scripts\collect-comparisons.ps1 -Brand BurgerKing

# 별도 메뉴 목록이나 저장 위치 사용
.\scripts\collect-comparisons.ps1 -MenuDirectory .\artifacts\latest -StateDirectory .\state
```

맥도날드·버거킹은 최근 45일(변경: `-RecentDays`) 출시 메뉴, 롯데리아는 현재
`NEW` 메뉴를 대상으로 한다. 현재 목록에 남아 있는 비교 대기 메뉴도 포함하며,
대표 메뉴(빅맥·와퍼·리아 불고기)는 신메뉴가 없어도 수집한다. 버거킹 `(L)` 메뉴는
제외한다. 메뉴 CSV가 없으면 먼저 `collect-menus.ps1`을 실행해야 한다.
메뉴 목록의 기준 시각은 기존 CSV를 따른다.

기존 CSV·저장 기록의 확인된 가격과 중량은 재사용하고, 빠진 값만 공식 영양정보와
기존 네이버 가격 검색으로 보완한다. 네이버 가격 검색의 하루 1회 재시도 제한도
공유한다. 신메뉴 판정 기록·알림 대기열·발송 이력은 변경하지 않는다.
수집만 끝난 뒤에도 기존 알림 단계가 저장된 값을 재사용하여 필요한 알림을 보낼 수 있다.
`Status=Complete`는 가격·중량 4개 값이 모두 있다는 뜻이며, 판매 채널이 서로 다르면
비교 비율은 여전히 빈칸일 수 있다.

## 3. 작업 스케줄러 GUI로 등록

1. 시작 메뉴에서 **작업 스케줄러**를 연다.
2. 오른쪽의 **작업 만들기**를 선택한다.
3. 일반 탭에서 이름을 `BurgerNews Menu Collection` 등으로 지정한다.
4. 트리거 탭에서 **새로 만들기**를 누르고 원하는 시작 시각과 반복 주기를 설정한다.
5. 동작 탭에서 **새로 만들기**를 누르고 다음 값을 입력한다.

   - 프로그램/스크립트: `powershell.exe`
   - 인수 추가:

     ```text
     -NoProfile -ExecutionPolicy Bypass -File "C:\Users\a394550030\Documents\ChatGPT\버거뉴스\scripts\collect-menus.ps1"
     ```

   - 시작 위치:

     ```text
     C:\Users\a394550030\Documents\ChatGPT\버거뉴스
     ```

6. 조건과 설정 탭에서 필요에 따라 다음 항목을 선택한다.

   - 예약된 시작 시간을 놓친 경우 가능한 즉시 작업 시작
   - 작업 실패 시 5분마다 다시 시작, 최대 3회
   - 작업이 이미 실행 중이면 새 인스턴스를 시작하지 않음
   - 노트북에서 필요한 경우 작업 실행을 위해 절전 모드 해제

등록 후 작업을 마우스 오른쪽 버튼으로 눌러 **실행**하고, `artifacts`와 `logs`에 파일이
생겼는지 먼저 확인한다.

## 4. PowerShell로 등록하는 방법

프로젝트에 포함된 등록 스크립트를 사용하면 매일 오전 7시로 등록된다. 다른 시각은
`-At`에 24시간 형식으로 지정한다.

```powershell
.\scripts\register-task.ps1 -At '07:00'
```

다음 예시는 매일 실행하는 작업을 등록한다. `$at`만 원하는 시각으로 바꾸면 된다.
이 문서의 명령은 예시일 뿐이며 자동으로 실행되지 않는다.

```powershell
$script = 'C:\Users\a394550030\Documents\ChatGPT\버거뉴스\scripts\collect-menus.ps1'
$at = '07:00'

$action = New-ScheduledTaskAction `
  -Execute 'powershell.exe' `
  -Argument "-NoProfile -ExecutionPolicy Bypass -File `"$script`""

$trigger = New-ScheduledTaskTrigger -Daily -At $at

$settings = New-ScheduledTaskSettingsSet `
  -StartWhenAvailable `
  -MultipleInstances IgnoreNew `
  -ExecutionTimeLimit (New-TimeSpan -Minutes 30) `
  -RestartCount 3 `
  -RestartInterval (New-TimeSpan -Minutes 5)

Register-ScheduledTask `
  -TaskName 'BurgerNews-Menu-Collection' `
  -Description '맥도날드, 버거킹, 롯데리아 메뉴 수집 및 신메뉴/판매종료 텔레그램 알림' `
  -Action $action `
  -Trigger $trigger `
  -Settings $settings
```

주기를 변경하려면 `$trigger` 부분을 바꾼다. 예를 들어 매주 월요일 오전 8시 30분은
다음과 같다.

```powershell
$trigger = New-ScheduledTaskTrigger -Weekly -WeeksInterval 1 -DaysOfWeek Monday -At '08:30'
```

등록 상태 확인과 수동 실행은 다음 명령을 사용한다.

```powershell
Get-ScheduledTask -TaskName 'BurgerNews-Menu-Collection'
Start-ScheduledTask -TaskName 'BurgerNews-Menu-Collection'
```

작업 스케줄러로 등록한 계정에 Java 실행 권한과 인터넷 연결이 있어야 한다. 컴퓨터가
꺼져 있으면 해당 시각에 실행할 수 없으며, 다시 켰을 때 실행하려면 `StartWhenAvailable`
설정이 필요하다.

## 5. 메뉴 알림 테스트

외부 통신 없이 기준선, 중복 제거, 최근 출시일, 재등장, 하루 1회 제한, 실패 후 재시도,
판매 종료 5일 목록, D-1 알림과 중복 방지를 검증한다.

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass `
  -File ".\scripts\tests\powershell-compatibility.tests.ps1"

powershell.exe -NoProfile -ExecutionPolicy Bypass `
  -File ".\scripts\tests\menu-names.tests.ps1"

powershell.exe -NoProfile -ExecutionPolicy Bypass `
  -File ".\scripts\tests\new-menu-alert.tests.ps1"

powershell.exe -NoProfile -ExecutionPolicy Bypass `
  -File ".\scripts\tests\menu-comparison.tests.ps1"

powershell.exe -NoProfile -ExecutionPolicy Bypass `
  -File ".\scripts\tests\collect-comparisons.tests.ps1"
```

# 공식 메뉴 설명과 이미지

공식 설명·이미지만 수집하고 확인하려면 프로젝트 루트에서 다음을 실행한다.

```powershell
.\scripts\collect-menu-content.ps1
```

이 스크립트는 기존 메뉴 수집기를 `-DisableNewMenuAlert`로 실행하므로 공식 출처만 요청하며,
가격 검색·네이버 호출·텔레그램 발송을 실행하지 않는다. 정상 수집한 브랜드의 신메뉴와
대표메뉴만 `state/menu-content.csv`에 저장하고, 화면에 설명·이미지 URL 유무를 표시한다.
누락 또는 수집 실패가 있으면 종료 코드 1을 반환하며, 수집 실패한 브랜드의 이전 CSV를
새 수집 성공으로 표시하지 않는다. 다른 브랜드만 실행한 경우 저장된 타 브랜드 결과는 보존한다.
비교 기록이 이미 있으면 `state/menu-records.csv`, `state/representative-menus.csv`의 설명·이미지
필드도 갱신한다. 가격·중량·발송 상태는 변경하지 않으며 새 가격 비교 기록을 만들지는 않는다.

브랜드별 실행과 신메뉴 실제 저장값 확인:

```powershell
.\scripts\collect-menu-content.ps1 -Brand Lotteria
Import-Csv .\state\menu-content.csv | Where-Object Role -eq New | Format-List Brand,Name,description,imageUrl
```

`-Brand`는 `All`, `McDonalds`, `BurgerKing`, `Lotteria`를 지원한다.
`-UseLatest`는 목록을 다시 수집하지 않고 `artifacts/latest`를 재사용하며, 버거킹·롯데리아의
누락·변경 상세 정보만 재조회한다. 맥도날드의 기존 CSV에 설명이 없다면 이 옵션 없이 실행한다.
`-MenuDirectory`, `-StateDirectory`로 확인·저장 경로를 지정할 수 있다.

신규 `description`, `imageUrl` 컬럼은 신메뉴·대표메뉴에만 채운다. 신메뉴는 맥도날드·버거킹의
최근 출시일(기본 45일, 판매 종료 메뉴 제외), 롯데리아의 NEW 표시를 사용한다.
기존 전체 메뉴 목록과 기존 `menuImgPath` 컬럼은 수집·중복 제거에 쓰이므로 유지한다.
과거에 신메뉴로 저장한 비교 기록은 메뉴가 신메뉴 기간을 지나도 보존한다.

브랜드별 메뉴 CSV와 `state/menu-records.csv`, `state/representative-menus.csv`에
`description`, `imageUrl` 필드를 저장한다. 기존 메뉴 식별·중복 제거 규칙은 유지한다.
브랜드별 기존 `menuImgPath` 컬럼은 호환성을 위해 유지한다.

현재 적용 범위:

| 브랜드 / 확인 메뉴 | 설명 | 이미지 URL | 확인 방법과 제한 |
| --- | --- | --- | --- |
| 맥도날드 / 빅맥, 크리스마스 핫 트러플 치즈 버거 | 수집 | 수집 | 기존 공식 목록 API의 `korContent`, `pcImageUrl` 재사용. 추가 요청 없음 |
| 버거킹 / 오리지널스 브리티쉬 체다 에그, 와퍼 | 상세 API 연결 | 수집 | 기존 공식 BKR0632 이미지 재사용. BKR0634의 `menuDesc` 원문을 저장하도록 연결했으며 실제 POST 호출은 DNS 제한으로 미검증 |
| 롯데리아 / 무신사 무진장 스모키 더블비프, 리아 불고기 | 상세 HTML 연결 | 수집 | 기존 목록 이미지 재사용. 공식 상세 페이지의 제품 소개 문단을 추출. 실제 HTTP 호출은 DNS 제한으로 미검증 |

맥도날드는 사용자가 제공한 상세 페이지 `/kor/menu/detail/860/2/16`와 기존 목록 API를
직접 대조하여 필드를 확인했다. `korContent` 원문은 HTML과 줄바꿈을 포함해 그대로 보존한다.
`pcImageUrl`은 공식 도메인을 붙여 인코딩한 절대 URL로 저장한다. 제공된 이미지와 상세 페이지는
세트 상품의 이미지이며 기존 수집 대상과 일치한다. 단품 이미지로 임의 교체하지 않는다.
브라우저는 이번 구조 확인에만 사용했으며 수집 프로그램에는 브라우저 자동화를 추가하지 않았다.
버거킹은 사용자가 제공한 `BKR0634.json` 응답의 `menuDesc`와 공식 상세 페이지 표시 내용을
대조했다. `collect-menus.ps1`에서 최근 신메뉴(기본 45일)와 와퍼만 상세 수집하며, 설명·이미지가
있고 메뉴 코드와 이미지 URL이 같으면 이전 값을 재사용한다. 누락 또는 코드·이미지 변경 시
해당 메뉴에 한 번만 상세 요청한다. 목록 이미지가 있으면 그대로 사용하고 없을 때만 상세
응답의 `menuImgPath`를 사용한다. 설명은 생성·요약하지 않는다.
요청은 기존 공식 API와 같은 form `message` 봉투에 `trcode=BKR0634`, `body.menuCd`를 넣는다.
실제 POST 요청 성공 여부는 셸 DNS 제한으로 확인하지 못했다. 응답 구조가 다르거나 요청이
실패하면 경고를 남기고 기존 값을 보존하며, 기존 값이 없으면 빈 값으로 둔다.
롯데리아는 기존 상품 ID로 `/products/introductions/{ID}?rccode=brnd_main&brandCode=RIA`를
조회한다. 무신사 무진장 스모키 더블비프(`REP_001063`)와 리아 불고기(`REP_000075`)의
공식 페이지에서 `.prod-detail-header` 안의 `p.btext`가 제품 소개임을 확인했다.
가격 영역 앞의 해당 문단만 추출하며, HTML 엔티티와 줄바꿈 태그를 화면의 텍스트로 바꾸고
문구를 생성·요약하지 않는다. 페이지 제품명이 수집 메뉴명과 다르거나 설명을 특정할 수 없으면
실패로 처리한다. 상품명·설명을 고정한 제품별 치환은 없다.
NEW 메뉴와 대표메뉴만 조회하며, 기존 설명이 있고 이름·이미지 URL이 같으면 재요청하지 않는다.
이미지는 기존 목록의 `.mn-card-img` URL을 재사용하며 파일을 다운로드하지 않는다.
누락·변경 시 상세 페이지를 한 번 요청하고, 실패하면 경고와 함께 기존 값을 보존한다.
대표메뉴와 신메뉴의 실제 표시 HTML 구조에 대한 파싱·CSV·캐시 테스트는 통과했으나,
실제 수집 프로그램의 HTTP 호출은 실행 환경의 DNS 오류로 검증하지 못했다.
외부 검색 결과나 다른 사이트를 메뉴 데이터로 사용하지 않았으며 이미지 파일은 다운로드하지 않는다.

`collect-menus.ps1`은 새 CSV를 게시하기 전에 `artifacts/latest`의 이전 결과와 메뉴 식별 키로
대조한다. 새 공식 값이 있으면 반영하고, 비어 있으면 이전 값을 보존한다. 맥도날드는
추가 요청이 없다. 버거킹·롯데리아는 필요한 대상만 상세 조회한다.
비교 기록과 대표메뉴 기록도 같은 방식으로 기존 값을 보존한다.
자동 API 탐색이나 실패 시 재시도는 추가하지 않았다.

검증: Java JUnit 테스트와 PowerShell 메뉴 내용·알림·독립 비교 수집·이름·비교·호환성 테스트.
이 환경에서 Gradle은 캐시 쓰기 및 데몬 연결 제한으로 실행하지 못하여 기존 의존성으로
`javac`와 JUnit Launcher를 직접 실행했다. 예약 작업이 사용하는 설치 JAR에도 검증한
변경 클래스를 반영했다. 셸에서는 DNS 제한이 남아 있으나 공식 목록 API의 실제 필드를 확인했고,
빅맥과 신메뉴 응답을 사용해 파싱부터 CSV 저장까지 검증했다.


# 웹 페이지와 텔레그램 구독

정기 실행(`collect-menus.ps1`)에 두 단계가 추가되어 있다. `-DisableNewMenuAlert`이면 둘 다 생략한다.

보고서 생성 직전에는 그날 수집에 성공한 브랜드의 신메뉴·대표메뉴를 공식 설명·이미지 URL과 함께
`state/menu-content.csv`에 저장한다. 판정 기준과 저장 방식은 `collect-menu-content.ps1`과 같으며,
수집 CSV에 이미 합쳐진 값을 옮길 뿐 추가 요청은 하지 않는다. 신메뉴 기간이 지난 메뉴는 이 목록에서 빠진다.
수집에 실패한 브랜드의 기존 행은 그대로 둔다. 설명이나 이미지가 비어 있으면 로그에 경고를 남긴다.

## 구독 (`scripts/telegram-subscribers.ps1`)

수집 직후, 신메뉴 알림 전에 실행한다. 텔레그램 `getUpdates`로 봇이 받은 새 메시지를 읽어
`/start`를 보낸 채팅을 `state/telegram-subscribers.csv`에 추가하고 "가입했습니다" 확인 메시지를 보낸다.
`/stop`은 해지한다. 저장하는 값은 채팅 ID와 상태·시각뿐이다. 읽은 위치는 `state/telegram-updates.json`에
보관하여 같은 메시지를 다시 처리하지 않는다. 확인 메시지 전송이 실패하면 다음 실행에서 다시 보낸다.

신메뉴 알림(`new-menu-alert.ps1`)은 기존대로 `TELEGRAM_CHAT_ID`에 먼저 보내고 발송 기록을 남긴 다음,
같은 신메뉴 메시지를 그 시점의 구독자에게 한 번씩 보낸다. 받을 사람 목록은
`state/telegram-broadcasts.json`에 두고 전송에 성공한 사람부터 지우므로 같은 알림이 두 번 가지 않는다.
실패한 사람만 다음 실행에서 재시도하며 3일이 지나면 버린다. 봇을 차단한 채팅은 `Blocked`로 바꾼다.
구독자 전송 실패는 기존 알림의 발송 기록에 영향을 주지 않는다. 가격 비교 업데이트와 판매 종료 알림은
기존 채팅에만 보낸다.

텔레그램은 받지 않은 메시지를 24시간까지만 보관한다. 하루 한 번 실행이 늦어지거나 빠지면 그 사이의
`/start`가 사라질 수 있다. `telegram-subscribers.ps1`은 단독 실행할 수 있으므로 작업 스케줄러에
더 짧은 주기로 따로 등록하면 가입 확인도 그만큼 빨라진다.

## 웹 페이지 (`scripts/build-site.ps1`)

보고서 생성 다음에 실행한다. `state/menu-content.csv`에 지금 신메뉴(`Role=New`)로 저장된 메뉴 중 `artifacts/reports/menus/index.json`에 연결된 정상(`success`) 보고서만 읽어
`docs/index.html` 한 파일을 만든다. 메뉴마다 공식 이미지 URL, 공식 설명, 가격, 중량, 100g당 가격,
대표 메뉴 대비 차이, 보고서 다섯 항목을 보여준다. 수치는 `report.json`에 저장된 값을 그대로 쓰며
다시 계산하거나 검색하지 않는다. 출시일은 `state/menu-records.csv`에서 읽는다. 가격 출처 URL은 표시하지 않는다.
이미지는 내려받지 않고 공식 URL을 그대로 참조한다. 입력이 같으면 같은 파일이 나온다.
`docs` 폴더의 다른 파일은 건드리지 않는다. 신메뉴 목록에서 빠진 메뉴는 카드만 빠지고 보고서 파일은 지우지 않는다.

알림 신청 버튼은 `https://t.me/<봇 이름>?start=web`으로 연결한다. 봇 이름은 `TELEGRAM_BOT_USERNAME`
(환경 변수 또는 `.env`)을 먼저 쓰고, 없으면 봇 토큰으로 `getMe`를 한 번 호출해 `state/telegram-bot.json`에
저장한 값을 쓴다. 알 수 없으면 버튼 없이 페이지를 만든다. `BURGERNEWS_SITE_URL`(https 주소)을 설정하면
가입 확인과 구독자 알림 끝에 웹 주소를 덧붙인다.

```powershell
.\scripts\build-site.ps1

powershell.exe -NoProfile -ExecutionPolicy Bypass -File ".\scripts\tests\telegram-subscribers.tests.ps1"
powershell.exe -NoProfile -ExecutionPolicy Bypass -File ".\scripts\tests\build-site.tests.ps1"
```
## Supabase 연동 (선택)

신메뉴가 바뀔 때마다 커밋하지 않아도 사이트가 바뀌게 하는 설정이다. `build-site.ps1`이 페이지 파일을 만든 뒤
현재 카드 전체를 Supabase의 `site_snapshot` 표 한 행(`id = 'current'`)에 덮어쓴다. 배포된 페이지는 열릴 때
이 행을 읽어 카드를 바꿔 끼운다. 읽지 못하면 파일에 들어 있는 카드를 그대로 보여준다.
`state`의 CSV와 보고서 파일은 그대로 원본이며 Supabase에는 화면용 사본만 올라간다.

표는 `supabase/site_snapshot.sql`을 SQL Editor에서 한 번 실행해 만든다. 행 수준 보안을 켜고 읽기 정책만 두므로
공개 키로는 읽기만 된다. 프로젝트 루트 `.env`에 다음 값을 넣는다.

```text
SUPABASE_URL=https://<프로젝트 ID>.supabase.co
SUPABASE_PUBLISHABLE_KEY=<sb_publishable_ 로 시작하는 키>
SUPABASE_SECRET_KEY=<sb_secret_ 로 시작하는 키>
```

공개 키와 주소는 `docs/index.html`에 들어가며 공개되어도 되는 값이다. 비밀 키는 업로드 요청에만 쓰고
파일·로그·오류 메시지에 남기지 않는다. 공개 키 자리에 비밀 키가 들어 있으면 페이지를 만들지 않고 멈춘다.
이전 방식 키(`SUPABASE_ANON_KEY`, `SUPABASE_SERVICE_ROLE_KEY`)도 읽는다. 세 값 중 주소나 공개 키가 없으면
연동 없이 기존처럼 동작하고, 비밀 키만 없으면 업로드를 건너뛰고 경고를 남긴다. 업로드가 실패하면 매일 실행의
실패 항목으로 기록되고 사이트는 이전 카드를 유지한다. 설정 후 `docs/index.html`을 한 번 푸시해야 한다.

# 실행 상태 알림 (`scripts/RunHealth.psm1`)

`collect-menus.ps1`은 실행 끝에 실패한 단계와 경고를 모아 `TELEGRAM_CHAT_ID` 채팅에만 한 메시지로 보낸다.
구독자에게는 보내지 않는다. 문제가 없으면 아무것도 보내지 않는다.

```text
[버거뉴스] 오늘 실행에 문제가 있습니다 (12/20 07:00)
- 롯데리아 수집 실패: <수집기가 출력한 사유>
- 경고: 버거킹 메뉴 수가 38개에서 12개로 줄었습니다. 사이트 구조가 바뀌었는지 확인해 주세요.
```

단계 이름은 맥도날드·버거킹·롯데리아 수집, 구독 처리, 신메뉴 알림, 가격·중량 수집, 가격 알림, 메뉴 설명 저장,
보고서 생성, 웹 업로드, 실행 전체다. 수집기 실패 사유는 종료 코드가 아니라 수집기 콘솔 출력의 오류 줄에서 가져오며
로그의 실패 줄에도 같이 남는다. 같은 단계는 하루에 한 번만 알린다(사유가 달라도 같은 단계면 다시 보내지 않는다).
전송에 성공한 단계만 `state/run-health.json`에 기록하므로 전송이 실패하면 다음 실행에서 다시 보낸다.
메시지에서 봇 토큰은 가리고 프로젝트 경로는 `.`으로 줄인다. 알림 전송 문제는 종료 코드에 영향을 주지 않는다.
`-DisableNewMenuAlert`로 실행하면 보내지 않고 로그에 건수만 남긴다.

## 메뉴 수 급감 경고

수집기가 성공했더라도 메뉴 수가 기준의 절반 이하이면 경고한다. 기준은 `state/run-health.json`에 저장한
브랜드별 마지막 정상 메뉴 수이며, 저장된 값이 없는 첫 실행은 `artifacts/latest`의 이전 CSV 행 수를 쓴다.
줄어든 동안에는 기준을 바꾸지 않으므로 복구될 때까지 매일 한 번 경고한다. 7일 연속 줄어든 상태면 그 수를
새 기준으로 받아들이고 경고를 멈춘다. 경고만 하며 수집 결과 게시, 신메뉴 판정, 종료 코드는 바꾸지 않는다.

## 마지막 수집 시각

수집기가 하나라도 성공한 실행의 시작 시각을 `state/site-status.json`에 저장하고 Supabase 스냅샷의
`updatedHtml`에 `마지막 수집: 12/20 07:00`으로 넣는다. 배포된 페이지는 이미 이 값을 바닥글에 표시하므로
다시 푸시할 필요가 없다. 수집이 돌지 않거나 전부 실패하거나 업로드가 실패하면 예전 시각이 그대로 보인다.
`docs/index.html` 파일에는 넣지 않는다(푸시한 날의 시각이 굳어 보이기 때문). Supabase를 쓰지 않을 때만 파일에 넣는다.

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File ".\scripts\tests\run-health.tests.ps1"
```