type combination =
    Combination
  | NoCombination of Parameters.ensemble_group_selection
type union = Union | NoUnionCommonHarmony | NoUnionPerLayer
type note_mode = PerChord | PerNote
type duration_mode =
    DurIndependent of note_mode
  | DurEqualsEntry
  | DurShorterThanEntry of note_mode
type structure_formula = {
  seed : int;
  variant_duration : float;
  n_variants : int;
  instr_list : Parameters.instrument Parameters.parameter_list;
  instr_table : Parameters.ptable;
  number_of_instrument_groups : int;
  instr_ensemble_group_selection : Parameters.ensemble_group_selection;
  ed_list : Parameters.entrydelay Parameters.parameter_list;
  ed_table : Parameters.ptable;
  dur_list : Parameters.duration Parameters.parameter_list;
  dur_table : Parameters.ptable;
  duration_combination : combination;
  duration_relation_mode : duration_mode;
  duration_principle : Selection.selection_principle;
  perf_list : Parameters.Performance.t Parameters.parameter_list;
  performance_table : Parameters.ptable;
  dyn_list : Parameters.Dynamic.t Parameters.parameter_list;
  dynamics_table : Parameters.ptable;
  instrument_principle : Selection.selection_principle;
  entrydelay_principle : Selection.selection_principle;
  entrydelay_combination : combination;
  performance_principle : Selection.selection_principle;
  performance_combination : combination;
  performance_mode : note_mode;
  dynamics_principle : Selection.selection_principle;
  dynamics_combination : combination;
  dynamics_mode : note_mode;
  reg_list : Parameters.register Parameters.parameter_list;
  register_table : Parameters.ptable;
  register_principle : Selection.selection_principle;
  register_combination : combination;
  register_mode : note_mode;
  harmony : Parameters.harmony_principle;
  tr : int;
  union : union;
  density : Parameters.vertical_density;
  hierarchy : Parameters.hierarchy;
  rest_list : Parameters.duration Parameters.parameter_list;
  rest_table : Parameters.ptable;
  rest_combination : combination;
  rest_principle : Selection.selection_principle;
  rest_mode : Parameters.rest_mode;
}
module Parse :
  sig
    val ( let* ) :
      ('a, 'b) result -> ('a -> ('c, 'b) result) -> ('c, 'b) result
    val fail : string -> ('a, Parameters.problem list) result
    val lift : ('a, 'b) result -> ('a, 'b list) result
    val in_loc :
      Parameters.location ->
      ('a, Parameters.problem list) result ->
      ('a, Parameters.diagnostic list * 'b list) result
    val sexp_to_string : Sexp.t -> string
    val require_float :
      Sexp.t -> (float, Parameters.problem list) result
    val require_int :
      Sexp.t -> (int, Parameters.problem list) result
    val require_atom :
      Sexp.t -> (string, Parameters.problem list) result
    val sequence : ('a, 'b) result list -> ('a list, 'b) result
    val parse_atoms :
      Sexp.t list -> (string list, Parameters.problem list) result
    val require_field :
      string ->
      Sexp.t list ->
      (Sexp.t list, Parameters.problem list) result
    val optional_field :
      string ->
      default:'a ->
      Sexp.t list ->
      (Sexp.t list -> ('a, Parameters.problem list) result) ->
      ('a, Parameters.problem list) result
    val parse_table :
      Sexp.t list ->
      (Parameters.ptable, Parameters.problem list) result
    val resolve_index_or_name :
      (string -> Parameters.problem) ->
      string list ->
      Sexp.t -> (int, Parameters.problem list) result
    val resolve_index_or_float :
      (string -> Parameters.problem) ->
      Float.t list ->
      Sexp.t -> (int, Parameters.problem list) result
    val parse_named_table :
      (string -> Parameters.problem) ->
      string list ->
      Sexp.t list ->
      (Parameters.ptable, Parameters.problem list) result
    val parse_note_mode :
      Sexp.t list -> (note_mode, Parameters.problem list) result
    val parse_duration_mode :
      Sexp.t list ->
      (duration_mode, Parameters.problem list) result
    val parse_rest_mode :
      Sexp.t list ->
      (Parameters.rest_mode, Parameters.problem list) result
    val parse_tendency_section :
      Sexp.t ->
      (Selection.tendency_section, Parameters.problem list) result
    val parse_group_selection :
      Sexp.t ->
      (Selection.group_selection, Parameters.problem list) result
    val parse_ensemble_group_selection :
      Sexp.t list ->
      (Parameters.ensemble_group_selection,
       Parameters.problem list)
      result
    val parse_combination :
      Sexp.t list -> (combination, Parameters.problem list) result
    val parse_principle :
      ?resolve_ratio_index:(Sexp.t ->
                            (int, Parameters.problem list) result) ->
      Sexp.t list ->
      (Selection.selection_principle, Parameters.problem list)
      result
    val parse_pitch_range_body :
      tr:int ->
      Sexp.t list ->
      ((Parameters.absolute_pitch * Parameters.absolute_pitch)
       option, Parameters.problem list)
      result
    val parse_instrument_pitch_range :
      tr:int ->
      Sexp.t list ->
      (Parameters.pitch_range, Parameters.problem list) result
    val parse_register_entry :
      tr:int ->
      Sexp.t ->
      (Parameters.register, Parameters.problem list) result
    val parse_row_item :
      Sexp.t -> (int option, Parameters.problem list) result
    val parse_chord_entry :
      Sexp.t -> (int option list, Parameters.problem list) result
    val parse_chord_transposition :
      tr:int ->
      Sexp.t list ->
      (Parameters.chord_transposition, Parameters.problem list)
      result
    val parse_interval_matrix :
      tr:int ->
      Sexp.t list ->
      (Parameters.interval_matrix, Parameters.problem list) result
    val parse_instrument :
      tr:int ->
      int ->
      Sexp.t ->
      (Parameters.instrument, Parameters.diagnostic list * 'a list)
      result
    val parse_density :
      Sexp.t list ->
      (Parameters.vertical_density, Parameters.problem list) result
    val parse_hierarchy_elem :
      string ->
      (Parameters.hierarchy_elem, Parameters.problem list) result
    val of_sexp :
      Sexp.t list ->
      (structure_formula * Parameters.diagnostic list,
       Parameters.diagnostic list * Parameters.diagnostic list)
      result
    val read_file :
      string ->
      (structure_formula * Parameters.diagnostic list,
       Parameters.diagnostic list * Parameters.diagnostic list)
      result
  end
