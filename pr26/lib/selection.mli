type ('s, 'a) selector_stream = 's -> 'a * 's
type group_selection = GroupAlea | GroupSeries
type group_spec =
    GroupSpec of { element : group_selection; repetition : group_selection;
      min_rep : int; max_rep : int;
    }
type tendency_section =
    TendencySection of { portion : float; start_min : Tools.UnitFloat.t;
      start_max : Tools.UnitFloat.t; end_min : Tools.UnitFloat.t;
      end_max : Tools.UnitFloat.t;
    }
type tendency_mask_spec = TendencyMask of tendency_section list
type selection_principle =
    Alea
  | Series
  | Ratio of (int * int) list
  | Group of group_spec
  | Tendency of tendency_mask_spec
  | Sequence of int list
type 'a selection_result = Value of 'a | Impossible of 'a
val get_value : 'a selection_result -> 'a
type 'e series_state =
    SeriesState of { initial : 'e list; options : 'e list; }
type 'e sequence_state =
    SequenceState of { initial : 'e list; options : 'e list; }
val series_init : 'a array -> 'a series_state
val series_draw : 'a series_state -> 'a selection_result * 'a series_state
val series_draw_predicate :
  ('a -> bool) -> 'a series_state -> 'a selection_result * 'a series_state
val to_seq : ('a -> 'b * 'a) -> 'a -> 'b Seq.t
type 'a alea_state = AleaState of 'a array
val alea_init : 'a array -> 'a alea_state
val alea_draw : 'a alea_state -> 'a selection_result * 'a alea_state
val alea_draw_predicate :
  ('a -> bool) -> 'a alea_state -> 'a selection_result * 'a alea_state
type 'a ratio_state = RatioState of { initial : 'a list; options : 'a list; }
val ratio_init : ('a * int) list -> 'a ratio_state
val ratio_draw : 'a ratio_state -> 'a selection_result * 'a ratio_state
val ratio_draw_predicate :
  ('a -> bool) -> 'a ratio_state -> 'a selection_result * 'a ratio_state
val sequence_init : 'a list -> 'a sequence_state
val sequence_draw :
  'a sequence_state -> 'a selection_result * 'a sequence_state
type 'a group_elem_state = GEAlea of 'a array | GESeries of 'a series_state
type group_rep_state = GRAlea of int * int | GRSeries of int series_state
type 'a group_state =
    GroupState of { current : 'a; remaining : int;
      elem_state : 'a group_elem_state; rep_state : group_rep_state;
    }
val group_init : 'a array -> group_spec -> 'a group_state
val group_draw : 'a group_state -> 'a selection_result * 'a group_state
val group_draw_predicate :
  ('a -> bool) -> 'a group_state -> 'a selection_result * 'a group_state
type 'a tendency_state =
    TendencyState of { arr : 'a array; spec : tendency_mask_spec;
      count : int; pos : int;
    }
val tendency_bounds : 'a tendency_state -> float * float
val tendency_sample : 'a array -> float -> float -> 'a
val tendency_sample_masked :
  ('a -> bool) -> 'a array -> float -> float -> 'a selection_result
val tendency_init :
  count:int -> 'a array -> tendency_mask_spec -> 'a tendency_state
val tendency_advance : 'a tendency_state -> 'a tendency_state
val tendency_draw :
  'a tendency_state -> 'a selection_result * 'a tendency_state
