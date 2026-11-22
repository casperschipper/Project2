open Tools

type ('s, 'a) selector_stream = 's -> 'a * 's
type group_selection = GroupAlea | GroupSeries

type group_spec =
  | GroupSpec of {
      element : group_selection;
      repetition : group_selection;
      min_rep : int;
      max_rep : int;
    }

(* For the group selection principle both group size and amount of reps is controlled by Alea or Series *)
type tendency_section =
  | TendencySection of {
      portion : float;
      start_min : UnitFloat.t;
      start_max : UnitFloat.t;
      end_min : UnitFloat.t;
      end_max : UnitFloat.t;
    }

type tendency_mask_spec = TendencyMask of tendency_section list

(* 
  The main sum type representing which method (and what parameters) we are using for selection from the ensemble.
  This is just the initiation information. 
*)
type selection_principle =
  | Alea (* random choice with possible repetition *)
  | Series (* random choice but exhaust all other options before repetition *)
  | Ratio of (int * int) list (* weighted choice, repetition allowed *)
  | Group of group_spec
    (* controlled repetition, various selection options for element and its repetitions *)
  | Tendency of tendency_mask_spec
  | Sequence of int list (* user defined order, looped *)

(* A selection either results in a value, or in an impossible, 
where the hierarchy prevented picking a value *)
type 'a selection_result = Value of 'a | Impossible of 'a

let get_value sr = match sr with Value v -> v | Impossible v -> v

(* We do not use Seq.t, we explicitely define the state as a type, so we can handle when it is updated separately from when we draw values from it *)
type 'e series_state = SeriesState of { initial : 'e list; options : 'e list }

(* sequence is just the initial user chosen order and the current available options*)
type 'e sequence_state =
  | SequenceState of { initial : 'e list; options : 'e list }

(* Moses will return two lists, those that fit the predicate and those that dont.
This is useful when handling the hierarchy condition *)
let moses f lst =
  (* we expect small lists, so not worth doing fold_left *)
  List.fold_right
    (fun x (yes, no) -> if f x then (x :: yes, no) else (yes, x :: no))
    lst ([], [])

(* pick first item that qualifies pred, and returns the remaining options *)
let pick_first pred lst =
  let rec aux acc = function
    | [] -> (None, List.rev acc)
    | x :: rest ->
        if pred x then (Some x, List.rev acc @ rest) else aux (x :: acc) rest
  in
  aux [] lst

