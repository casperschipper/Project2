type settings = { bpm : float; quantize : Quantize.settings; }
val quantize_layer :
  settings ->
  Score_generation.entry list -> Score_generation.entry list
val quantize_score :
  settings ->
  Score_generation.entry list list list ->
  Score_generation.entry list list list
