let goldenManual = #"""
  {"angles":[-15,-40,-20,-20,-30,-25,-10,-10,35,-15],"lampKeys":[{"key":"c","lamp":"amber"},\#
  {"key":"b","lamp":"violet"},\#
  {"key":"b","lamp":"teal"},\#
  {"key":"c","lamp":"rose"}],"level":"one","pulseCodes":[{"number":2,"pattern":["long","short","short"]},\#
  {"number":11,"pattern":["short","long","short"]},\#
  {"number":7,"pattern":["short","short","long"]},\#
  {"number":5,"pattern":["long","long","short"]},\#
  {"number":3,"pattern":["short","short","short"]},\#
  {"number":4,"pattern":["long","short","long"]}],"switchRules":[{"condition":{"position":{"_0":1,"_1":"red"}},"positions":[true,true,true,false,false]},\#
  {"condition":{"several":{"_0":"red"}},"positions":[false,false,true,true,false]},\#
  {"condition":{"position":{"_0":4,"_1":"blue"}},"positions":[false,false,false,true,false]},\#
  {"condition":{"position":{"_0":3,"_1":"red"}},"positions":[true,false,false,false,true]},\#
  {"condition":{"otherwise":{}},"positions":[false,true,false,true,false]}]}
  """#

let goldenManualChecksums: [UInt64] = [
  14_309_069_207_546_206_472,
  3_086_668_124_023_340_275,
  13_478_120_062_909_786_903,
  13_749_830_643_788_672_422,
  15_568_162_748_479_013_398,
  7_011_675_463_682_757_879,
  2_985_519_240_981_614_014,
  9_123_122_482_764_966_400,
  15_745_944_208_740_659_685,
  5_639_620_126_151_383_702,
  2_078_359_514_868_169_517,
  11_448_539_514_223_502_127,
]
