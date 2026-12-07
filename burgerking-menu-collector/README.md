# 버거킹 메뉴 수집기

Java 17로 버거킹 메뉴 페이지가 사용하는 JSON 응답을 읽어 메뉴를 콘솔과 CSV로 출력하는 학습용 프로젝트입니다. 상위 디렉터리의 기존 맥도날드 프로젝트와 빌드 및 소스가 완전히 분리되어 있습니다.

## 실행

Windows PowerShell:

```powershell
cd burgerking-menu-collector
.\gradlew.bat test
.\gradlew.bat run
```

macOS/Linux:

```bash
cd burgerking-menu-collector
./gradlew test
./gradlew run
```

기본 CSV 경로는 `data/burgerking-menu.csv`입니다. 경로와 메뉴 JSON 엔드포인트는 실행 옵션으로 바꿀 수 있습니다.

```powershell
.\gradlew.bat run --args="--output data/my-menu.csv"
.\gradlew.bat run --args="--endpoint https://example.com/menu.json --output data/my-menu.csv"
```

## 핵심 동작

1. 메뉴 페이지가 사용하는 JSON 요청 형식으로 데이터를 가져옵니다. 기본 엔드포인트 식별자는 서버의 현재 구현 세부사항일 뿐이므로 `--endpoint`로 교체할 수 있습니다.
2. `body.allMenuList[].menuInfo[]`에서 `menuCd`, `menuNm`, `menuImgPath`, `menuFlagList`의 NEW 태그를 읽습니다. `올데이스낵&올데이킹`(`K200016`), `사이드`(`K200010`), `음료&디저트`(`K200020`)는 카테고리 코드·이름으로 제외합니다. 제외 카테고리의 메뉴 코드나 정규화 이름이 추천메뉴 등 다른 카테고리에 중복 등장해도 수집하지 않습니다. 일반 CSV와 원본 CSV 모두 제외합니다.
3. `(L)`이 붙은 라지 변형은 수집 처리와 CSV 저장 대상에서 제외합니다. 이름 끝의 `세트` 또는 `라지세트`를 제거하고, Unicode NFKC 정규화·공백 제거·소문자 변환으로 만든 `menuKey` 기준으로 같은 메뉴를 한 행으로 합칩니다. `(R)`·더블 등 상품 구분은 유지합니다. 대표 코드와 표시명은 단품을 우선하고, 같은 조건에서는 메뉴코드 순으로 고르므로 응답 순서가 바뀌어도 동일합니다.
4. 이미지 URL의 `YYYY/MM/DD`를 파싱합니다. 실행일을 포함한 최근 60일 이내는 `신메뉴`, 60일 초과는 `기본메뉴`, 날짜가 없거나 잘못됐거나 미래이면 `날짜확인불가`로 분류합니다.
5. 합친 메뉴의 이미지와 날짜는 가장 최신 날짜의 원본에서 가져오고, NEW 태그는 원본 중 하나라도 있으면 `Y`로 기록합니다. 태그 자체는 날짜 분류에 사용하지 않습니다.
6. 결과를 콘솔에 표시하고 UTF-8 CSV로 저장합니다. `menuCd`는 대표 코드이며, `(L)` 제외 규칙을 적용한 원본 코드·이름·이미지·NEW 태그는 같은 디렉터리의 `burgerking-menu-raw.csv`에 별도로 보존합니다. 사용자 지정 출력명에도 `-raw`가 붙습니다. 기존 CSV를 사후 수정하지 않고, 다음 수집에서 새 CSV를 만들 때부터 적용합니다.

이미지 URL 날짜는 실제 출시일이 아닐 수 있으므로 결과는 참고용입니다. 공식 사이트의 요청 방식이나 응답 구조가 바뀌면 `--endpoint` 또는 클라이언트/파서 코드를 조정해야 합니다. 접근 제한 우회, 대량 요청, 숨은 API 탐색은 하지 않습니다.

## 테스트 범위

- JSON 계층 및 NEW 태그 파싱
- 이미지 경로 날짜 파싱과 잘못된 날짜 처리
- 60일 경계 분류
- 메뉴 식별 키 중복 제거, 구성·크기 보존, 날짜·NEW 태그 병합과 응답 순서 독립성
- 원본 CSV에 모든 코드와 원래 메뉴명 보존
- CSV UTF-8 출력과 특수문자 이스케이프
