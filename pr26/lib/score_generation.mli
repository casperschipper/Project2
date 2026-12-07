type note_diagnostics = {
  duration_ok : bool;
  pitch_ok : bool;
  harmony_matrix_ok : bool;
  instrument_repeated : bool;
}
type note = {
  time : float;
  instrument : Parameters.instr;
  performance : Parameters.Performance.t;
  dynamic : Parameters.Dynamic.t;
  duration : Parameters.duration;
  pitch : Parameters.pitch;
  diagnostics : note_diagnostics;
  id : Debug_log.note_id;
}
type entry = {
  time : float;
  entrydelay : float;
  notes : note list;
  instrument : Parameters.instr option;
  performance : Parameters.Performance.t option;
  dynamic : Parameters.Dynamic.t option;
  duration : Parameters.duration option;
  pitch : Parameters.pitch option;
  is_rest : bool;
  id : Debug_log.entry_id;
}
val ensemble_values_union :
  'a Parameters.ensemble -> 'a Parameters.element Array.t
type 'a note_value = Shared of 'a | PerNote of 'a list
type proto = {
  entrydelay : Parameters.entrydelay option;
  instrument : Parameters.instrument option;
  nr_of_notes : int option;
  performance : Parameters.Performance.t note_value option;
  dynamic : Parameters.Dynamic.t note_value option;
  duration : Parameters.duration note_value option;
  duration_ok : bool note_value option;
  register : Parameters.register note_value option;
  register_ok : bool note_value option;
  harmony : Parameters.row_value note_value option;
  harmony_ok : bool note_value option;
  harmony_matrix_ok : bool note_value option;
  instrument_repeated : bool;
}
type interval_phase =
    NotStarted
  | HaveTone of Parameters.step
  | HaveTransition of Parameters.step * int
type har_state_t =
    HarRow of Parameters.row_value Seq.t
  | HarInterval of { tr : int; matrix : Parameters.interval_matrix;
      forbidden : Parameters.step list; phase : interval_phase;
      seen_since_reset : Parameters.Pitch_set.t;
    }
  | HarChord of { tr : int; table : Parameters.chord array;
      order_state : Parameters.chord Observable_selection.sel_state;
      cumulative : int; drawn_since_pass : int; trans_intervals : int Seq.t;
    }
type continuing_state = {
  instr_state :
    Parameters.instrument Observable_selection.sel_state;
  ed_state : Parameters.entrydelay Observable_selection.sel_state;
  perf_state :
    Parameters.Performance.t Observable_selection.sel_state;
  dyn_state : Parameters.Dynamic.t Observable_selection.sel_state;
  dur_state : Parameters.duration Observable_selection.sel_state;
  reg_state : Parameters.register Observable_selection.sel_state;
  har_state : har_state_t;
  rest_state : Parameters.duration Observable_selection.sel_state;
  rest_last_arr : Parameters.duration Parameters.element array;
  instr_arr : Parameters.instrument array;
  instr_last_arr : Parameters.instrument Parameters.element array;
  ed_last_arr : Parameters.entrydelay Parameters.element array;
  perf_last_arr : Parameters.Performance.t Parameters.element array;
  dyn_last_arr : Parameters.Dynamic.t Parameters.element array;
  dur_last_arr : Parameters.duration Parameters.element array;
  reg_last_arr : Parameters.register Parameters.element array;
}
val initial_har_state :
  tr:int -> Parameters.harmony_principle -> har_state_t
val duration_range_ok :
  Parameters.allowed_durations -> Parameters.duration -> bool
val chord_next :
  ?ctx:Debug_log.context ->
  har_state_t -> Parameters.chord * har_state_t
type modes = {
  perf_mode : Structure_formula.note_mode;
  dyn_mode : Structure_formula.note_mode;
  dur_relation : Structure_formula.duration_mode;
  reg_mode : Structure_formula.note_mode;
}
type chord_recipe = {
  shared_timing : Parameters.hierarchy;
  per_instrument : Parameters.hierarchy;
}
type segment = {
  seg_target : int;
  seg_harmony_seed : Parameters.row_value note_value option;
}
val uniform_value : ('a -> 'b) -> 'a list -> 'b option
type timed_group = {
  layer_idx : int;
  layer_seq : int;
  debug_seq : Debug_log.entry_seq;
  start_time : float;
  delay : Parameters.entrydelay;
  protos : proto list;
}
type rest_target = { time : float; sustain_until : float; }
type rest_insertion = {
  before_index : int;
  rest_time : float;
  rest_duration : float;
}
val compute_rest_insertions :
  variant:int ->
  layer:int ->
  variant_duration:float ->
  rest_mode:Parameters.rest_mode ->
  targets:rest_target array ->
  Parameters.duration Observable_selection.sel_state ->
  rest_insertion list *
  Parameters.duration Observable_selection.sel_state
type layer_input = {
  instruments : Parameters.instrument Parameters.element array;
  entrydelays : Parameters.entrydelay Parameters.element array;
  performances : Parameters.Performance.t Parameters.element array;
  dynamics : Parameters.Dynamic.t Parameters.element array;
  durations : Parameters.duration Parameters.element array;
  registers : Parameters.register Parameters.element array;
  rests : Parameters.duration Parameters.element array;
}
val build_score :
  Structure_formula.structure_formula -> entry list list list
val count_interval_restrictions_too_strict : entry list list list -> int
