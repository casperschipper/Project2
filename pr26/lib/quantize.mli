module Q :
  sig
    type t = { num : int; den : int; }
    val gcd : int -> int -> int
    val make : int -> int -> t
    val of_int : int -> t
    val zero : t
    val add : t -> t -> t
    val sub : t -> t -> t
    val mul_int : t -> int -> t
    val div_int : t -> int -> t
    val compare : t -> t -> int
    val to_float : t -> float
    val to_string : t -> string
  end
type settings = {
  beats_per_measure : int;
  beat_division : int;
  tuplets : int list;
  min_tuplet_dur : Q.t;
  max_tuplet_dur : Q.t;
}
val default_settings : settings
type division = Whole | Plain of segment list | Tuplet of int * segment list
and segment = { start : Q.t; length : Q.t; division : division; }
type result = { measures : segment list; grid : Q.t array; }
val division_to_string : division -> string
type split_kind = SplitPlain | SplitTuplet of int
val quantize : settings -> float list -> result
val snap : result -> float -> Q.t
val snap_duration : settings -> result -> onset:Q.t -> float -> Q.t
val quantize_events :
  settings -> (float * float) list -> (Q.t * Q.t) list * result
