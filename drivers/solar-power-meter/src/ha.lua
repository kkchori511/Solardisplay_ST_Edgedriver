-- Home Assistant(맥미니)로 전력값을 보낸다. 집 안 HTTP라 SmartThings 클라우드 API(유료)를 쓰지 않는다.
-- 시하스 PMM-300Z2 모든 기기(전체 전기 모니터, 태양광 발전기, 전기차 충전기)에서 15초마다 clock 타이머가 부른다.
-- 보내는 값: {"name": 기기 이름, "id": 기기 ID, "power": W, "energy": 소비 누적 kWh, "monthly": 월 누적 kWh,
--             "produced": 생산(역방향) 누적 kWh, "ct": CT 방향, "fw": 펌웨어, "export_monthly": 역송 월 누적 kWh}
--             (없는 값은 null). 화면 배치와 상관없이 드라이버가 저장한 값(필드)을 먼저 쓴다.
-- HA 쪽은 name 으로 기기를 구분한다 (맥미니 HA config/packages/sihas.yaml).
-- 주소(웹훅 ID 포함)는 커밋하지 않는 ha_config.lua 에 둔다. 파일이 없으면 보내지 않는다.

local capabilities = require "st.capabilities"
local cosock = require "cosock"
local log = require "log"
local http = cosock.asyncify "socket.http"
local ltn12 = require "ltn12"

http.TIMEOUT = 3

local ha = {}

local ok_cfg, cfg = pcall(require, "ha_config")
ha.URL = ok_cfg and type(cfg) == "table" and cfg.url or nil

local COUNT_FIELD = "ha_push_count"

-- 숫자를 JSON 숫자로 (소수 3자리, 끝의 0 제거). 숫자가 아니면 null
local function num(v)
  if type(v) ~= "number" or v ~= v or v == math.huge or v == -math.huge then return "null" end
  local t = string.format("%.3f", v):gsub("0+$", "")
  t = t:gsub("%.$", "")
  if t == "-0" then t = "0" end
  return t
end

-- 문자열을 JSON 문자열 안에 넣을 수 있게
local function str(s)
  s = tostring(s or "")
  s = s:gsub("\\", "\\\\")
  s = s:gsub('"', '\\"')
  s = s:gsub("%c", " ")
  return s
end

-- 순수 함수: 본문 JSON (tests/test_ha.lua 에서 시험)
function ha.build_body(name, id, power, energy, monthly, produced, ct, fw, export_monthly)
  return string.format('{"name":"%s","id":"%s","power":%s,"energy":%s,"monthly":%s,"produced":%s,"ct":%s,"fw":%s,"export_monthly":%s}',
    str(name), str(id), num(power), num(energy), num(monthly), num(produced),
    ct == nil and "null" or ('"' .. str(ct) .. '"'), num(fw), num(export_monthly))
end

local function latest(device, component, cap, attr)
  local ok, v = pcall(function() return device:get_latest_state(component, cap.ID, attr) end)
  if ok then return v end
  return nil
end

function ha.push(device)
  if ha.URL == nil then return end
  local power = latest(device, "main", capabilities.powerMeter, capabilities.powerMeter.power.NAME)
  if type(power) ~= "number" then return end
  local energy = device:get_field("total_kwh")
    or latest(device, "detail", capabilities.energyMeter, capabilities.energyMeter.energy.NAME)
  local monthly = device:get_field("monthly_kwh")
  local body = ha.build_body(device.label, device.id, power, energy, monthly,
    device:get_field("produced_kwh"), device:get_field("ct_direction"), device:get_field("app_version"),
    device:get_field("export_monthly_kwh"))
  local response = {}
  local ok, code = http.request({
    url = ha.URL,
    method = "POST",
    headers = {["Content-Type"] = "application/json", ["Content-Length"] = #body},
    source = ltn12.source.string(body),
    sink = ltn12.sink.table(response),
  })
  local count = (device:get_field(COUNT_FIELD) or 0) + 1
  device:set_field(COUNT_FIELD, count, {persist = false})
  if ok == nil or code ~= 200 then
    -- 실패는 처음과 20번(약 5분)마다만 남긴다
    if count == 1 or count % 20 == 0 then
      log.warn(string.format("HA 전송 실패 (%s): ok=%s code=%s", tostring(device.label), tostring(ok), tostring(code)))
    end
  elseif count == 1 or count % 240 == 0 then
    log.info(string.format("HA 전송 성공 #%d: %s", count, body))
  end
end

return ha
