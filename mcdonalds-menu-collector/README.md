# 맥도날드 메뉴 수집기 (Java 17)

맥도날드 코리아 웹사이트가 공개적으로 사용하는 메뉴 API를 페이지별로 조회해 버거 메뉴를
수집하고, 이름을 정규화한 뒤 콘솔과 CSV로 출력하는 학습용 프로그램입니다. DB, 스케줄러,
알림 기능은 포함하지 않습니다.

## 확인한 실제 API 구조

2026-11-14(KST)에 다음 공개 응답을 확인해 구현했습니다.

```text
GET https://www.mcdonalds.co.kr/api/v1/kor/product/product/list
    ?page=1&view_rows=6&mainCategory=1&subCategory=16&searchWord=
```

- 성공 코드: `resultCode == 100`
- 전체 메뉴 수: `resultObject.totalCount`
- 현재 페이지 메뉴: `resultObject.list`
- 메뉴 ID: `seq`
- 필요한 값: `korName`, `openTimeStart`, `openTimeEnd`

현재 날짜 형식은 `2026.October.22nd 00:12`처럼 영문 월과 서수 접미사를 사용합니다.
프로그램은 이 원본 문자열을 그대로 출력하며, 내부적으로 파싱 가능한 경우에만
`LocalDateTime`도 보관합니다.

## 일반 메뉴와 한정 메뉴

실제 응답에서 상시 판매 상품은 `openTimeEnd` 연도를 `2099` 또는 `9999`로 두는 경우가
대부분이고, 일부는 `2055`처럼 시작일에서 수십 년 뒤인 값을 사용했습니다. 기간 한정 상품은
몇 달 뒤의 실제 종료일을 사용하고 있었습니다. 따라서 기본 분류는 다음과 같습니다.

- 종료 연도 2090 이상 또는 시작일부터 종료일까지 5년 이상: 일반 메뉴
- 두 날짜가 파싱되고 판매 기간이 5년 미만: 한정 메뉴
- 날짜 파싱 실패/빈 값: 분류 불가

이는 API에 별도 “한정 메뉴” 필드가 없어 적용한 휴리스틱입니다. 기준 연도와 최소 기간은
`--regular-cutoff-year`, `--regular-min-years` 옵션으로 바꿀 수 있습니다. CSV는 요청한 세 필드만 저장하고,
분류 결과는 콘솔에서 그룹으로 보여 줍니다.

## 실행과 테스트

필요 환경은 JDK 17입니다. 빌드는 프로젝트에 포함된 Gradle Wrapper를 사용하므로
Gradle을 별도로 설치할 필요가 없습니다.

```powershell
.\gradlew.bat test
.\gradlew.bat run
.\gradlew.bat installDist
```

기본 출력은 `data/mcdonalds-menu.csv`입니다. Excel에서 한글을 바로 인식할 수 있도록
UTF-8 BOM을 사용합니다.

```powershell
# 출력 경로와 페이지 요청 간격 변경
.\gradlew.bat run --args="--output=data/menu.csv --delay-ms=800"

# 일반 메뉴 판정 기준 변경
.\gradlew.bat run --args="--regular-cutoff-year=2100"

.\gradlew.bat run --args="--help"
```

`installDist`가 만든 Windows 실행 파일을 직접 사용할 수도 있습니다. 이 방식은 정기 수집
자동화에서 사용합니다.

```powershell
.\build\install\mcdonalds-menu-collector\bin\mcdonalds-menu-collector.bat `
  --output=data/menu.csv `
  --delay-ms=800
```

CSV 열은 정확히 다음 세 개입니다.

```text
메뉴 이름,openTimeStart,openTimeEnd
```

## 학습 포인트

### 1. HTTP 요청으로 데이터 가져오기

`McDonaldsApiClient`는 Java 17 표준 `java.net.http.HttpClient`로 GET 요청을 보냅니다.
연결 제한 시간과 요청 제한 시간을 지정하고, HTTP 200일 때만 JSON 파서에 본문을 넘깁니다.
일시적인 서버 오류(5xx), 429, 네트워크 오류는 최대 세 번까지 간격을 늘려 재시도합니다.

### 2. JSON에서 필요한 필드만 추출하기

`MenuJsonParser`는 Jackson의 트리 모델인 `JsonNode`를 사용합니다. 전체 응답을 거대한 Java
클래스로 만들지 않고 `resultCode`, `totalCount`, `list`, 그리고 각 메뉴의 네 필드만 읽습니다.
필수 구조가 바뀌면 설명이 있는 `MenuDataException`으로 바꾸고, 필수 값이 없는 개별 메뉴는
로그를 남긴 뒤 건너뜁니다.

### 3. 페이지 반복 조회 원리

`MenuCollector`는 `page=1`부터 시작하고 `view_rows=6`을 유지합니다. 응답에
`totalCount`가 있으면 고유 ID 수가 그 값에 도달할 때 종료합니다. 이 값이 없다면 빈 페이지나
6개보다 짧은 페이지를 마지막으로 봅니다. 페이지 사이에는 기본 500ms를 기다리며, `seq`를
키로 둔 `LinkedHashMap`을 사용해 순서를 보존하면서 중복을 제거합니다. 무한 반복 방지를 위해
최대 100페이지 안전 제한도 둡니다.

### 4. 메뉴 이름 정규화

`MenuNameNormalizer`는 Jsoup으로 HTML 태그를 제거하고 HTML 엔티티를 해석합니다. 이후
NBSP와 연속 공백을 일반 공백 하나로 바꾸고, 정규식 `\\s+세트$`로 이름 맨 끝에 독립된
단어로 붙은 `세트`만 제거합니다. 원본 이름과 ID는 `MenuItem`에 계속 남으므로 정규화 후
이름이 같아져도 원본 상품을 추적할 수 있습니다.

### 5. 테스트 방법

`.\gradlew.bat test`는 이름 정규화, 특수 날짜 파싱, 메뉴 분류, JSON 구조 처리,
페이지 반복/중복 제거, CSV escaping을 검사합니다. `.\gradlew.bat installDist`는 실행에 필요한
라이브러리와 시작 스크립트를 `build\install\mcdonalds-menu-collector`에 만듭니다.

## 코드 구조

```text
McDonaldsApiClient  HTTP 요청과 재시도
MenuJsonParser      JSON 구조 검사와 필드 추출
MenuCollector       페이지 반복과 ID 중복 제거
MenuNameNormalizer  HTML/엔티티/공백/끝의 '세트' 정리
MenuDateParser      API 날짜의 선택적 파싱
MenuClassifier      일반/한정/분류 불가 판정
MenuProcessor       원본 데이터를 출력 모델로 가공
ConsoleReporter     분류별 콘솔 출력과 이름 충돌 표시
CsvMenuWriter       UTF-8 CSV 저장
Main                실행 옵션과 전체 흐름 조립
```

사이트 응답 형식이나 접근 정책은 바뀔 수 있습니다. 이 프로그램은 공개 응답만 요청하며,
로그인·CAPTCHA·속도 제한 등의 접근 제한을 우회하지 않습니다.
