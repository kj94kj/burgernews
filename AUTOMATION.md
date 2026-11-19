# 메뉴 수집 자동화

`scripts\collect-menus.ps1`은 맥도날드와 버거킹 메뉴 수집기를 순서대로 실행하고,
실행 시각별 CSV와 로그를 생성한다. 스크립트에는 실행 시각이 정해져 있지 않다.
Windows 작업 스케줄러에서 원하는 시각과 반복 주기를 지정한다.

## 1. 최초 실행 준비

Java 17 이상이 필요하다.

맥도날드 수집기는 실행 JAR을 만든다. 소스를 변경했을 때도 이 명령으로 다시 빌드한다.

```powershell
cd C:\Users\a394550030\Documents\ChatGPT\버거뉴스\mcdonalds-menu-collector
mvn test package
```

`mvn` 명령을 찾지 못하면 Maven 3.9 이상을 설치해 PATH에 추가해야 한다. 이미 만들어진
JAR을 정기 실행하는 동안에는 Maven이 필요하지 않으며, 소스를 다시 빌드할 때만 필요하다.

버거킹 수집기는 작업 스케줄러에서 Gradle을 매번 실행하지 않도록 배포본을 한 번 만든다.
소스를 변경했을 때도 이 명령을 다시 실행한다.

```powershell
cd C:\Users\a394550030\Documents\ChatGPT\버거뉴스\burgerking-menu-collector
.\gradlew.bat test installDist
```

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

# 맥도날드 페이지 요청 간격 변경
.\scripts\collect-menus.ps1 -McDonaldsDelayMs 800
```

산출물은 다음 구조로 생성된다.

```text
artifacts\yyyy-MM-dd\HHmmss-fff\mcdonalds-menu.csv
artifacts\yyyy-MM-dd\HHmmss-fff\burgerking-menu.csv
artifacts\latest\mcdonalds-menu.csv
artifacts\latest\burgerking-menu.csv
logs\collect-yyyy-MM-dd-HHmmss-fff.log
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
  -Description '맥도날드와 버거킹 메뉴 CSV 정기 수집' `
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

