-- HA 전송 본문 시험: cd drivers/solar-power-meter && lua ../../tests/test_ha.lua
package.path = "src/?.lua;" .. package.path
package.loaded["st.capabilities"] = {}
package.loaded["cosock"] = {asyncify = function() return {} end}
package.loaded["log"] = {info = print, warn = print}
package.loaded["ltn12"] = {}
package.loaded["ha_config"] = {url = "http://x/api/webhook/test"}
local ha = require "ha"
local fails = 0
local function check(got, want)
  if got ~= want then fails = fails + 1; print("실패\n  받음: " .. got .. "\n  기대: " .. want) end
end
check(ha.build_body("전체 전기 모니터", "id1", -1250, 1234.5678, 12.3),
  '{"name":"전체 전기 모니터","id":"id1","power":-1250,"energy":1234.568,"monthly":12.3,"produced":null,"ct":null,"fw":null,"export_monthly":null}')
check(ha.build_body("태양광 발전기", "id2", 0, nil, nil),
  '{"name":"태양광 발전기","id":"id2","power":0,"energy":null,"monthly":null,"produced":null,"ct":null,"fw":null,"export_monthly":null}')
check(ha.build_body('a"b\\c', "id3", 100, 0.0004, 10),
  '{"name":"a\\"b\\\\c","id":"id3","power":100,"energy":0,"monthly":10,"produced":null,"ct":null,"fw":null,"export_monthly":null}')
check(ha.build_body("x", "y", 0/0, math.huge, 2500.0),
  '{"name":"x","id":"y","power":null,"energy":null,"monthly":2500,"produced":null,"ct":null,"fw":null,"export_monthly":null}')
check(ha.build_body("전체 전기 모니터", "id1", -800, 6494.2, 50, 321.0006, "Manual(Forward)", 9),
  '{"name":"전체 전기 모니터","id":"id1","power":-800,"energy":6494.2,"monthly":50,"produced":321.001,"ct":"Manual(Forward)","fw":9,"export_monthly":null}')
check(tostring(ha.URL), "http://x/api/webhook/test")
print(fails == 0 and "모두 통과" or (fails .. "개 실패"))
