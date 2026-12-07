type entry_seq = Resolved of int | RestBefore of int
type entry_id = { variant : int; layer : int; seq : entry_seq; }
type note_id = { of_entry : entry_id; note : int; }
val placeholder_note_id : note_id
type param =
    PIns
  | PEnt
  | PPer
  | PDyn
  | PDur
  | PReg
  | PHar
  | PRest
  | PDensity
  | PChordOrder
type context = {
  variant : int;
  layer : int;
  seq : entry_seq;
  param : param;
}
type event =
    SeriesRestart of context
  | RatioRefresh of context
  | GroupNewRep of { ctx : context; element : string; size : int; }
  | TendencyWindow of { ctx : context; lo : float; hi : float; }
  | Restriction of { ctx : context; restricted_by : string list; }
  | Continuation of { variant : int; layer : int; param : param;
      continued : bool;
    }
  | VariantTendencyReset of { variant : int; param : param; }
val enabled : bool ref
val reset : unit -> unit
val emit : (unit -> event) -> unit
val push : event -> unit
val events : unit -> event list
val entry_id_to_string : entry_id -> string
val note_id_to_string : note_id -> string
val to_json : unit -> string
