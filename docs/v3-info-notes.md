# V3 정보 표시와 월 누적 전력량

## 배경
태양광 발전기(PMM-300Z2)는 원래 시하스 V3 드라이버의 프로필 `sihas-energy-pmm2-plus-produced`로 표시되던 기기다.
이 드라이버(공식 포크)로 바꾸면서 공식 프로필 `power-meter-consumption-report-sihas`가 적용되어 누적 계량 정보만 남았다.
V3 프로필이 가진 정보: 전력, 누적량, 전압, 전류, 주파수, 역률, 온도, 전력량 보고, 펌웨어 업데이트, 그리고 `produced`(에너지 생산량) 컴포넌트의 누적량.

## 기기에서 확인한 값과 배율 (2026-10-18, 허브 로그에서 기기에게 직접 읽기 요청)
| 항목 | Zigbee | 배율 | 확인한 값 |
|---|---|---|---|
| 전압 | ElectricalMeasurement `RMSVoltage` 0x0505 | 나누기 10 (`ACVoltageDivisor`=10) | 0x088A -> 218.6 V |
| 전류 | `RMSCurrent` 0x0508 | 나누기 100 (`ACCurrentDivisor`=100) | 0x0008 -> 0.08 A |
| 전력 | `ActivePower` 0x050B | 곱 1, 나누기 1 | 0 W |
| 주파수 | `ACFrequency` 0x0300 | 나누기 10 (기기가 배율 속성을 지원하지 않음, V3 표시값으로 확인) | 0x0259 -> 60.1 Hz |
| 역률 | `PowerFactor` 0x0510 (Int8) | 그대로 % | 2 |
| 온도 | TemperatureMeasurement `MeasuredValue` 0x0000 | 나누기 100 | 2423 -> 24.2 C |
| 소비 누적 | SimpleMetering `CurrentSummationDelivered` 0x0000 | 나누기 1000 | 5706.713 kWh |

- 역방향(생산) 누적 `SimpleMetering 0x0001`은 기기가 지원하지만 이 기기에서는 0이라(CT 방향이 자동이면 모두 양수로 처리) 쓰지 않기로 했다. 대신 아래 월 누적 전력량을 쓴다.
- 기기는 전압, 역률, 온도, 주파수를 스스로 보고한다. 전류와 생산량은 보고가 없어도 2분마다 읽어서 갱신한다.

## 구현
- 프로필 `profiles/sihas-solar-monthly-v2.yml`: V3와 같은 기능 구성(`afterguide46998.frequencyMeasurement`, `afterguide46998.powerfactorMeasurement` 커스텀 기능 포함)에 `monthly`(월 누적 전력량) 컴포넌트. 커스텀 기능이 포함된 프로필 업로드가 허용되는 것을 확인했다. 이미 올라간 드라이버의 프로필 이름이 바뀌면 새 이름으로 올리고 기기를 `try_update_metadata`로 옮긴다.
- `fingerprints.yml`: PMM-300Z2만 새 프로필로 연결 (Z1, Z3는 기존 그대로).
- `src/shinasystems/v3_info.lua`: 값 처리, 배율, 2분 주기 읽기, 이미 등록된 기기를 한 번 새 프로필로 바꾸기(`try_update_metadata`).
- 안전장치: 프로필에 기능이 없거나 `monthly` 컴포넌트가 없으면 이벤트를 내지 않는다.
- 로컬 시험(가짜 기기)과 허브 배포 후 기기 상태로 확인했다. 전압 218.2 V, 전류 0.08 A, 주파수 60.1 Hz, 역률 2 %, 온도 24.2 C.

## 월 누적 전력량 (`monthly` 컴포넌트, energyMeter, kWh)
- 값 = 소비 누적량(`CurrentSummationDelivered`, 이 기기에서는 태양광 총 발전량) - 이번 달 시작 시점의 누적량. 달은 한국 시간(UTC+9) 기준.
- 달이 바뀌면 직전에 본 누적값을 새 시작값으로 삼고 0부터 다시 센다. 밤에는 발전이 없어 직전 값이 자정 값과 같다.
- 처음 켠 달(2026년 10월)은 켠 시점(2026-10-18 13:17, 5706.714 kWh)부터 센다. SmartThings 이력은 약 7일만 보관되어 10월 1일 값을 가져올 수 없었다.
- 저장: 월과 시작값은 바뀔 때마다, 마지막 누적값은 30분마다 저장한다(나머지는 메모리). 드라이버가 재시작되어도 이어서 센다.
- 누적량이 시작값보다 작아지면(기기 초기화) 그 값을 새 시작값으로 삼아 0부터 다시 센다.
- 보고가 없어도 2분마다 누적량을 읽어 갱신한다.
- 로컬 시험 36개 항목(달 경계 23:59:59와 00:00:00 KST, 연말, 재시작, 기기 초기화, 컴포넌트 없음)을 통과했다.

