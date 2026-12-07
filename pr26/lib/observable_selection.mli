type 'a sel_state =
    SAlea of 'a Selection.alea_state
  | SSeries of 'a Selection.series_state
  | SRatio of 'a Selection.ratio_state
  | SGroup of 'a Selection.group_state
  | STendency of 'a Selection.tendency_state
  | SSequence of 'a Selection.sequence_state
val sel_init :
  Selection.selection_principle ->
  int -> 'a Parameters.element array -> 'a sel_state
val sel_draw :
  ?ctx:Debug_log.context ->
  ?to_string:('a -> string) -> 'a sel_state -> 'a * 'a sel_state
val sel_draw_n :
  int ->
  Selection.selection_principle ->
  'a Parameters.element array -> 'a list
val sel_sample :
  ?ctx:Debug_log.context ->
  ?to_string:('a -> string) -> 'a sel_state -> 'a * 'a sel_state
val sel_advance_window : 'a sel_state -> 'a sel_state
val sel_sample_pred_tagged :
  ?ctx:Debug_log.context ->
  ?to_string:('a -> string) ->
  ('a -> bool) ->
  'a sel_state -> 'a Selection.selection_result * 'a sel_state
val sel_sample_pred :
  ?ctx:Debug_log.context ->
  ?to_string:('a -> string) ->
  ('a -> bool) -> 'a sel_state -> 'a * 'a sel_state
val result_ok : 'a Selection.selection_result -> bool
