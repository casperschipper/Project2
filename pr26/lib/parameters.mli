type ptable = Table of int Array.t Array.t
val count_rows : ptable -> int
type instr = InstrumentName of string
type entrydelay = Entrydelay of float
type duration = Duration of float
type rest_range_reason = RestRangeOutOfBounds | RestRangeMaxBelowMin
type rest_mode =
    RestOff
  | RestBeforeSoundEntry of { d1 : float; d2 : float; }
  | RestBeforeGeneralEntry of { d1 : float; d2 : float; }
type hierarchy_elem = Ins | Per | Dyn | Dur | Ent | Reg | Har
type hierarchy = hierarchy_elem list
type density_reason = DensityTooSmall | DensityMaxBelowMin
type duration_range_reason = DurationRangeNegative | DurationRangeMaxBelowMin
type problem =
    NegativeEntry of float
  | InvalidInstrumentName
  | InvalidChordSize
  | TableSizeMismatch of { instrument_rows : int; other_rows : int; }
  | InvalidDensity of density_reason
  | UnknownPerformance of string
  | UnknownDynamic of string
  | InvalidPitchRange
  | InvalidOctave of int
  | InvalidRegister
  | DuplicateHierarchy
  | IncompleteHierarchy of hierarchy_elem list
  | InstrumentDensityRequiresInsFirst
  | NegativeDuration of float
  | InvalidDurationRange of duration_range_reason
  | ParseError of string
  | RatioAllBlocked of { row : int list; }
  | PerNoteRequiresInsFirst
  | PerChordRequiresBeforeIns
  | InvalidTr of int
  | InvalidRelativePitch of { n : int; tr : int; }
  | InvalidTranspositionName of string
  | InvalidNVariants of int
  | InvalidIntervalMatrixSize of { rows : int; cols : int; expected : int; }
  | IntervalChordHasRepeatedAdjacentTone of int
  | InvalidIntervalNumber of { n : int; tr : int; }
  | DuplicateIntervalMatrixEntry of int
  | AllTonesForbidden of int
  | IntervalPrincipleName of string
  | IntervalMatrixRowHasNoSuccessor of int
  | EmptyChordTable
  | ChordTooLong of { len : int; tr : int; }
  | HarmonyRequiresHarFirst
  | ChordPrincipleDensityMismatch
  | IntervalRestrictionsTooStrict of int
  | HarmonyRequiresHarLast
  | ChordPrincipleCommonHarmonyMismatch
  | InvalidRestRange of rest_range_reason
val mk_hierarchy :
  hierarchy_elem list -> (hierarchy_elem list, problem) result
type key =
    KGlobal
  | KSeed
  | KVariantDuration
  | KInstrument
  | KInstrumentCount
  | KName
  | KChordsize
  | KPitchRange
  | KDurations
  | KList
  | KTable
  | KPrinciple
  | KCombination
  | KMode
  | KRelation
  | KRow
  | KEntrydelay
  | KDuration
  | KPerformance
  | KDynamics
  | KDensity
  | KHierarchy
  | KUnion
  | KRegister
  | KHarmony
  | KTr
  | KTransposition
  | KNVariants
  | KMatrix
  | KRows
  | KChord
  | KAdjacency
  | KForbiddenTones
  | KInvertMatrix
  | KOrder
  | KRest
  | KRestMode
type segment = Key of key | Index of int
type location = segment list
module Severity : sig type t = Error | Warning end
type diagnostic = {
  location : location;
  severity : Severity.t;
  problem : problem;
}
val key_to_string : key -> string
val print_diagnostics : string -> diagnostic list -> unit
val problem_id : problem -> string
val json_string : string -> string
val json_array : string list -> string
val json_obj : (string * string) list -> string
val json_of_diagnostics :
  ok:bool ->
  errors:diagnostic list ->
  warnings:diagnostic list -> extra:(string * string) list -> string
val entry_to_float : entrydelay -> float
val mk_instr : string -> (instr, problem) result
val mk_entrydelay : float -> (entrydelay, problem) result
val mk_duration : float -> (duration, problem) result
val mk_rest_before_sound_entry :
  d1:float -> d2:float -> (rest_mode, problem) result