## CT 방향과 생산 누적 (2026-12-12)
- 번호 출처: Zigbee2MQTT `zigbee-herdsman-converters` `src/devices/shinasystem.ts` (PMM-300Z2, 펌웨어 8 이상).
  - CT 방향: SimpleMetering **0x9001** (0=Auto: 모두 양수, 생산 누적 없음 / 1=Manual(정방향) / 2=Manual(역방향)). Manual이면 전력이 ±로 나오고 생산 누적이 쌓인다.
  - 생산 누적: SimpleMetering 0x0001 `CurrentSummationReceived`, 나누기 1000. 기기가 보고하지 않아 2분마다 읽는다.
- 드라이버: 시작할 때 CT 방향과 펌웨어(Basic 0x0001 ApplicationVersion)를 읽어 로그에 남기고, 2분마다 생산 누적을 읽는다. 화면(프로필)은 바꾸지 않고 HA로만 보낸다(`produced`, `ct`, `fw`).
- 확인한 값: 전체 전기 모니터 Manual(Reverse), 펌웨어 10, 수전 누적 6494.272 kWh, 생산(역송) 누적 2581.296 kWh / 전기차 충전기 Auto, 펌웨어 10 / 태양광 발전기 펌웨어 10.
- 공식 SmartThings `zigbee-power-meter`의 시하스 코드는 포크(2026-10-18) 이후 바뀐 것이 없다(2026-12-12 비교).

## 구현하지 않은 것 (V3 프로필에는 있었음)
- 설정 3개: 소비 누적 리셋, 생산 누적 리셋, CT 설치 방향 변경. 리셋 속성 번호는 모른다. CT 방향은 0x9001로 읽기만 한다(쓰기는 넣지 않음). 월 누적은 CT 방향과 무관하게 동작한다.

## 프로필 이름표(라벨)를 바꿀 때 (2026-10-18)
- 같은 프로필 이름으로 내용(컴포넌트 이름표)만 바꿔 올려도 **이미 등록된 기기에는 반영되지 않는다.** 새 프로필 이름으로 올려야 한다.
- 그래서 `sihas-solar-monthly`(월 누적 생산량)를 `sihas-solar-monthly-v2`(월 누적 전력량)로 바꿨다. 코드는 프로필 이름마다 기기를 한 번씩 옮긴다 (저장 필드 `profile_requested:<프로필 이름>`). 이름을 바꿔 다시 올리면 자동으로 옮겨진다.
- 이전 프로필(`sihas-solar-v3`, `sihas-solar-monthly`)은 쓰는 기기가 없다. 드라이버 패키지가 관리하는 프로필이라 CLI 프로필 목록에는 나오지 않아 지우지 못했고, 두어도 영향이 없다.

## 화면 순서 변경: 프로필 sihas-meter-v3 (2026-12-12)
- 순서(사용자 요청): main(전력, 월 누적 전력량) → export "역송 월 누적" → temp "온도" → detail "상세 정보"(누적 전력량, 전압, 전류, 주파수, 역률).
- SmartThings 앱은 컴포넌트를 접지 않는다(펼친 채로 아래에 묶여 보임). 확인함.
- main 의 energyMeter 는 월 누적 전력량. 에너지 탭용 powerConsumptionReport 는 그대로 main 에서 전체 누적으로 계산한다.
- 역송 월 누적: 생산 누적(0x0001) - 이번 달 시작값. 저장 필드 export_monthly_* (소비는 monthly_*). Auto 기기는 0.
- 전체 전기 모니터·전기차 충전기의 월 누적과 모든 기기의 역송 월 누적은 2026-12-12부터 셌다(12월은 부분 값).
- 이전 프로필(monthly 컴포넌트)도 동작하도록 emit_to 가 컴포넌트가 없으면 main 으로 보낸다. 로컬 시험 51개 통과.
