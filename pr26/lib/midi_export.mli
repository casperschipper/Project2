type tempo = { bpm : float; beats_per_measure : int; beat_unit : int; }
val write_layer_midi :
  ?tempo:tempo ->
  tr:int -> string -> Score_generation.entry list -> unit
val write_layers_midi :
  ?tempo:tempo ->
  prefix:string -> tr:int -> Score_generation.entry list list -> unit
val playback_json :
  tr:int ->
  instrs:Parameters.instr list ->
  Score_generation.entry list list list -> string