val mk_rest_before_general_entry :
  d1:float -> d2:float -> (rest_mode, problem) result
type 'a parameter_list = ParameterList of 'a Array.t
type 'a element = { index : int; value : 'a; }
val value_from_element : 'a element -> 'a
val elements_of_array : 'a array -> 'a element array
type 'a group = EnsembleGroup of 'a element Array.t
val mk_par_list :
  ('a -> ('b, 'c) result) -> 'a list -> ('b parameter_list, 'c) result
type 'a indexed_ensemble_group =
    IndexedEnsembleGroup of { index : int; group : 'a group; }
val elements_from_indexed_ensemble :
  'a indexed_ensemble_group -> 'a element Array.t
type 'a ensemble =
    Ensemble of 'a indexed_ensemble_group list
  | SingleGroup of 'a indexed_ensemble_group
module Performance :
  sig
    type t = Performance of string
    val to_string : t -> string
    val of_string : string -> t
    val compare : t -> t -> int
  end
module Dynamic :
  sig
    type t = Dynamic of string
    val to_string : t -> string
    val of_string : string -> t
    val compare : t -> t -> int
  end
module Dynamic_modes :
  sig
    type elt = Dynamic.t
    type t = Set.Make(Dynamic).t
    val empty : t
    val add : elt -> t -> t
    val singleton : elt -> t
    val remove : elt -> t -> t
    val union : t -> t -> t
    val inter : t -> t -> t
    val disjoint : t -> t -> bool
    val diff : t -> t -> t
    val cardinal : t -> int
    val elements : t -> elt list
    val min_elt : t -> elt
    val min_elt_opt : t -> elt option
    val max_elt : t -> elt
    val max_elt_opt : t -> elt option
    val choose : t -> elt
    val choose_opt : t -> elt option
    val find : elt -> t -> elt
    val find_opt : elt -> t -> elt option
    val find_first : (elt -> bool) -> t -> elt
    val find_first_opt : (elt -> bool) -> t -> elt option
    val find_last : (elt -> bool) -> t -> elt
    val find_last_opt : (elt -> bool) -> t -> elt option
    val iter : (elt -> unit) -> t -> unit
    val fold : (elt -> 'acc -> 'acc) -> t -> 'acc -> 'acc
    val map : (elt -> elt) -> t -> t
    val filter : (elt -> bool) -> t -> t
    val filter_map : (elt -> elt option) -> t -> t
    val partition : (elt -> bool) -> t -> t * t
    val split : elt -> t -> t * bool * t
    val is_empty : t -> bool
    val mem : elt -> t -> bool
    val equal : t -> t -> bool
    val compare : t -> t -> int
    val subset : t -> t -> bool
    val for_all : (elt -> bool) -> t -> bool
    val exists : (elt -> bool) -> t -> bool
    val to_list : t -> elt list
    val of_list : elt list -> t
    val to_seq_from : elt -> t -> elt Seq.t
    val to_seq : t -> elt Seq.t
    val to_rev_seq : t -> elt Seq.t
    val add_seq : elt Seq.t -> t -> t
    val of_seq : elt Seq.t -> t
  end
module Performance_modes :
  sig
    type elt = Performance.t
    type t = Set.Make(Performance).t
    val empty : t
    val add : elt -> t -> t
    val singleton : elt -> t
    val remove : elt -> t -> t
    val union : t -> t -> t
    val inter : t -> t -> t
    val disjoint : t -> t -> bool
    val diff : t -> t -> t
    val cardinal : t -> int
    val elements : t -> elt list
    val min_elt : t -> elt
    val min_elt_opt : t -> elt option
    val max_elt : t -> elt
    val max_elt_opt : t -> elt option
    val choose : t -> elt
    val choose_opt : t -> elt option
    val find : elt -> t -> elt
    val find_opt : elt -> t -> elt option
    val find_first : (elt -> bool) -> t -> elt
    val find_first_opt : (elt -> bool) -> t -> elt option
    val find_last : (elt -> bool) -> t -> elt
    val find_last_opt : (elt -> bool) -> t -> elt option
    val iter : (elt -> unit) -> t -> unit
    val fold : (elt -> 'acc -> 'acc) -> t -> 'acc -> 'acc
    val map : (elt -> elt) -> t -> t
    val filter : (elt -> bool) -> t -> t
    val filter_map : (elt -> elt option) -> t -> t
    val partition : (elt -> bool) -> t -> t * t
    val split : elt -> t -> t * bool * t
    val is_empty : t -> bool
    val mem : elt -> t -> bool
    val equal : t -> t -> bool
    val compare : t -> t -> int
    val subset : t -> t -> bool
    val for_all : (elt -> bool) -> t -> bool
    val exists : (elt -> bool) -> t -> bool
    val to_list : t -> elt list
    val of_list : elt list -> t
    val to_seq_from : elt -> t -> elt Seq.t
    val to_seq : t -> elt Seq.t
    val to_rev_seq : t -> elt Seq.t
    val add_seq : elt Seq.t -> t -> t
    val of_seq : elt Seq.t -> t
  end
val of_nested_list : int list list -> ptable
type chordsize = Chordsize of { minsize : int; maxsize : int; }
val chordsize : int -> int -> (chordsize, problem) result
module Pitch_set :
  sig
    type elt = Int.t
    type t = Set.Make(Int).t
    val empty : t
    val add : elt -> t -> t
    val singleton : elt -> t
    val remove : elt -> t -> t
    val union : t -> t -> t
    val inter : t -> t -> t
    val disjoint : t -> t -> bool
    val diff : t -> t -> t
    val cardinal : t -> int
    val elements : t -> elt list
    val min_elt : t -> elt
    val min_elt_opt : t -> elt option
    val max_elt : t -> elt
    val max_elt_opt : t -> elt option
    val choose : t -> elt
    val choose_opt : t -> elt option
    val find : elt -> t -> elt
    val find_opt : elt -> t -> elt option
    val find_first : (elt -> bool) -> t -> elt
    val find_first_opt : (elt -> bool) -> t -> elt option
    val find_last : (elt -> bool) -> t -> elt
    val find_last_opt : (elt -> bool) -> t -> elt option
    val iter : (elt -> unit) -> t -> unit
    val fold : (elt -> 'acc -> 'acc) -> t -> 'acc -> 'acc
    val map : (elt -> elt) -> t -> t
    val filter : (elt -> bool) -> t -> t
    val filter_map : (elt -> elt option) -> t -> t
    val partition : (elt -> bool) -> t -> t * t
    val split : elt -> t -> t * bool * t
    val is_empty : t -> bool
    val mem : elt -> t -> bool
    val equal : t -> t -> bool
    val compare : t -> t -> int
    val subset : t -> t -> bool
    val for_all : (elt -> bool) -> t -> bool
    val exists : (elt -> bool) -> t -> bool
    val to_list : t -> elt list
    val of_list : elt list -> t
    val to_seq_from : elt -> t -> elt Seq.t
    val to_seq : t -> elt Seq.t
    val to_rev_seq : t -> elt Seq.t
    val add_seq : elt Seq.t -> t -> t
    val of_seq : elt Seq.t -> t
  end
type step = Step of int
val mk_step : tr:int -> int -> (step, problem) result
type octave = Octave of int
val mk_octave : int -> (octave, problem) result
type absolute_pitch = { octave : octave; step : step; }
val absolute : octave -> step -> absolute_pitch
type pitch_range =
    PitchRange of { min : absolute_pitch; max : absolute_pitch;
      forbidden : Pitch_set.t;
    }
  | PercussionPitchRange
val mk_pitch_range :
  absolute_pitch ->
  absolute_pitch -> Pitch_set.t -> (pitch_range, problem) result
type register =
    PitchRegister of { low : absolute_pitch; high : absolute_pitch; }
  | PercussionRegister
val mk_register :
  absolute_pitch -> absolute_pitch -> (register, problem) result
val register_compatible_with_pitch_range : pitch_range -> register -> bool
type allowed_durations = AllowedDurations of { min : float; max : float; }
val mk_allowed_durations :
  float -> float -> (allowed_durations, problem) result
type instrument =
    Instrument of { instrument : instr; chordsize : chordsize;
      durations : allowed_durations; performance : Performance_modes.t;
      dynamics : Dynamic_modes.t; pitchrange : pitch_range;
    }
val check_instrument_performances_known :
  Performance_modes.t -> instrument list -> diagnostic list
val check_instrument_dynamics_known :
  Dynamic_modes.t -> instrument list -> diagnostic list
val inst :
  instr ->
  chordsize ->
  Performance_modes.t ->
  Dynamic_modes.t -> pitch_range -> allowed_durations -> instrument
type ensemble_group_selection =
    EnsembleGroupAlea
  | EnsembleGroupSeries
  | EnsembleGroupSequence of int list
type autonomous_density = {
  low : int;
  high : int;
  selection_principle : Selection.selection_principle;
}
type vertical_density =
    Autonomous of autonomous_density
  | InstrumentDensity
  | ChordDensity
val mk_autonomous :
  low:int ->
  high:int ->
  selection_principle:Selection.selection_principle ->
  (vertical_density, problem) result
val principle_to_string : Selection.selection_principle -> string
val mkGroup :
  Selection.group_selection ->
  Selection.group_selection -> int -> int -> Selection.group_spec
val construct_ensemble :
  label:string ->
  ?verbose:bool ->
  ?to_string:('a -> string) ->
  'a parameter_list ->
  ptable -> ensemble_group_selection -> int -> 'a ensemble
val combination_compatibility : ptable -> ptable -> bool
val construct_ensemble_combination :
  label:string ->
  ?verbose:bool ->
  ?to_string:('a -> string) ->
  'a parameter_list -> ptable -> 'b ensemble -> 'a ensemble
val ratio_weight_of : ('a * int) list -> 'a -> int
val check_ratio_coverage :
  location -> ptable -> Selection.selection_principle -> diagnostic list
val expected_value :
  Selection.selection_principle -> entrydelay element array -> float
type pitch = Pitched of absolute_pitch | Percussion
type row_value = Tone of step | RowPercussion
type row = Row of row_value array
val mk_row : tr:int -> int option list -> (row, problem) result
type chord = Chord of row_value array
type chord_table = ChordTable of chord array
val mk_chord : tr:int -> int option list -> (chord, problem) result
val mk_chord_table :
  tr:int -> int option list list -> (chord_table, problem) result
val chord_table_too_long_indices : tr:int -> chord_table -> (int * int) list
val resolve_pitch : register -> row_value -> pitch * bool
type transposition =
    NoTransposition
  | TransposeAlea
  | TransposeSeries
  | TransposeChromatic
  | TransposeSerial
val transposition_of_string : string -> (transposition, problem) result
val row_value_to_int : row_value -> int
val transpose_step : tr:int -> int -> step -> step
val row_stream :
  tr:int -> transposition:transposition -> row -> row_value Seq.t
type chord_transposition =
    ChordNoTransposition
  | ChordTransposeAlea
  | ChordTransposeSeries
  | ChordTransposeGiven of step list
val mk_chord_transposition_given :
  tr:int -> int list -> (chord_transposition, problem) result
val chord_transposition_intervals :
  tr:int -> chord_transposition -> int Seq.t
val transpose_chord : tr:int -> int -> chord -> chord
type interval_matrix = IntervalMatrix of bool array array
val mk_interval_matrix :
  tr:int -> bool array array -> (interval_matrix, problem) result
val matrix_of_chord :
  tr:int -> step array -> (interval_matrix, problem) result
val mk_interval_matrix_from_adjacency :
  tr:int -> (int * int list) list -> (interval_matrix, problem) result
val invert_matrix : interval_matrix -> interval_matrix
val interval_matrix_dead_end_rows : interval_matrix -> int list
val mk_forbidden_tones : tr:int -> step list -> (step list, problem) result
type harmony_principle =
    HarmRow of { row : row; transposition : transposition; }
  | HarmInterval of { matrix : interval_matrix; forbidden_tones : step list;
    }
  | HarmChord of { table : chord_table;
      order : Selection.selection_principle;
      transposition : chord_transposition;
    }
val row_value_to_string : row_value -> string
val pitch_to_string : pitch -> string

(* Debug printing helpers, kept for interactive debugging. *)
val print_instrument : instrument -> unit
val print_errors : string -> problem list -> unit
