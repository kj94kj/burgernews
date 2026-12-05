# 롯데리아 메뉴 수집기

Java 17과 Jsoup으로 [롯데잇츠 롯데리아 페이지](https://www.lotteeatz.com/brand/ria)의 HTML을 HTTP GET으로 읽습니다.
2026-12-06 실제 응답(HTTP 200)에서 `버거` 제목의 `.mn-section`과 그 안의 `.mn-card`를 확인했습니다.
추천메뉴 등 다른 카테고리는 수집하지 않습니다.

상품 ID는 `.mn-card-body`의 `id`, 상품명은 `.mn-card-name`, 가격은 `.mn-card-price`,
이미지 URL은 `.mn-card-img`의 `src`에서 읽습니다. 동일한 상품 ID는 한 번만 기록합니다.
`.mn-badge`의 표시 텍스트가 정확히 `NEW`인 상품만 `newTag=Y`로 저장합니다.
이미지 경로의 날짜는 출시일 또는 신메뉴 판정에 사용하지 않습니다.

## 실행

```powershell
cd lotteria-menu-collector
.\gradlew.bat test installDist
.\build\install\lotteria-menu-collector\bin\lotteria-menu-collector.bat
```

기본 CSV는 `data/lotteria-menu.csv`입니다. `--output data/other.csv`와
`--endpoint https://example.com/menu` 옵션을 사용할 수 있습니다.
CSV 열은 `menuCd,menuNm,price,menuImgPath,newTag`이며 가격은 페이지의 표시 문자열 그대로입니다.

상품 카드가 정상 수집되고 `NEW` 배지가 0개이면 성공(종료 코드 0)입니다.
HTTP 오류, 버거 카테고리/상품 카드 누락, 필수 상품 값 누락은 수집 실패(종료 코드 1)로 처리합니다.
입력 옵션 오류는 종료 코드 2입니다.

상위 디렉터리의 `scripts/collect-menus.ps1`에서 다른 브랜드 수집기와 함께 실행되며,
`scripts/NewMenuAlert.psm1`이 `newTag=Y`인 상품 ID를 텔레그램 알림 후보로 관리합니다.
첫 실행은 현재 메뉴를 기준선으로 저장하므로 알림을 보내지 않습니다.
