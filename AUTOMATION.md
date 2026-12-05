# 메뉴 수집 자동화

`scripts\collect-menus.ps1`은 맥도날드, 버거킹, 롯데리아 메뉴 수집기를 순서대로 실행하고,
실행 시각별 CSV와 로그를 생성한다. 스크립트에는 실행 시각이 정해져 있지 않다.
Windows 작업 스케줄러에서 원하는 시각과 반복 주기를 지정한다.

수집이 끝나면 신메뉴 감지도 함께 실행된다. 맥도날드와 버거킹은 메뉴 이름을 장기 기록하여 일시 품절 후
재등장한 메뉴를 제외하고, 처음 본 이름 중 출시일이 최근 45일 이내인 메뉴를 신메뉴로
판정한다. 출시일 정보가 없는 새 이름은 누락 방지를 위해 신메뉴 후보로 포함한다.
버거킹처럼 같은 이름의 단품/세트가 여러 행으로 존재하는 경우에는 한 메뉴로 합친다.
롯데리아는 상품 ID를 기록하고 `newTag=Y`인 메뉴만 신메뉴 후보로 삼는다. 기존 상품에
`NEW` 배지가 처음 붙어도 후보에 넣는다. `BEST` 등 다른 배지와 이미지 경로 날짜는
신메뉴 판정에 사용하지 않는다.

텔레그램 알림은 여러 메뉴를 한 메시지로 묶고 하루에 최대 한 번만 보낸다. 이미 그날
알림을 보낸 뒤 발견된 메뉴는 `state`에 보관했다가 다음 날 메시지에 포함한다. 전송이
실패해도 후보를 지우지 않고 다음 실행에서 재시도한다.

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
artifacts\yyyy-MM-dd\HHmmss-fff\lotteria-menu.csv
artifacts\yyyy-MM-dd\HHmmss-fff\ending-soon-menus.csv
artifacts\latest\mcdonalds-menu.csv
artifacts\latest\burgerking-menu.csv
artifacts\latest\lotteria-menu.csv
artifacts\latest\ending-soon-menus.csv
logs\collect-yyyy-MM-dd-HHmmss-fff.log
state\known-menus.csv
state\pending-new-menus.csv
state\notification.json
state\ending-alerted.csv
```

시각별 폴더는 실행 이력을 보존한다. `artifacts\latest`에는 검증에 성공한 각 수집기의
가장 최근 CSV만 저장된다. 한 수집기가 실패해도 다른 수집기는 계속 실행되며, 하나라도
실패하면 스크립트 종료 코드는 `1`이 된다.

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
  -File ".\scripts\tests\new-menu-alert.tests.ps1"
```

