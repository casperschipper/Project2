module UnitFloat :
  sig
    type t = private float
    val make : float -> t option
    val of_float_exn : float -> t
  end
val tuple_map : ('a -> 'b) -> 'a * 'a -> 'b * 'b
val tuple_reduce : ('a -> 'b -> 'c) -> 'a * 'b -> 'c
val shuffle : 'a array -> 'a array
val id : 'a -> 'a
val lerp : float -> float -> float -> float
val repeat : 'a -> int -> 'a list
val choose : 'a list -> 'a Seq.t
val choose_lst : 'a list -> 'a
val repeat_n : 'a -> int -> 'a Seq.t
val print_float_list : string -> float list -> unit

(* Debug printing helpers, kept for interactive debugging. *)
val print_int_list : string -> int list -> unit
val debug_float : string -> float -> unit
val print_header : string -> unit
val lookup_arr : 'a array -> int -> 'a
val chunk : int Seq.t -> 'a Seq.t -> 'a Seq.t Seq.t
module Validated :
  sig
    type ('a, 'e) t = ('a, 'e list) result
    val pure : 'a -> ('a, 'b) result
    val ( <*> ) :
      ('a -> 'b, 'c list) result ->
      ('a, 'c list) result -> ('b, 'c list) result
    val of_result : ('a, 'b) result -> ('a, 'b list) result
    val ( <$> ) : ('a -> 'b) -> ('a, 'c) result -> ('b, 'c list) result
    val ( <+> ) :
      ('a -> 'b, 'c list) result -> ('a, 'c) result -> ('b, 'c list) result
    val join : (('a, 'b) result, 'b list) result -> ('a, 'b list) result
    val join_v : (('a, 'b) result, 'b) result -> ('a, 'b) result
    val sequence : ('a, 'b list) result list -> ('a list, 'b list) result
  end
val sequence_result : ('a, 'b) result list -> ('a list, 'b) result