let series_init (arr : 'a array) : 'a series_state =
  (* sorted, basically a set of possibilities *)
  let initial = Array.to_list arr in
  (* shuffled *)
  let options = shuffle arr |> Array.to_list in
  SeriesState { initial; options }

(* drawing a value does not change state *)
let series_draw : 'a series_state -> 'a selection_result * 'a series_state =
 fun (SeriesState { initial; options }) ->
  let pick x xs = (Value x, SeriesState { initial; options = xs }) in
  match options with
  | x :: xs -> pick x xs
  | [] -> (
      match shuffle (Array.of_list initial) |> Array.to_list with
      | x :: xs -> pick x xs
      | [] -> failwith "series_draw: empty")

(* drawing a value, under restrictions. The restricions only work on what values are allowed, 
the principle otherwise works as normal. It is not "steered" to pick something specific *)
let series_draw_predicate p (SeriesState { initial; options }) =
  let pick x xs =
    (* we pick the first possible option *)
    match pick_first p (x :: xs) with
    | Some v, left -> (Value v, SeriesState { initial; options = left })
    (* no possible options: drop x so the state still advances, instead of
       getting stuck offering the same head forever *)
    | None, _ -> (Impossible x, SeriesState { initial; options = xs })
  in
  match options with
  | x :: xs -> pick x xs
  | [] -> (
      match shuffle (Array.of_list initial) |> Array.to_list with
      | x :: xs -> pick x xs
      | [] -> failwith "series_draw: empty")

let to_seq stream = Seq.unfold (fun s -> Some (stream s))

(* ── Alea ── *)
(* Random with possible "premature" repetition*)
(* ---------- *)
type 'a alea_state = AleaState of 'a array

let alea_init arr = AleaState arr

let alea_draw (AleaState arr) =
  (Value arr.(Random.int (Array.length arr)), AleaState arr)

let alea_draw_predicate p (AleaState arr) =
  let yes = arr |> Array.to_list |> List.filter p in
  match yes with
  | [] -> (Impossible arr.(Random.int (Array.length arr)), AleaState arr)
  | _ -> (Value (List.nth yes (Random.int (List.length yes))), AleaState arr)

(* ── Ratio ── *)
(* Random with weights, this is actually a series where the weights are the number 
of times a value appears *)
(* ---------- *)
type 'a ratio_state = RatioState of { initial : 'a list; options : 'a list }

let ratio_expand weighted =
  List.concat_map (fun (x, n) -> List.init n (fun _ -> x)) weighted

let ratio_init weighted =
  let initial = ratio_expand weighted in
  let options = shuffle (Array.of_list initial) |> Array.to_list in
  RatioState { initial; options }

let ratio_draw (RatioState { initial; options }) =
  (* 
      a ratio driven set of values is drawn up, that is shuffled consumed fully before renewed.
      It is not exactly a weighted choice, but with the predicate situation it is slightly better balanced. 
      Especially note predicate: even if we get blocked by hierarchy, the ratio will still be expressed pretty well, 
        but it will do its best "impossible" values when it can.
      @Question: might this produce more "impossible values" than necessary?
  *)
  let pick x xs = (Value x, RatioState { initial; options = xs }) in
  match options with
  | x :: xs -> pick x xs
  | [] -> (
      match shuffle (Array.of_list initial) |> Array.to_list with
      | x :: xs -> pick x xs
      | [] -> failwith "ratio_draw: empty")

let ratio_draw_predicate p (RatioState { initial; options }) =
  let pick x xs =
    (* we pick the first possible option *)
    match pick_first p (x :: xs) with
    | Some v, left -> (Value v, RatioState { initial; options = left })
    (* no possible options: drop x so the state still advances, instead of
       getting stuck offering the same head forever *)
    | None, _ -> (Impossible x, RatioState { initial; options = xs })
  in
  match options with
  | x :: xs -> pick x xs
  | [] -> (
      match shuffle (Array.of_list initial) |> Array.to_list with
      | x :: xs -> pick x xs
      | [] -> failwith "ratio_draw: empty")

(* ── Sequence ── *)
(* A user defined sequence of indexes, note that if the ensemble formation is 
  a random process this may still result in differences, but the pattern is constant *)
(* -------------- *)

(* TODO: protect empty list *)
let sequence_init (values : 'a list) =
  SequenceState { initial = values; options = values }

let sequence_draw (SequenceState { initial; options }) =
  match options with
  | x :: xs -> (Value x, SequenceState { initial; options = xs })
  | [] -> (
      match initial with
      | x :: xs -> (Value x, SequenceState { initial; options = xs })
      | [] -> failwith "sequence_draw: empty")

(* ── Group ── *)
(* An alea or series, but picked elements are repeated.
 The number of repetitions can be controlled by alea or series as well *)
type 'a group_elem_state = GEAlea of 'a array | GESeries of 'a series_state
type group_rep_state = GRAlea of int * int | GRSeries of int series_state

type 'a group_state =
  | GroupState of {
      current : 'a;
      remaining : int;
      elem_state : 'a group_elem_state;
      rep_state : group_rep_state;
    }

let group_pick_elem = function
  | GEAlea arr ->
      let v = arr.(Random.int (Array.length arr)) in
      (Value v, GEAlea arr)
  | GESeries s ->
      let r, s' = series_draw s in
      (r, GESeries s')

let group_pick_elem_pred p = function
  | GEAlea arr -> (
      let valid = arr |> Array.to_list |> List.filter p in
      match valid with
      | [] ->
          let v = arr.(Random.int (Array.length arr)) in
          (Impossible v, GEAlea arr)
      | _ ->
          let v = List.nth valid (Random.int (List.length valid)) in
          (Value v, GEAlea arr))
  | GESeries s ->
      let r, s' = series_draw_predicate p s in
      (r, GESeries s')

let group_pick_rep = function
  | GRAlea (lo, hi) -> (lo + Random.int (hi - lo + 1), GRAlea (lo, hi))
  | GRSeries s ->
      let r, s' = series_draw s in
      (get_value r, GRSeries s')

let mk_group_spec element repetition min_rep max_rep =
  GroupSpec { element; repetition; min_rep; max_rep }

let group_init arr (GroupSpec { element; repetition; min_rep; max_rep }) =
  let rep_range = Array.init (max_rep - min_rep + 1) (fun i -> i + min_rep) in
  let elem_state0 =
    match element with
    | GroupAlea -> GEAlea arr
    | GroupSeries -> GESeries (series_init arr)
  in
  let rep_state0 =
    match repetition with
    | GroupAlea -> GRAlea (min_rep, max_rep)
    | GroupSeries -> GRSeries (series_init rep_range)
  in
  let first_elem, elem_state = group_pick_elem elem_state0 in
  let first_rep, rep_state = group_pick_rep rep_state0 in
  GroupState
    {
      current = get_value first_elem;
      remaining = first_rep;
      elem_state;
      rep_state;
    }

let group_draw (GroupState { current; remaining; elem_state; rep_state }) =
  let value = Value current in
  if remaining > 1 then
    ( value,
      GroupState { current; remaining = remaining - 1; elem_state; rep_state }
    )
  else
    let next, elem_state' = group_pick_elem elem_state in
    let rep, rep_state' = group_pick_rep rep_state in
    ( value,
      GroupState
        {
          current = get_value next;
          remaining = rep;
          elem_state = elem_state';
          rep_state = rep_state';
        } )

(* Mid-repetition: predicate failure returns Impossible — no alternative can be chosen.
   At cycle boundary (remaining = 1): pick the next element with the predicate applied. *)
let group_draw_predicate p
    (GroupState { current; remaining; elem_state; rep_state }) =
  let result = if p current then Value current else Impossible current in
  if remaining > 1 then
    ( result,
      GroupState { current; remaining = remaining - 1; elem_state; rep_state }
    )
  else
    let next, elem_state' = group_pick_elem_pred p elem_state in
    let rep, rep_state' = group_pick_rep rep_state in
    ( result,
      GroupState
        {
          current = get_value next;
          remaining = rep;
          elem_state = elem_state';
          rep_state = rep_state';
        } )

(* ── Tendency ── *)
(* Alea with moving boundaries *)
(* Important aspect: not updated by looking at a "clock" but updated per entry-point
The stepsize is number of entries deviced by the total, the tendency mask is defined in percentages *)

let tendency_counts count (TendencyMask sections) =
  let portions = List.map (fun (TendencySection s) -> s.portion) sections in
  let total = List.fold_left ( +. ) 0.0 portions in
  let exact = List.map (fun w -> w /. total *. Float.of_int count) portions in
  let floors = List.map (fun x -> int_of_float (floor x)) exact in
  let fracs = List.map2 (fun x f -> x -. Float.of_int f) exact floors in
  let allocated = List.fold_left ( + ) 0 floors in
  let remainder = count - allocated in
  let indexed = List.mapi (fun i f -> (i, f)) fracs in
  let sorted = List.sort (fun (_, a) (_, b) -> Float.compare b a) indexed in
  let bonus_arr = Array.make (List.length sections) 0 in
  List.iteri
    (fun rank (orig_i, _) -> if rank < remainder then bonus_arr.(orig_i) <- 1)
    sorted;
  List.mapi (fun i f -> f + bonus_arr.(i)) floors

(* The [i]-th of the [n] windows a section is divided into *)
let section_window n i (TendencySection s) =
  let t = if n <= 1 then 0.0 else Float.of_int i /. Float.of_int (n - 1) in
  let lo = lerp (s.start_min :> float) (s.end_min :> float) t in
  let hi = lerp (s.start_max :> float) (s.end_max :> float) t in
  if lo <= hi then (lo, hi) else (hi, lo)

(* The window at position [pos] (0-based) of a mask spread over [count]
   draws. A pure function of its arguments, so the state only has to
   remember [pos], not a stream of the remaining windows. *)
let tendency_window count (spec : tendency_mask_spec) pos : float * float =
  let (TendencyMask sections) = spec in
  let rec find pos = function
    | (n, section) :: rest ->
        if pos < n then section_window n pos section else find (pos - n) rest
    | [] -> failwith "tendency_window: position past the end of the mask"
  in
  find pos (List.combine (tendency_counts count spec) sections)

(* [pos] counts from 0 up to [count - 1] and then wraps back to 0, starting
   the mask again. *)
type 'a tendency_state =
  | TendencyState of {
      arr : 'a array;
      spec : tendency_mask_spec;
      count : int;
      pos : int;
    }

let tendency_bounds (TendencyState { spec; count; pos; _ }) =
  tendency_window count spec pos

let tendency_sample arr lo hi =
  let l = Array.length arr in
  let i =
    lo +. Random.float (hi -. lo)
    |> ( *. ) (float_of_int l)
    |> floor |> int_of_float
  in
  (* [lo]/[hi] are inclusive of 1.0 (see [UnitFloat]), so a window pinned at
     the top (e.g. lo = hi = 1.0) maps to index [l], one past the end. *)
  arr.(min i (l - 1))

(* The first and last index [tendency_sample] can land on with window
   [lo, hi] over an array of length [l]: every index whose slot overlaps the
   window, or just the one under it when the window has no width. *)
let tendency_window_indices l lo hi =
  let first = min (int_of_float (floor (lo *. float_of_int l))) (l - 1) in
  let last =
    if hi > lo then min (int_of_float (ceil (hi *. float_of_int l)) - 1) (l - 1)
    else first
  in
  (first, max first last)

(* Sample from the window [lo, hi] over the whole of [arr], with the values
   [p] rejects crossed out ([None]). They keep their place, so the window
   never shifts onto other values - they just can't be picked. Draws again
   until it lands on an allowed value, so the allowed values keep the same
   chances relative to each other as without the mask (and with nothing
   crossed out, this is exactly [tendency_sample]). If no allowed value is
   inside the window, the window's own value is returned as [Impossible]. *)
let tendency_sample_masked p arr lo hi =
  let masked = Array.map (fun v -> if p v then Some v else None) arr in
  let first, last = tendency_window_indices (Array.length arr) lo hi in
  if not (Array.exists Option.is_some (Array.sub masked first (last - first + 1)))
  then Impossible (tendency_sample arr lo hi)
  else
    let rec draw () =
      match tendency_sample masked lo hi with
      | Some v -> Value v
      | None -> draw ()
    in
    draw ()

let tendency_init ~count arr spec =
  let (TendencyMask sections) = spec in
  if count <= 0 || sections = [] then failwith "tendency_init: empty"
  else TendencyState { arr; spec; count; pos = 0 }

(* Move on to the next window, starting the mask again after the last one *)
let tendency_advance (TendencyState s) =
  TendencyState { s with pos = (if s.pos + 1 >= s.count then 0 else s.pos + 1) }

let tendency_draw (TendencyState { arr; _ } as state) =
  let lo, hi = tendency_bounds state in
  (Value (tendency_sample arr lo hi), tendency_advance state)

(* Sample from the current window without advancing the mask position *)
let tendency_peek (TendencyState { arr; _ } as state) =
  let lo, hi = tendency_bounds state in
  tendency_sample arr lo hi
