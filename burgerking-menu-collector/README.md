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
2. `body.allMenuList[].menuInfo[]`에서 `menuCd`, `menuNm`, `menuImgPath`, `menuFlagList`의 NEW 태그를 읽습니다.
3. 이름 끝의 `세트` 또는 `라지세트`를 제거하고, 최초 등장 항목을 유지하면서 `menuCd` 기준으로 중복 제거합니다.
4. 이미지 URL의 `YYYY/MM/DD`를 파싱합니다. 실행일을 포함한 최근 60일 이내는 `신메뉴`, 60일 초과는 `기본메뉴`, 날짜가 없거나 잘못됐거나 미래이면 `날짜확인불가`로 분류합니다.
5. `menuFlagList`의 NEW 태그는 `newTag` 참고 열에만 기록하며 분류에는 사용하지 않습니다.
6. 결과를 콘솔에 표시하고 UTF-8 CSV로 저장합니다.

이미지 URL 날짜는 실제 출시일이 아닐 수 있으므로 결과는 참고용입니다. 공식 사이트의 요청 방식이나 응답 구조가 바뀌면 `--endpoint` 또는 클라이언트/파서 코드를 조정해야 합니다. 접근 제한 우회, 대량 요청, 숨은 API 탐색은 하지 않습니다.

## 테스트 범위

- JSON 계층 및 NEW 태그 파싱
- 이미지 경로 날짜 파싱과 잘못된 날짜 처리
- 60일 경계 분류
- 메뉴명 정규화와 `menuCd` 중복 제거
- CSV UTF-8 출력과 특수문자 이스케이프
