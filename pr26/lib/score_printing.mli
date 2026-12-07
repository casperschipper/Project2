module Table :
  sig
    val column_widths : string list list -> int list
    val render_row : int list -> string list -> string
  end
val write_notes_score :
  string ->
  Parameters.instrument list ->
  Score_generation.entry list list -> unit
val write_entries_score :
  string ->
  Parameters.instrument list ->
  density:Parameters.vertical_density ->
  Score_generation.entry list list -> unit
val print_layers :
  Parameters.instrument list ->
  Score_generation.entry list list -> unit
