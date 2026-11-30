open Parameters
open Structure_formula
open Selection
open Tools
open Observable_selection

(* Warnings about conditions that could not be met *)
type note_diagnostics = {
  (* [false] if could not keep duration requirement *)
  duration_ok : bool;
  (* [false] if there is a conflict between register and harmony on selecting percussion or pitched event *)
  pitch_ok : bool;
  (* [false] harmony interval matrix has reached a dead end, the matrix is too strict *)
  harmony_matrix_ok : bool;
  (* [true] ran out of instruments to score a desired "automous density" *)
  instrument_repeated : bool;
}

(* Notes are the fundamental events in PR2, note that the starting time is not included in the concept, 
as one time-point (known as Entry) can have more notes starting (a chord). *)
type note = {
  time : float;
  instrument : instr;
  performance : Performance.t;
  dynamic : Dynamic.t;
  duration : duration;
  pitch : pitch;
  diagnostics : note_diagnostics;
  (* Stable identifier (variant/layer/entry/note-within-chord) - see
     [Debug_log.note_id]. Assigned once, in [entry_of_group], from the same
     loop index used to build [notes]; never recomputed afterwards. *)
  id : Debug_log.note_id;
}

(* Entry is one timepoint:
  In Pr2, you can have multiple notes starting at one entry point / time slot in the score.
  Analogous to a "chord". For many parameters you can state if it should be selected on the chord level (all notes at the timepoint have the same value), or are selected for each note within the chord.
  These parameters are therefor optional, if not specified on entry they are dealt with on a note level.
*)
type entry = {
  time : float;
  entrydelay : float;
  notes : note list;
  instrument : instr option; (* only used if density is Instrument-based?*)
  performance : Performance.t option;
  dynamic : Dynamic.t option;
  duration : duration option;
  pitch : pitch option;
  (* [true] iff this is a REST (EMR-3 7.4), spliced in by [insert_rests] -
     never a genuinely resolved entry (those always have [notes <> []]). Every
     other field mirrors an empty/silent event: [notes = []],
     [duration = Some (Duration <rest length>)], everything else [None]. *)
  is_rest : bool;
  (* Stable identifier (variant/layer/entry) - see [Debug_log.entry_id]. A
     resolved entry's [id] is permanent from the moment [entry_of_group]
     builds it; a REST's [id] identifies which resolved entry it was placed
     immediately before (see [Debug_log.entry_seq]) - neither ever gets
     renumbered by later rest-splicing. *)
  id : Debug_log.entry_id;
}

(* Extract all elements from any ensemble as a flat array. Each element
   keeps the LIST index it was resolved from (not just its value)
  this is important for RATIO, as the weights always refer to the original LIST index.
   *)
let ensemble_values_union ensemble =
  match ensemble with
  | Ensemble groups ->
      groups |> List.map elements_from_indexed_ensemble |> Array.concat
  | SingleGroup elm -> elm |> elements_from_indexed_ensemble

let ensemble_values_no_union ensemble =
  match ensemble with
  | Ensemble groups -> groups |> List.map elements_from_indexed_ensemble
  | SingleGroup g -> [ g |> elements_from_indexed_ensemble ]

let calculate_number_of_events variant_duration entry_delay_principle
    entry_delay_ensemble =
  let avg_ed = expected_value entry_delay_principle entry_delay_ensemble in
  int_of_float (floor (variant_duration /. avg_ed))

(* ---- Hierarchical entry resolution ---- *)

(* Parameters (for example: duration, dynamic) can be calculate
per Chord (= Shared) or per Note. *)
type 'a note_value = Shared of 'a | PerNote of 'a list

let value_at note_values i =
  match note_values with Shared v -> v | PerNote vs -> List.nth vs i

let values_of = function Shared v -> [ v ] | PerNote vs -> vs

(* [true] when nothing has been chosen yet, or every chosen value passes
   [ok]. *)
let all_satisfy ok = function
  | None -> true
  | Some note_values -> List.for_all ok (values_of note_values)

(* 
  A "proto" is a note being build up parameter by parameter.
  The "hierarchy" in PR2 refers to the order of computation. 
  Later parameters may be limited in their choice by already computed ones.
  To give one example, if an instrument has been picked, only register will be possible that can be played by the instrument.

  Often if you do not have Instrument as the primary parameter, it will still be the limiting factor:
  For example, computing duration first, will limit other parameters to those that the instruments capable of playing the duration.

  Only duration/entrydelay and register/pitch are exceptions, where there is a more explicit relation.

  The filtering of values from selection principles always happens to the ensemble values.
  So the principle is not "aware" of what has been filtered out, blocked values are taken out before selection takes place.

  If no element can be picked, PR2 will allow to pick "wrong" one and insert a warning.
  *)
type proto = {
  entrydelay : entrydelay option;
  instrument : instrument option;
  nr_of_notes : int option;
  performance : Performance.t note_value option;
  dynamic : Dynamic.t note_value option;
  duration : duration note_value option;
  (* [false] iff no candidate duration actually satisfied the duration/
     entry-delay relation and this note's value is an [Impossible] fallback. *)
  duration_ok : bool note_value option;
  register : register note_value option;
  (* [false] iff no candidate register actually satisfied [reg_pred_from]
     (a "wrong register... provided with a comment", EMR-3 §7.1) and this
     note's value is an [Impossible] fallback. *)
  register_ok : bool note_value option;
  harmony : row_value note_value option;
  (* [false] iff the row-stream search in [resolve_step]'s [Har] arm hit its
     try cap without finding a value agreeing with [Reg] - see there. Always
     [true] for a percussion-forced tone. *)
  harmony_ok : bool note_value option;
  (* INTERVAL-only: [false] iff [interval_next] hit its "INTERVAL
     RESTRICTIONS TOO STRICT" fallback (the given interval's matrix row had
     no allowed successor at all, or none whose tone wasn't forbidden) - a
     distinct failure mode from [harmony_ok], kept separate so it gets its
     own comment (see [note_problems]). Always [true] for ROW and for a
     percussion-forced tone. *)
  harmony_matrix_ok : bool note_value option;
  (* [true] iff, within the current autonomous-density chord, this proto's
     instrument had already been picked by an earlier entry in the same
     chord - set by [resolve_layer_autonomous]'s [fill_group] once the whole
     group is known; always [false] outside that density mode. *)
  instrument_repeated : bool;
}

let empty_proto =
  {
    entrydelay = None;
    instrument = None;
    nr_of_notes = None;
    performance = None;
    dynamic = None;
    instrument_repeated = false;
    duration = None;
    duration_ok = None;
    register = None;
    register_ok = None;
    harmony = None;
    harmony_ok = None;
    harmony_matrix_ok = None;
  }

(* Running phase for HARMONY's INTERVAL principle (EMR-3 8.2, entries
   21-24) - the second "row principle" alongside ROW's [row_value Seq.t].
   The chain runs on *intervals*, not tones, so what's needed between draws
   is the last tone *and* the last interval used to reach it - except right
   at the start, where neither exists yet ([NotStarted]) or only the very
   first (ALEA-chosen) tone does ([HaveTone], about to bootstrap the first
   interval "where at least one 0 occurs in its line"). See
   [interval_next]. *)
type interval_phase =
  | NotStarted
  | HaveTone of step
  | HaveTransition of step * int

(* Which of HARMONY's two "row principles" is active, and its own running
   state. [tr]/[matrix]/[forbidden] are constant
   for the whole run, kept alongside the evolving [phase]/[seen_since_reset]
   so [resolve_step]'s [Har] case doesn't need extra parameters threaded in
   just for this - mirrors how ROW's own [tr]/[transposition] are already
   "baked into" its [Seq.t] rather than passed around separately. *)
type har_state_t =
  | HarRow of row_value Seq.t
  | HarInterval of {
      tr : int;
      matrix : interval_matrix;
      forbidden : step list;
      phase : interval_phase;
      seen_since_reset : Pitch_set.t;
    }
  | HarChord of {
      tr : int;
      table : chord array;
          (* the ORIGINAL, untransposed reference table -
           the manual's "reference tones" - never mutated *)
      order_state : chord sel_state;
          (* SEQ-CHORD: the general selection
           principle over table entries *)
      cumulative : int;
          (* transposition offset accumulated so far, mod tr -
           applied to the ORIGINAL table each draw, exactly like
           [row_stream]'s own [cumulative] *)
      drawn_since_pass : int;
          (* draws since [cumulative] last advanced; a
           "pass" = [Array.length table] draws, regardless of which chords
           they actually were *)
      trans_intervals : int Seq.t;
          (* remaining stream of per-pass
           transposition intervals *)
    }

(* The state of every selection principle, threaded across every layer and
   every variant of a run rather than rebuilt each time: EMR-3 6.2/8.2 are
   explicit that a selection cycle "passes over the layers and can only
   make a fresh start with a new variant group". *)
type continuing_state = {
  instr_state : instrument sel_state;
  ed_state : entrydelay sel_state;
  perf_state : Performance.t sel_state;
  dyn_state : Dynamic.t sel_state;
  dur_state : duration sel_state;
  reg_state : register sel_state;
  (* Not a [sel_state]: HARMONY's two "row principles" are each their own
     bespoke, order-preserving stream (EMR-3 8.2), never an Alea/Series/
     Tendency draw - see [row_stream] and [interval_next]. *)
  har_state : har_state_t;
  (* REST (EMR-3 7.4): unlike every field above, never threaded through
     [advance_all_windows] or [resolve_layer] - REST never enters the
     hierarchy at all (see [rest_mode]), so it is only ever read/written by
     [insert_rests]. That calls [sel_draw] once per rest placed, which
     already advances a [Tendency] window per draw (appropriate for a
     one-shot-per-rest value) - the same reason [har_state] needs no
     [advance_all_windows] entry either. *)
  rest_state : duration sel_state;
  rest_last_arr : duration element array;
  (* This layer's instruments, so a parameter resolved before [Ins] can be
     limited to values at least one of them can play. *)
  instr_arr : instrument array;
  (* The array each state above was most recently built against. Compared
     against the next layer's own array by [continue_or_restart]: EMR-3
     p.130-132 has an uncombined parameter draw a fresh group every layer,
     so this is the common case, not a rare one - a state only keeps
     drawing from the pool it was actually built for. *)
  instr_last_arr : instrument element array;
  ed_last_arr : entrydelay element array;
  perf_last_arr : Performance.t element array;
  dyn_last_arr : Dynamic.t element array;
  dur_last_arr : duration element array;
  reg_last_arr : register element array;
}

let advance_all_windows states =
  (* just note: this only applies changes to the tendency mask boundaries *)
  {
    states with
    instr_state = sel_advance_window states.instr_state;
    ed_state = sel_advance_window states.ed_state;
    perf_state = sel_advance_window states.perf_state;
    dyn_state = sel_advance_window states.dyn_state;
    dur_state = sel_advance_window states.dur_state;
    reg_state = sel_advance_window states.reg_state;
  }

(* Continues an existing cycle if this layer's array is the very one the
   state was already built against - an uncombined parameter's freshly-drawn
   group happens to repeat, a combined parameter mirrors instrument's own
   per-variant-fixed batch, or instrument's own group is unchanged. Starts a
   fresh cycle otherwise (EMR-3 6.2: "a new group is used for each layer, the
   table-groups can be organized correspondingly" - the composer's concern,
   not this function's). *)
let continue_or_restart ~principle ~n ~last_arr ~arr state =
  if last_arr = arr then state else sel_init principle n arr

let initial_har_state ~tr (harmony : harmony_principle) : har_state_t =
  match harmony with
  | HarmRow { row; transposition } -> HarRow (row_stream ~tr ~transposition row)
  | HarmInterval { matrix; forbidden_tones } ->
      HarInterval
        {
          tr;
          matrix;
          forbidden = forbidden_tones;
          phase = NotStarted;
          seen_since_reset = Pitch_set.empty;
        }
  | HarmChord { table = ChordTable chords; order; transposition } ->
      HarChord
        {
          tr;
          table = chords;
          order_state = sel_init order 1 (elements_of_array chords);
          cumulative = 0;
          drawn_since_pass = 0;
          trans_intervals = chord_transposition_intervals ~tr transposition;
        }

(* The starting point before the very first layer of a run: every array
   below is empty, which no real (already-validated, non-empty) parameter
   array can ever equal - so [continue_or_restart] always takes the fresh
   branch for layer 0, exactly as if there were no prior state at all. *)
let initial_continuing_state ~tr (harmony : harmony_principle) :
    continuing_state =
  {
    instr_state = SAlea (alea_init [||]);
    ed_state = SAlea (alea_init [||]);
    perf_state = SAlea (alea_init [||]);
    dyn_state = SAlea (alea_init [||]);
    dur_state = SAlea (alea_init [||]);
    reg_state = SAlea (alea_init [||]);
    har_state = initial_har_state ~tr harmony;
    rest_state = SAlea (alea_init [||]);
    rest_last_arr = [||];
    instr_arr = [||];
    instr_last_arr = [||];
    ed_last_arr = [||];
    perf_last_arr = [||];
    dyn_last_arr = [||];
    dur_last_arr = [||];
    reg_last_arr = [||];
  }

(* Resolves one per-chord-or-per-note parameter: [PerChord] draws once and
   shares it across every note; [PerNote] draws independently once per note.
   [n_notes] must already be known for [PerNote] (validation requires Ins
   before any per-note parameter). Also reports, per note, whether its value
   actually satisfied [pred] (vs. being an [Impossible] fallback) - so a
   caller that cares (duration, register) can flag it, while one that
   doesn't (performance, dynamics) uses [resolve_note_param]. *)
let resolve_note_param_tagged ?ctx ?to_string mode n_notes pred state =
  match mode with
  | PerChord ->
      let v, state' = sel_sample_pred_tagged ?ctx ?to_string pred state in
      let ok = result_ok v in
      (Shared (get_value v), Shared ok, state')
  | PerNote ->
      let n = Option.value n_notes ~default:1 in
      let vs, oks, state' =
        List.init n (fun _ -> ())
        |> List.fold_left
             (fun (acc, oks_acc, st) () ->
               let v, st' = sel_sample_pred_tagged ?ctx ?to_string pred st in
               let ok = result_ok v in
               (get_value v :: acc, ok :: oks_acc, st'))
             ([], [], state)
      in
      (PerNote (List.rev vs), PerNote (List.rev oks), state')

let resolve_note_param ?ctx ?to_string mode n_notes pred state =
  let values, _oks, state' =
    resolve_note_param_tagged ?ctx ?to_string mode n_notes pred state
  in
  (values, state')

let duration_range_ok (AllowedDurations { min; max }) (Duration d) =
  min <= d && d <= max

let row_value_is_percussion = function RowPercussion -> true | Tone _ -> false

(* The [*_pred_from] functions below decide which values are allowed when
   picking one parameter of an entry (instrument, performance, dynamic,
   duration, ...): only values that fit what was already picked for that entry.

   Each returns [(pred, restricted_by)]: the predicate itself, plus the short
   list of reasons it's non-trivial - derived from the very same checks the
   predicate applies, rather than re-inspecting [proto] independently, so the
   two can't drift apart (see "manuals and notes/debug_output.md"'s
   "restricted by instrument x" / "restricted by duration"). [restricted_by]
   is cheap to always compute, so callers that don't care (when
   [Debug_log.enabled] is [false]) can simply ignore it. *)

(* [Ins]'s predicate: an instrument must be able to play whatever has already
   been resolved for this entry. For a per-note value, *every* note's value
   must fit the instrument (EMR-3 7.3: "if the durations in the chord are
   equal, instruments can only be selected which can play the selected
   duration; if not the same, this question is posed for each duration and
   instrument"). Harmony is only known before [Ins] under CHORD, where it is
   seeded as a percussion/pitched marker (see [resolve_layer_chord_density]). *)
let ins_pred_from proto =
  let checks =
    [
      ( "performance",
        proto.performance <> None,
        fun (Instrument i) ->
          all_satisfy
            (fun p -> Performance_modes.mem p i.performance)
            proto.performance );
      ( "dynamic",
        proto.dynamic <> None,
        fun (Instrument i) ->
          all_satisfy (fun d -> Dynamic_modes.mem d i.dynamics) proto.dynamic );
      ( "duration",
        proto.duration <> None,
        fun (Instrument i) ->
          all_satisfy (duration_range_ok i.durations) proto.duration );
      ( "register",
        proto.register <> None,
        fun (Instrument i) ->
          all_satisfy
            (register_compatible_with_pitch_range i.pitchrange)
            proto.register );
      ( "harmony",
        proto.harmony <> None,
        fun (Instrument i) ->
          let is_percussion = i.pitchrange = PercussionPitchRange in
          all_satisfy
            (fun h -> is_percussion = row_value_is_percussion h)
            proto.harmony );
    ]
  in
  let pred i = List.for_all (fun (_, _, f) -> f i) checks in
  let restricted_by =
    List.filter_map
      (fun (n, active, _) -> if active then Some n else None)
      checks
  in
  (pred, restricted_by)

(* [Per]/[Dyn]'s predicate: restrict to modes the (already- or not-yet-known)
   instrument can play, exactly mirroring [Ins]'s own conditioning above. *)
let mode_pred_from_instrument ~instr_arr ~mem proto_instrument instr_modes =
  let pred =
    match proto_instrument with
    | Some i -> fun v -> mem v (instr_modes i)
    | None -> fun v -> Array.exists (fun i -> mem v (instr_modes i)) instr_arr
  in
  let restricted_by =
    if proto_instrument = None then [] else [ "instrument" ]
  in
  (pred, restricted_by)

(* Duration's own conditioning combines the instrument-range predicate above
   with, when [Ent] has already resolved and DUR-ENTRY requires it, a
   size-relation predicate against the already-known entry delay. *)
let dur_pred_from ~instr_arr proto dur_relation =
  let range_pred =
    match proto.instrument with
    | Some (Instrument { durations; _ }) -> duration_range_ok durations
    | None ->
        fun d ->
          Array.exists
            (fun (Instrument { durations; _ }) -> duration_range_ok durations d)
            instr_arr
  in
  let entry_active =
    match dur_relation with
    | DurShorterThanEntry _ -> proto.entrydelay <> None
    | DurIndependent _ | DurEqualsEntry -> false
  in
  let pred =
    match (dur_relation, proto.entrydelay) with
    | DurShorterThanEntry _, Some (Entrydelay ed) ->
        fun (Duration d as dv) -> range_pred dv && d <= ed
    | _ -> range_pred
  in
  let restricted_by =
    (if proto.instrument = None then [] else [ "instrument" ])
    @ if entry_active then [ "entrydelay" ] else []
  in
  (pred, restricted_by)

let duration_note_mode = function
  | DurIndependent m -> m
  | DurEqualsEntry -> PerChord
  | DurShorterThanEntry m -> m

(* Entry delay's own conditioning: unconstrained, unless DUR-ENTRY requires
   it to follow duration (which must then already be known). *)
let max_duration_of proto =
  match proto.duration with
  | Some ds ->
      values_of ds
      |> List.fold_left (fun acc (Duration d) -> Float.max acc d) 0.0
  | None -> 0.0

let longest_duration protos =
  List.fold_left (fun acc p -> Float.max acc (max_duration_of p)) 0.0 protos

let ed_pred_from proto dur_relation =
  let pred =
    match dur_relation with
    | DurShorterThanEntry _ when proto.duration <> None ->
        let longest = max_duration_of proto in
        fun (Entrydelay ed) -> ed >= longest
    | _ -> Fun.const true
  in
  let restricted_by =
    match dur_relation with
    | DurShorterThanEntry _ when proto.duration <> None -> [ "duration" ]
    | DurShorterThanEntry _ | DurIndependent _ | DurEqualsEntry -> []
  in
  (pred, restricted_by)

let register_is_percussion = function
  | PercussionRegister -> true
  | PitchRegister _ -> false

(* [Reg]'s predicate (EMR-3 fig 7-6): conditioned on both [Ins] (via the
   instrument's pitch range, mirroring [mode_pred_from_instrument]) and [Har]
   (percussion-agreement with the already-resolved relative pitch, when
   [Har] ran first). When the *other* side is [PerNote] this requires
   agreement with every one of its values rather than the one at the
   matching note index - the same conservative "must satisfy all" choice
   [ins_pred_from] already makes for per-note performance/dynamics/duration,
   since [resolve_note_param]'s per-note draws share one static predicate
   across all [n] notes. *)
let reg_pred_from ~instr_arr proto =
  let instr_pred =
    match proto.instrument with
    | Some (Instrument { pitchrange; _ }) ->
        register_compatible_with_pitch_range pitchrange
    | None ->
        fun r ->
          Array.exists
            (fun (Instrument { pitchrange; _ }) ->
              register_compatible_with_pitch_range pitchrange r)
            instr_arr
  in
  let harmony_pred r =
    all_satisfy
      (fun h -> register_is_percussion r = row_value_is_percussion h)
      proto.harmony
  in
  let restricted_by =
    (if proto.instrument = None then [] else [ "instrument" ])
    @ if proto.harmony = None then [] else [ "harmony" ]
  in
  ((fun r -> instr_pred r && harmony_pred r), restricted_by)

(* [Har]'s predicate: percussion-agreement with the already-resolved
   [Reg] (when [Reg] ran first) - see [reg_pred_from] above for the
   PerNote/"must satisfy all" caveat, which applies symmetrically here. No
   direct dependence on [Ins]: relative pitch doesn't depend on which
   instrument plays it, only REGISTER mediates that (EMR-3 §7.1). *)
let har_pred_from proto =
  let pred h =
    all_satisfy
      (fun r -> row_value_is_percussion h = register_is_percussion r)
      proto.register
  in
  let restricted_by = if proto.register = None then [] else [ "register" ] in
  (pred, restricted_by)

(* One step of the INTERVAL principle. [pred] is the external (register/
   instrument percussion-agreement) predicate - condition (2); condition
   (1) (forbidden tones, XCL-FRQ, never relaxed) and (3) (postponement -
   prefer a tone not sounded since the last reset, which happens once every
   producible tone has appeared at least once) are handled internally.
   Relaxation order, per the manual ("ignored in reverse order"): try
   (1+2+3) together; drop 3 (repeats allowed, still fine); drop 2 too
   (register/instrument mismatch, flagged via the first returned [bool] -
   mirrors ROW's own not-ok flag exactly); if even *that* leaves nothing
   (the given interval's matrix row has no allowed column at all, or every
   allowed column leads to a forbidden tone) - "INTERVAL RESTRICTIONS TOO
   STRICT", flagged via the second returned [bool] and kept separate from
   the first, since this is a distinct failure mode from a register/
   instrument mismatch and gets its own comment (see [note_problems]). *)
let interval_next ~tr ~(matrix : interval_matrix) ~forbidden ~pred ~phase
    ~seen_since_reset : row_value * bool * bool * interval_phase * Pitch_set.t =
  let (IntervalMatrix m) = matrix in
  let is_forbidden t = List.mem t forbidden in
  let producible = tr - List.length (List.sort_uniq compare forbidden) in
  let row_has_successor i = Array.exists (fun x -> x) m.(i - 1) in
  let row_successors i =
    List.init (tr - 1) (fun j -> j + 1)
    |> List.filter (fun j -> m.(i - 1).(j - 1))
  in
  (* ALEA among whichever candidates [admits] lets through - not just the
     first in list order, since more than one tone/interval may qualify. *)
  let pick_from ~admits candidates =
    match List.filter (fun (_, t) -> admits t) candidates with
    | [] -> None
    | valid -> Some (choose_lst valid)
  in
  let pick candidates =
    let ok_full (Step s as t) =
      (not (is_forbidden t))
      && pred (Tone t)
      && not (Pitch_set.mem s seen_since_reset)
    in
    let ok_no_postpone t = (not (is_forbidden t)) && pred (Tone t) in
    let ok_forbidden_only t = not (is_forbidden t) in
    match pick_from ~admits:ok_full candidates with
    | Some (p, t) -> Some (p, t, true)
    | None -> (
        match pick_from ~admits:ok_no_postpone candidates with
        | Some (p, t) -> Some (p, t, true)
        | None -> (
            match pick_from ~admits:ok_forbidden_only candidates with
            | Some (p, t) -> Some (p, t, false)
            | None -> None))
  in
  let remember (Step s) seen =
    let seen' = Pitch_set.add s seen in
    if Pitch_set.cardinal seen' >= producible then Pitch_set.empty else seen'
  in
  (* Degenerate matrix (or, for the very first tone, every tone forbidden) -
     validated against at formula-load time, but the runtime still needs to
     produce *something* rather than loop forever or crash. Picks interval 1
     regardless of the matrix or forbidden-tones list, flagged not-ok via
     [harmony_matrix_ok]. *)
  let too_strict_fallback base = transpose_step ~tr 1 base in
  match phase with
  | NotStarted -> (
      let candidates = List.init tr (fun i -> (i + 1, Step (i + 1))) in
      match pick candidates with
      | Some (_, t, ok) ->
          let seen' = remember t seen_since_reset in
          (Tone t, ok, true, HaveTone t, seen')
      | None ->
          let t = Step 1 in
          let seen' = remember t seen_since_reset in
          (Tone t, true, false, HaveTone t, seen'))
  | HaveTone base -> (
      let candidates =
        List.init (tr - 1) (fun i -> i + 1)
        |> List.filter row_has_successor
        |> List.map (fun i -> (i, transpose_step ~tr i base))
      in
      match pick candidates with
      | Some (i, t, ok) ->
          let seen' = remember t seen_since_reset in
          (Tone t, ok, true, HaveTransition (t, i), seen')
      | None ->
          let t = too_strict_fallback base in
          let seen' = remember t seen_since_reset in
          (Tone t, true, false, HaveTransition (t, 1), seen'))
  | HaveTransition (base, given) -> (
      let candidates =
        row_successors given
        |> List.map (fun i -> (i, transpose_step ~tr i base))
      in
      match pick candidates with
      | Some (i, t, ok) ->
          let seen' = remember t seen_since_reset in
          (Tone t, ok, true, HaveTransition (t, i), seen')
      | None ->
          let t = too_strict_fallback base in
          let seen' = remember t seen_since_reset in
          (Tone t, true, false, HaveTransition (t, 1), seen'))

(* One step of HARMONY's CHORD principle: draws the next chord (SEQ-CHORD,
   unconditioned - order-of-chords has no predicate to satisfy, exactly like
   [resolve_layer_autonomous]'s own unconditioned density-target draw),
   transposes it by whatever cumulative offset is currently in effect, and
   advances that offset once a full "pass" (one draw per table entry) has
   elapsed. Never invoked with anything but [HarChord] - the type still has
   to cover every [har_state_t] constructor, so the other two are dead
   branches here, mirrored by [chord_next]'s own callers never reaching
   them either. *)
let chord_to_string (Chord tones) =
  tones |> Array.to_list |> List.map row_value_to_string |> String.concat ","

let chord_next ?ctx (state : har_state_t) : chord * har_state_t =
  match state with
  | HarChord
      { tr; table; order_state; cumulative; drawn_since_pass; trans_intervals }
    ->
      let picked, order_state' =
        sel_draw ?ctx ~to_string:chord_to_string order_state
      in
      let transposed = transpose_chord ~tr cumulative picked in
      let drawn' = drawn_since_pass + 1 in
      let cumulative', drawn'', trans_intervals' =
        if drawn' >= Array.length table then
          match trans_intervals () with
          | Seq.Cons (k, rest) -> ((cumulative + k) mod tr, 0, rest)
          | Seq.Nil -> (cumulative, 0, trans_intervals)
          (* unreachable: infinite *)
        else (cumulative, drawn', trans_intervals)
      in
      ( transposed,
        HarChord
          {
            tr;
            table;
            order_state = order_state';
            cumulative = cumulative';
            drawn_since_pass = drawn'';
            trans_intervals = trans_intervals';
          } )
  | HarRow _ | HarInterval _ -> assert false

(* [Har]'s resolution step. A standalone function (rather than inline in
   [resolve_step]) because union = common-harmony (EMR-3 6.2's "s=1") also
   runs it on its own, in one pass across all layers - see
   [resolve_common_harmony_merged]. Reads/writes only [states.har_state] and
   [proto.register]/[proto.nr_of_notes]. *)
let resolve_harmony (states : continuing_state) (proto : proto) :
    continuing_state * proto =
  (* EMR-3 fig 7-6: "if REGISTER precedes HARMONY, a 0-pitch is selected
     for the 0,0 register" - once [Reg] has already fixed a percussion
     register, HARMONY's role is trivial and the row stream isn't
     consumed at all for this entry (it stays in sync for the *next*
     entry, whichever value it would have produced here is simply never
     needed). Otherwise pull the next row value(s) as normal - [Har]'s
     only conditioning is the symmetric check in [har_pred_from], for
     when [Reg] hasn't run yet but did contain a percussion pick. *)
  let forced_percussion =
    proto.register <> None && all_satisfy register_is_percussion proto.register
  in
  if forced_percussion then
    let n = Option.value proto.nr_of_notes ~default:1 in
    let v, oks =
      ( PerNote (List.init n (fun _ -> RowPercussion)),
        PerNote (List.init n (fun _ -> true)) )
    in
    ( states,
      {
        proto with
        harmony = Some v;
        harmony_ok = Some oks;
        harmony_matrix_ok = Some oks;
      } )
  else
    let pred, _restricted_by = har_pred_from proto in
    let n = Option.value proto.nr_of_notes ~default:1 in
    (* EMR-3's ROW (entry 19) and INTERVAL (entries 21-24) have no "per
       chord" call number between them: every note in a chord always
       gets its own successive value, ignoring the entry-point boundary
       entirely. (A genuine shared-per-chord harmony is a distinct,
       not-yet-implemented CHORD principle, not a mode of either.) *)
    match states.har_state with
    | HarRow seq ->
        (* [row_stream] is infinite (it keeps re-transposing once the row
           is used up), but every pass preserves which entries are
           [RowPercussion] vs [Tone] - a composer-written row with no
           [Tone] at all (or none at all matching a fixed non-percussion
           register) would make [pred] unsatisfiable forever. Cap the
           search instead of risking an infinite loop; beyond the cap,
           accept the next value anyway and flag it not-ok, mirroring
           EMR-3's own "wrong pitch... provided with a comment"
           fallback. *)
        let max_tries = 10_000 in
        let draw_one st =
          let rec try_next tries st =
            let hd, tl =
              match Seq.uncons st with
              | Some (hd, tl) -> (hd, tl)
              | None -> assert false
            in
            if pred hd then (hd, tl, true)
            else if tries >= max_tries then (hd, tl, false)
            else try_next (tries + 1) tl
          in
          try_next 0 st
        in
        let vs, oks, seq' =
          List.init n (fun _ -> ())
          |> List.fold_left
               (fun (acc, oks_acc, st) () ->
                 let hd, tl, ok = draw_one st in
                 (hd :: acc, ok :: oks_acc, tl))
               ([], [], seq)
        in
        let v = PerNote (List.rev vs) and oks = PerNote (List.rev oks) in
        ( { states with har_state = HarRow seq' },
          {
            proto with
            harmony = Some v;
            harmony_ok = Some oks;
            harmony_matrix_ok = Some (PerNote (List.init n (fun _ -> true)));
          } )
    | HarInterval { tr; matrix; forbidden; phase; seen_since_reset } ->
        let vs, oks, matrix_oks, phase', seen' =
          List.init n (fun _ -> ())
          |> List.fold_left
               (fun (acc, oks_acc, matrix_oks_acc, phase, seen) () ->
                 let v, ok, matrix_ok, phase', seen' =
                   interval_next ~tr ~matrix ~forbidden ~pred ~phase
                     ~seen_since_reset:seen
                 in
                 ( v :: acc,
                   ok :: oks_acc,
                   matrix_ok :: matrix_oks_acc,
                   phase',
                   seen' ))
               ([], [], [], phase, seen_since_reset)
        in
        let v = PerNote (List.rev vs)
        and oks = PerNote (List.rev oks)
        and matrix_oks = PerNote (List.rev matrix_oks) in
        ( {
            states with
            har_state =
              HarInterval
                {
                  tr;
                  matrix;
                  forbidden;
                  phase = phase';
                  seen_since_reset = seen';
                };
          },
          {
            proto with
            harmony = Some v;
            harmony_ok = Some oks;
            harmony_matrix_ok = Some matrix_oks;
          } )
    | HarChord _ ->
        (* Unreachable: under CHORD, [Har] is never resolved per instrument
           pick - the drawn chord decides it (see [chord_recipe] and
           [resolve_layer_chord_density]). *)
        assert false

let instrument_to_string (Instrument { instrument = InstrumentName n; _ }) = n
let entrydelay_to_string (Entrydelay ed) = Printf.sprintf "%.3f" ed
let duration_to_string (Duration d) = Printf.sprintf "%.3f" d

(* A short summary, not the full pitch range - good enough to label a GROUP
   repetition's element in a debug event; the range itself is static formula
   content the debug stream deliberately avoids repeating (see
   "manuals and notes/debug_output.md"'s "avoid just repeating the same
   static information for each parameter"). *)
let register_to_string = function
  | PercussionRegister -> "percussion"
  | PitchRegister _ -> "pitched"

(* Reports [restricted_by] (from one of the [*_pred_from] functions above) as
   a [Restriction] event when non-empty - i.e. only when this draw is
   actually conditioned on something, never for an unconstrained one. *)
let emit_restriction ~(ctx : Debug_log.context) restricted_by =
  if restricted_by <> [] then
    Debug_log.emit (fun () -> Debug_log.Restriction { ctx; restricted_by })

(* The four settings that decide, per parameter, whether one value is shared
   by the whole chord or drawn per note - and, for duration, how it relates
   to the entry delay. Bundled because almost every function below needs all
   four. *)
type modes = {
  perf_mode : note_mode;
  dyn_mode : note_mode;
  dur_relation : duration_mode;
  reg_mode : note_mode;
}

(* One hierarchy element's worth of work: resolves [elem] for [proto],
   restricted by whatever [proto] already holds. This is the single place
   that knows how the parameters condition one another. It is used both for
   an instrument's own notes and, with no instrument chosen yet, for the
   values a whole chord shares (see [draw_shared_values]).

   [max_notes], when given, caps how many notes [Ins] may claim: the number
   of notes still missing from the chord being filled (EMR-3 8.16: "the
   chord size of the instrument last selected is reduced if necessary to the
   remaining number of tones"). The cap must be applied here, where
   [nr_of_notes] is decided, because every per-note parameter after [Ins]
   draws exactly [nr_of_notes] values. Trimming afterwards would leave extra
   draws that silently advanced stateful principles, such as a HARMONY row.

   [used] is every instrument already picked for the same chord. *)
let resolve_step ~(ctx : Debug_log.context) ~modes ?max_notes ?(used = [])
    (states, proto) elem =
  match elem with
  | Ins ->
      let ctx = { ctx with Debug_log.param = PIns } in
      let pred, restricted_by = ins_pred_from proto in
      emit_restriction ~ctx restricted_by;
      (* Prefer an instrument not in [used]: if at least one otherwise
         compatible instrument is still unused, draw only from those, so a
         repeat never happens just because the ensemble happened to land on
         it again. Only when every compatible instrument is already used do
         we draw from all of them and flag the pick as
         [instrument_repeated] - EMR-3 8.16's "not enough instruments"
         case. *)
      let has_unused =
        Array.exists (fun i -> pred i && not (List.mem i used)) states.instr_arr
      in
      let pred' i = pred i && ((not has_unused) || not (List.mem i used)) in
      let v, instr_state' =
        sel_sample_pred ~ctx ~to_string:instrument_to_string pred'
          states.instr_state
      in
      let (Instrument { chordsize = Chordsize { minsize; maxsize }; _ }) = v in
      let n_raw =
        if minsize = maxsize then minsize
        else Random.int (maxsize - minsize + 1) + minsize
      in
      let n = match max_notes with Some m -> min n_raw m | None -> n_raw in
      ( { states with instr_state = instr_state' },
        {
          proto with
          instrument = Some v;
          nr_of_notes = Some n;
          instrument_repeated = not has_unused;
        } )
  | Ent -> (
      let ctx = { ctx with Debug_log.param = PEnt } in
      match (modes.dur_relation, proto.duration) with
      | DurEqualsEntry, Some (Shared (Duration d)) ->
          (states, { proto with entrydelay = Some (Entrydelay d) })
      | DurEqualsEntry, None ->
          (* [Dur] hasn't resolved yet, so it will just copy this entry delay
             through verbatim (below) - constrain the draw itself to what the
             instrument can sustain as a duration, rather than drawing freely
             and clamping afterwards, which would silently break the
             "duration = entry delay" invariant this mode promises. *)
          let dur_pred, restricted_by =
            dur_pred_from ~instr_arr:states.instr_arr proto modes.dur_relation
          in
          emit_restriction ~ctx restricted_by;
          let pred (Entrydelay ed) = dur_pred (Duration ed) in
          let v, ed_state' =
            sel_sample_pred_tagged ~ctx ~to_string:entrydelay_to_string pred
              states.ed_state
          in
          ( { states with ed_state = ed_state' },
            {
              proto with
              entrydelay = Some (get_value v);
              duration_ok = Some (Shared (result_ok v));
            } )
      | _ ->
          let pred, restricted_by = ed_pred_from proto modes.dur_relation in
          emit_restriction ~ctx restricted_by;
          let v, ed_state' =
            sel_sample_pred ~ctx ~to_string:entrydelay_to_string pred
              states.ed_state
          in
          ( { states with ed_state = ed_state' },
            { proto with entrydelay = Some v } ))
  | Dur -> (
      let ctx = { ctx with Debug_log.param = PDur } in
      match (modes.dur_relation, proto.entrydelay) with
      | DurEqualsEntry, Some (Entrydelay ed) ->
          (* [Ent] already constrained this draw to the instrument's duration
             range (and tagged [duration_ok] accordingly) when it ran before
             [Dur] - just copy it through so the equality this mode promises
             actually holds, instead of re-clamping it here. *)
          ( states,
            {
              proto with
              duration = Some (Shared (Duration ed));
              duration_ok =
                Some (Option.value proto.duration_ok ~default:(Shared true));
            } )
      | _ ->
          let pred, restricted_by =
            dur_pred_from ~instr_arr:states.instr_arr proto modes.dur_relation
          in
          emit_restriction ~ctx restricted_by;
          let v, oks, dur_state' =
            resolve_note_param_tagged ~ctx ~to_string:duration_to_string
              (duration_note_mode modes.dur_relation)
              proto.nr_of_notes pred states.dur_state
          in
          ( { states with dur_state = dur_state' },
            { proto with duration = Some v; duration_ok = Some oks } ))
  | Per ->
      let ctx = { ctx with Debug_log.param = PPer } in
      let pred, restricted_by =
        mode_pred_from_instrument ~instr_arr:states.instr_arr
          ~mem:Performance_modes.mem proto.instrument
          (fun (Instrument { performance; _ }) -> performance)
      in
      emit_restriction ~ctx restricted_by;
      let v, perf_state' =
        resolve_note_param ~ctx ~to_string:Performance.to_string modes.perf_mode
          proto.nr_of_notes pred states.perf_state
      in
      ( { states with perf_state = perf_state' },
        { proto with performance = Some v } )
  | Dyn ->
      let ctx = { ctx with Debug_log.param = PDyn } in
      let pred, restricted_by =
        mode_pred_from_instrument ~instr_arr:states.instr_arr
          ~mem:Dynamic_modes.mem proto.instrument
          (fun (Instrument { dynamics; _ }) -> dynamics)
      in
      emit_restriction ~ctx restricted_by;
      let v, dyn_state' =
        resolve_note_param ~ctx ~to_string:Dynamic.to_string modes.dyn_mode
          proto.nr_of_notes pred states.dyn_state
      in
      ({ states with dyn_state = dyn_state' }, { proto with dynamic = Some v })
  | Reg ->
      let ctx = { ctx with Debug_log.param = PReg } in
      let pred, restricted_by =
        reg_pred_from ~instr_arr:states.instr_arr proto
      in
      emit_restriction ~ctx restricted_by;
      let v, oks, reg_state' =
        resolve_note_param_tagged ~ctx ~to_string:register_to_string
          modes.reg_mode proto.nr_of_notes pred states.reg_state
      in
      ( { states with reg_state = reg_state' },
        { proto with register = Some v; register_ok = Some oks } )
  | Har -> resolve_harmony states proto

(* Resolves [hierarchy] in order, starting from [start]. *)
let resolve_entry ?(start = empty_proto) ~ctx ~modes ?max_notes ?used ~hierarchy
    states =
  List.fold_left
    (resolve_step ~ctx ~modes ?max_notes ?used)
    (states, start) hierarchy

(** With [InstrumentDensity], every entry is its own timepoint - one instrument,
    one already-resolved entry delay. Each is wrapped as a singleton group so
    step 2 can treat every density mode uniformly. *)
let resolve_layer_instrument_density ~variant ~layer ~n_events ~hierarchy ~modes
    states0 =
  let final_states, groups =
    List.init n_events (fun i -> i)
    |> List.fold_left
         (fun (states, acc) seq ->
           let ctx : Debug_log.context =
             { variant; layer; seq = Resolved seq; param = PIns }
           in
           let states', proto = resolve_entry ~ctx ~modes ~hierarchy states in
           let ed =
             match proto.entrydelay with
             | Some ed -> ed
             | None -> Entrydelay 0.0
           in
           (advance_all_windows states', (ed, [ proto ]) :: acc))
         (states0, [])
  in
  (List.rev groups, final_states)

(* ============================================================
   Autonomous and chord density: one chord, several instruments.

   With these densities a chord is filled by picking instruments one by one
   until it has the required number of notes. Each parameter is then either:

   - shared: decided once for the whole chord, before any instrument is
     picked. This is the entry delay and every per-chord parameter
     (validation guarantees those come before Ins in the hierarchy - see
     [Structure_formula]'s [PerChordRequiresBeforeIns]). A shared value
     restricts which instruments can then be picked.
   - per instrument: decided separately for each instrument picked, in
     hierarchy order. This is Ins itself and every per-note parameter.

   Under chord density, harmony is neither: the drawn chord decides it (see
   [resolve_layer_chord_density]).

   The one shared value that may have to wait is the entry delay: when
   duration is per-note and comes before entry delay in the hierarchy, the
   entry delay depends on the longest duration in the chord, so it is drawn
   after every instrument has been picked ([entrydelay_after_chord]). *)

let is_shared ~modes = function
  | Per -> modes.perf_mode = PerChord
  | Dyn -> modes.dyn_mode = PerChord
  | Reg -> modes.reg_mode = PerChord
  | Dur -> duration_note_mode modes.dur_relation = PerChord
  | Ent | Ins | Har -> false

(* What a layer's chords need from the composer's hierarchy, worked out once
   per layer. *)
type chord_recipe = {
  (* The shared entry delay and/or duration, in hierarchy order. Entry
     delay is left out when it has to wait for the chord's durations. *)
  shared_timing : hierarchy;
  (* What every instrument pick resolves for itself, in hierarchy order. *)
  per_instrument : hierarchy;
}

let chord_recipe ~modes ~harmony_from_chord hierarchy =
  let ent_before_dur =
    List.find (fun e -> e = Ent || e = Dur) hierarchy = Ent
  in
  let shared_timing =
    hierarchy
    |> List.filter (function
      | Ent -> ent_before_dur || modes.dur_relation = DurEqualsEntry
      | Dur -> is_shared ~modes Dur
      | _ -> false)
  in
  let per_instrument =
    hierarchy
    |> List.filter (function
      | Ent -> false
      | Har -> not harmony_from_chord
      | e -> not (is_shared ~modes e))
  in
  { shared_timing; per_instrument }

(* A run of instrument picks filled to one target note count, all starting
   from the same harmony seed. Autonomous density has exactly one segment
   (the whole chord, no harmony seed). Chord density has two, percussion and
   pitched, each seeded with a marker so [Ins]/[Reg] pick something that
   agrees with it. A segment with target 0 (an all-pitched or all-percussion
   chord) is skipped entirely, rather than picking a "phantom" zero-note
   instrument that would needlessly advance the instrument selection. *)
type segment = {
  seg_target : int;
  seg_harmony_seed : row_value note_value option;
}

let instrument_of proto = Option.get proto.instrument

(* Draws every shared value of one chord, with no instrument chosen yet, and
   returns the proto each segment's instrument picks start from. The shared
   values don't restrict one another (apart from entry delay and duration),
   so they are drawn in a fixed order: performance, dynamics, register, then
   entry delay and duration. Register is drawn once per segment, since it
   must agree with that segment's percussion/pitched seed (EMR-3 fig 7-6). *)
let draw_shared_values ~ctx ~modes recipe states segments =
  let shared elems = List.filter (is_shared ~modes) elems in
  let states, common =
    resolve_entry ~ctx ~modes ~hierarchy:(shared [ Per; Dyn ]) states
  in
  let states, starts =
    segments
    |> List.fold_left_map
         (fun states seg ->
           let start = { common with harmony = seg.seg_harmony_seed } in
           if seg.seg_target <= 0 then (states, start)
           else
             resolve_entry ~ctx ~modes ~start ~hierarchy:(shared [ Reg ]) states)
         states
  in
  let states, timing =
    resolve_entry ~ctx ~modes ~start:common ~hierarchy:recipe.shared_timing
      states
  in
  let with_timing start =
    {
      start with
      entrydelay = timing.entrydelay;
      duration = timing.duration;
      duration_ok = timing.duration_ok;
    }
  in
  (states, timing.entrydelay, List.map with_timing starts)

(* Picks instruments for one segment until it has [target] notes. [used]
   holds the instruments already picked for this segment, so a later pick
   prefers one not used yet (see [resolve_step]'s [Ins]). *)
let fill_segment ~ctx ~modes recipe states (seg, start) =
  let rec pick states total used acc =
    let states, proto =
      resolve_entry ~ctx ~modes ~start ~hierarchy:recipe.per_instrument
        ~max_notes:(seg.seg_target - total) ~used states
    in
    let total = total + Option.value proto.nr_of_notes ~default:1 in
    if total >= seg.seg_target then (states, List.rev (proto :: acc))
    else pick states total (instrument_of proto :: used) (proto :: acc)
  in
  if seg.seg_target <= 0 then (states, []) else pick states 0 [] []

let force_not_ok = function
  | Shared _ -> Shared false
  | PerNote xs -> PerNote (List.map (fun _ -> false) xs)

(* The entry delay of a chord whose durations had to be known first. If no
   allowed entry delay exists, that is a fact about the whole chord, so
   every note's duration is flagged. *)
let entrydelay_after_chord ~ctx ~modes states group =
  let ctx = { ctx with Debug_log.param = PEnt } in
  let longest = longest_duration group in
  let pred =
    match modes.dur_relation with
    | DurShorterThanEntry _ -> fun (Entrydelay ed) -> ed >= longest
    | DurIndependent _ | DurEqualsEntry -> Fun.const true
  in
  let v, ed_state =
    sel_sample_pred_tagged ~ctx ~to_string:entrydelay_to_string pred
      states.ed_state
  in
  let flag_duration p =
    { p with duration_ok = Option.map force_not_ok p.duration_ok }
  in
  let group = if result_ok v then group else List.map flag_duration group in
  ({ states with ed_state }, get_value v, group)

(* One chord: draws its shared values, fills every segment with instrument
   picks, and returns the chord's entry delay plus every pick's proto. *)
let resolve_group ~ctx ~modes recipe states segments =
  let states, entrydelay, starts =
    draw_shared_values ~ctx ~modes recipe states segments
  in
  let states, picks =
    List.combine segments starts
    |> List.fold_left_map (fill_segment ~ctx ~modes recipe) states
  in
  let group = List.concat picks in
  match entrydelay with
  | Some ed -> (states, ed, group)
  | None -> entrydelay_after_chord ~ctx ~modes states group

(** With [Autonomous] density, each timepoint picks a target density using the
    composer's selection principle, then fills instruments (one segment, no
    harmony seed) until that target is reached. *)
let resolve_layer_autonomous ~variant ~layer ~n_events ~hierarchy ~modes ~low
    ~high ~selection_principle states0 =
  let recipe = chord_recipe ~modes ~harmony_from_chord:false hierarchy in
  let dens_arr =
    Array.init (high - low + 1) (fun i -> low + i) |> elements_of_array
  in
  let final_states, _, groups =
    List.init n_events (fun i -> i)
    |> List.fold_left
         (fun (states, dens_state, acc) seq ->
           let ctx : Debug_log.context =
             { variant; layer; seq = Resolved seq; param = PDensity }
           in
           let target, dens_state' =
             sel_sample ~ctx ~to_string:string_of_int dens_state
           in
           let states', ed, group =
             resolve_group ~ctx ~modes recipe states
               [ { seg_target = target; seg_harmony_seed = None } ]
           in
           ( advance_all_windows states',
             sel_advance_window dens_state',
             (ed, group) :: acc ))
         (states0, sel_init selection_principle n_events dens_arr, [])
  in
  (List.rev groups, final_states)

(* HARMONY's CHORD principle (EMR-3 §8.2/§9.2):
  When you choose CHORD principle, the harmony is formed by picking chords from a table provided by the composer.
  You can choose what principle is used to pick the order in which those chords are selected.
  You can also set a principle for transposing the chords.

  By definition, using chord principle, the size of the chord will also control the number of notes in the entry.
  It thus becomes also the density principle. §8.2, p.102.

  Voicing:
  Chords are voiced by picking instruments until all pitches in the chord are covered.

  Note that chords may also contain percussion notes, but these are not transposed (!)
*)
let resolve_layer_chord_density ~variant ~layer ~n_events ~hierarchy ~modes
    states0 =
  let recipe = chord_recipe ~modes ~harmony_from_chord:true hierarchy in
  let is_percussion_pick proto = proto.harmony = Some (Shared RowPercussion) in
  (* Run once the whole group's [nr_of_notes] are final: each percussion
     pick's notes all become [RowPercussion]; each pitched pick takes the
     next [nr_of_notes] tones off the chord's pitched tones, in order (the
     pitched segment was filled to exactly that many notes). Always fully
     "ok" - the group was built to match the drawn chord; a genuine
     pitch/register mismatch can still show up as [pitch_ok = false] via
     [resolve_pitch]. *)
  let assign_harmony pitched_tones group =
    let all_true n = PerNote (List.init n (fun _ -> true)) in
    let rec go remaining = function
      | [] -> []
      | proto :: rest ->
          let n = Option.value proto.nr_of_notes ~default:1 in
          let vals, remaining' =
            if is_percussion_pick proto then
              (List.init n (fun _ -> RowPercussion), remaining)
            else
              let rec take acc n = function
                | l when n = 0 -> (List.rev acc, l)
                | x :: xs -> take (x :: acc) (n - 1) xs
                | [] -> (List.rev acc, [])
              in
              take [] n remaining
          in
          {
            proto with
            harmony = Some (PerNote vals);
            harmony_ok = Some (all_true n);
            harmony_matrix_ok = Some (all_true n);
          }
          :: go remaining' rest
    in
    go pitched_tones group
  in
  let final_states, groups =
    List.init n_events (fun i -> i)
    |> List.fold_left
         (fun (states, acc) seq ->
           let ctx : Debug_log.context =
             { variant; layer; seq = Resolved seq; param = PChordOrder }
           in
           let Chord tones, har_state' = chord_next ~ctx states.har_state in
           let states = { states with har_state = har_state' } in
           let percussion, pitched =
             List.partition row_value_is_percussion (Array.to_list tones)
           in
           (* [Tone (Step 1)] only marks the segment as pitched; the real
              tones are assigned afterwards by [assign_harmony]. *)
           let segments =
             [
               {
                 seg_target = List.length percussion;
                 seg_harmony_seed = Some (Shared RowPercussion);
               };
               {
                 seg_target = List.length pitched;
                 seg_harmony_seed = Some (Shared (Tone (Step 1)));
               };
             ]
           in
           let states', ed, group =
             resolve_group ~ctx ~modes recipe states segments
           in
           ( advance_all_windows states',
             (ed, assign_harmony pitched group) :: acc ))
         (states0, [])
  in
  (List.rev groups, final_states)

(* ---- Step 2: turn resolved protos into the final score (entries + notes) ---- *)

(* One instrument pick's notes - no entry delay or time here yet, both are a
   property of the whole entry (see [entry_of_group]). Every field of a
   fully resolved [proto] is [Some]; [Option.get] fails loudly otherwise. *)
let notes_of_proto proto : note list =
  let (Instrument { instrument = instr; _ }) = Option.get proto.instrument in
  let n = Option.value proto.nr_of_notes ~default:1 in
  let perf = Option.get proto.performance
  and dyn = Option.get proto.dynamic
  and dur = Option.get proto.duration
  and dur_ok = Option.get proto.duration_ok
  and reg = Option.get proto.register
  and reg_ok = Option.get proto.register_ok
  and har = Option.get proto.harmony
  and har_ok = Option.get proto.harmony_ok
  and har_matrix_ok = Option.get proto.harmony_matrix_ok in
  List.init n (fun i ->
      let pitch, agree_ok = resolve_pitch (value_at reg i) (value_at har i) in
      let pitch_ok = agree_ok && value_at reg_ok i && value_at har_ok i in
      {
        time = 0.0;
        instrument = instr;
        performance = value_at perf i;
        dynamic = value_at dyn i;
        duration = value_at dur i;
        pitch;
        diagnostics =
          {
            duration_ok = value_at dur_ok i;
            pitch_ok;
            harmony_matrix_ok = value_at har_matrix_ok i;
            instrument_repeated = proto.instrument_repeated;
          };
        (* Overwritten by [entry_of_group] once every pick's notes are
           concatenated and this note's real position within the whole
           chord is known - this placeholder is never observed outside
           that one function. *)
        id = Debug_log.placeholder_note_id;
      })

(* [Some v] iff every note in [notes] agrees on [v] - a display convenience
   for the entry header line, not a resolution-time tag (a group may combine
   several independently resolved instrument picks). *)
let uniform_value get = function
  | [] -> None
  | n0 :: rest ->
      let v0 = get n0 in
      if List.for_all (fun n -> get n = v0) rest then Some v0 else None

(* One group (one or more instrument picks sharing one timepoint) becomes one
   [entry]: its notes are every pick's notes concatenated, all stamped with
   the group's single [time]; [entrydelay] is likewise the group's. An empty
   [protos] list is a REST (EMR-3 7.4) - never a genuine resolved group
   (every density mode enforces at least one note), so it's a safe,
   unambiguous signal (see [apply_rest_insertions]). *)
let entry_of_group ~variant ~layer ~(seq : Debug_log.entry_seq) time
    (Entrydelay ed) (protos : proto list) : entry =
  let id = { Debug_log.variant; layer; seq } in
  match protos with
  | [] ->
      {
        time;
        entrydelay = ed;
        notes = [];
        instrument = None;
        performance = None;
        dynamic = None;
        duration = Some (Duration ed);
        pitch = None;
        is_rest = true;
        id;
      }
  | _ :: _ ->
      let notes =
        protos
        |> List.concat_map notes_of_proto
        |> List.mapi (fun note_i (n : note) ->
            { n with time; id = { Debug_log.of_entry = id; note = note_i } })
      in
      {
        time;
        entrydelay = ed;
        notes;
        instrument = uniform_value (fun (n : note) -> n.instrument) notes;
        performance = uniform_value (fun (n : note) -> n.performance) notes;
        dynamic = uniform_value (fun (n : note) -> n.dynamic) notes;
        duration = uniform_value (fun (n : note) -> n.duration) notes;
        pitch = uniform_value (fun (n : note) -> n.pitch) notes;
        is_rest = false;
        id;
      }

(* One chord (or rest) of a layer, placed in time but not yet turned into an
   [entry]. Every union mode passes through this shape: REST is inserted
   into it, and union = common-harmony merges every layer's groups into one
   timeline to resolve HARMONY across them (see
   [resolve_common_harmony_merged]). *)
type timed_group = {
  layer_idx : int;
  (* Position within its own layer: the sort key for the common-harmony
     merge and split, renumbered whenever REST splices a rest in. *)
  layer_seq : int;
  (* The id the final [entry] will carry. Unlike [layer_seq] it is assigned
     once and never renumbered: [Resolved n] for a resolved group,
     [RestBefore n] for a rest (see [Debug_log.entry_seq]). *)
  debug_seq : Debug_log.entry_seq;
  start_time : float;
  delay : entrydelay;
  protos : proto list; (* [] for a rest *)
}

(* Places one layer's groups in time by summing their entry delays. *)
let timed_groups_of ~layer_idx (groups : (entrydelay * proto list) list) =
  groups
  |> List.mapi (fun seq group -> (seq, group))
  |> List.fold_left_map
       (fun time (seq, (delay, protos)) ->
         let (Entrydelay d) = delay in
         ( time +. d,
           {
             layer_idx;
             layer_seq = seq;
             debug_seq = Debug_log.Resolved seq;
             start_time = time;
             delay;
             protos;
           } ))
       0.0
  |> snd

let entry_of_timed_group ~variant g =
  entry_of_group ~variant ~layer:g.layer_idx ~seq:g.debug_seq g.start_time
    g.delay g.protos

(* ---- REST (EMR-3 7.4) ----
   A standalone pass, run once per layer after every other parameter except
   (under union = common-harmony) HARMONY is resolved - REST is never part of
   [hierarchy] (see [rest_mode]). The search is a single left-to-right walk
   over the layer's ORIGINAL, rest-free groups: a running [shift] (total
   silence decided on so far) is added to each group's own time when
   checking it against the search, but no group is actually moved during
   the walk. Only [apply_rest_insertions], at the very end, builds the real
   list, with every later group shifted to its final time. *)

(* The minimal shape the search needs. *)
type rest_target = { time : float; sustain_until : float }

type rest_insertion = {
  before_index : int;
  rest_time : float;
  rest_duration : float;
}

let rest_offset_draw ~d1 ~d2 ~variant_duration =
  (d1 +. Random.float (d2 -. d1)) /. 100.0 *. variant_duration

(* [shift]: total silence inserted so far, applied to every not-yet-
   processed target's own (unmoved) [time]/[sustain_until]. [cursor]: where
   the next ALEA offset is measured from (the end of the just-placed rest,
   in final/shifted time). [running_max]: high-water mark of (shifted)
   [sustain_until] seen so far, carried continuously through the scan - an
   early long-sustaining entry can still cover a much later one, and
   general-entry status is recomputed fresh on every search rather than
   precomputed once (an earlier rest can free a later entry from an
   earlier tone's sustain shadow). [idx] only ever advances (to
   [found_idx + 1], never back to [found_idx]) so this always terminates in
   O(n), even in the degenerate case [d1 = d2 = 0] where the ALEA offset is
   exactly 0 and would otherwise let the same entry satisfy the search
   again forever. *)
let compute_rest_insertions ~variant ~layer ~variant_duration
    ~(rest_mode : rest_mode) ~(targets : rest_target array)
    (dstate : duration sel_state) : rest_insertion list * duration sel_state =
  match rest_mode with
  | RestOff -> ([], dstate)
  | RestBeforeSoundEntry { d1; d2 } | RestBeforeGeneralEntry { d1; d2 } ->
      let is_general =
        match rest_mode with
        | RestBeforeGeneralEntry _ -> true
        | RestBeforeSoundEntry _ -> false
        | RestOff -> assert false
      in
      let n = Array.length targets in
      let rec loop idx shift cursor running_max insertions dstate =
        if idx >= n then (List.rev insertions, dstate)
        else
          let provisional =
            cursor +. rest_offset_draw ~d1 ~d2 ~variant_duration
          in
          let rec scan j running_max =
            if j >= n then None
            else
              let cur_time = targets.(j).time +. shift in
              let cur_sustain = targets.(j).sustain_until +. shift in
              let satisfies =
                cur_time >= provisional
                && ((not is_general) || cur_time > running_max)
              in
              if satisfies then Some (j, running_max)
              else scan (j + 1) (Float.max running_max cur_sustain)
          in
          match scan idx running_max with
          | None -> (List.rev insertions, dstate)
          | Some (found_idx, running_max_before_found) ->
              let ctx : Debug_log.context =
                {
                  variant;
                  layer;
                  seq = RestBefore found_idx;
                  param = Debug_log.PRest;
                }
              in
              let Duration rest_dur, dstate' =
                sel_draw ~ctx ~to_string:duration_to_string dstate
              in
              let rest_time = targets.(found_idx).time +. shift in
              let shift' = shift +. rest_dur in
              let running_max' =
                Float.max running_max_before_found
                  (targets.(found_idx).sustain_until +. shift')
              in
              let insertion =
                {
                  before_index = found_idx;
                  rest_time;
                  rest_duration = rest_dur;
                }
              in
              loop (found_idx + 1) shift' (rest_time +. rest_dur) running_max'
                (insertion :: insertions) dstate'
      in
      loop 0 0.0 0.0 neg_infinity [] dstate

(* Splices [insertions] (strictly increasing [before_index]) into [groups]:
   every group is shifted by the silence inserted before it, and each rest
   sits immediately before the group it was found in front of. A rest is
   identified as [RestBefore before_index]: the group it precedes is never
   renumbered (see [Debug_log.entry_seq]), so that reference stays valid.
   [layer_seq] is then renumbered to the new positions. *)
let apply_rest_insertions ~layer_idx (insertions : rest_insertion list)
    (groups : timed_group array) : timed_group list =
  let shifted shift g = { g with start_time = g.start_time +. shift } in
  let rest ~before ~time ~duration =
    {
      layer_idx;
      layer_seq = 0;
      debug_seq = Debug_log.RestBefore before;
      start_time = time;
      delay = Entrydelay duration;
      protos = [];
    }
  in
  let n = Array.length groups in
  let rec pass_through i limit shift acc =
    if i >= limit then acc
    else pass_through (i + 1) limit shift (shifted shift groups.(i) :: acc)
  in
  let rec go idx shift insertions acc =
    match insertions with
    | { before_index; rest_time; rest_duration } :: rest_insertions ->
        let acc = pass_through idx before_index shift acc in
        let acc =
          rest ~before:before_index ~time:rest_time ~duration:rest_duration
          :: acc
        in
        go before_index (shift +. rest_duration) rest_insertions acc
    | [] -> List.rev (pass_through idx n shift acc)
  in
  go 0 0.0 insertions [] |> List.mapi (fun seq g -> { g with layer_seq = seq })

let rest_target_of_group g =
  {
    time = g.start_time;
    sustain_until = g.start_time +. longest_duration g.protos;
  }

(* Inserts one layer's rests. [n] (for a possible TENDENCY window) is the
   layer's own group count: the true number of rests is only known after
   running, and the manual already treats TENDENCY as not a sensible REST
   order anyway. *)
let insert_rests ~variant ~(cfg : structure_formula) ~layer_idx ~rest_arr
    (continuing : continuing_state) (groups : timed_group list) =
  match cfg.rest_mode with
  | RestOff -> (continuing, groups)
  | RestBeforeSoundEntry _ | RestBeforeGeneralEntry _ ->
      let rest_state =
        continue_or_restart ~principle:cfg.rest_principle
          ~n:(List.length groups) ~last_arr:continuing.rest_last_arr
          ~arr:rest_arr continuing.rest_state
      in
      let targets = groups |> List.map rest_target_of_group |> Array.of_list in
      let insertions, rest_state =
        compute_rest_insertions ~variant ~layer:layer_idx
          ~variant_duration:cfg.variant_duration ~rest_mode:cfg.rest_mode
          ~targets rest_state
      in
      ( { continuing with rest_state; rest_last_arr = rest_arr },
        apply_rest_insertions ~layer_idx insertions (Array.of_list groups) )

(* Reports, once per layer per parameter, whether [continue_or_restart] is
   about to continue that parameter's selection cycle or start a fresh one
   (see [Debug_log.event]'s [Continuation]). *)
let continue_or_restart_debug ~variant ~layer ~param ~principle ~n ~last_arr
    ~arr state =
  if !Debug_log.enabled then
    Debug_log.push
      (Debug_log.Continuation
         { variant; layer; param; continued = last_arr = arr });
  continue_or_restart ~principle ~n ~last_arr ~arr state

(* Everything one layer draws from: one group of each parameter's ensemble
   (with union, a single layer holds every group). *)
type layer_input = {
  instruments : instrument element array;
  entrydelays : entrydelay element array;
  performances : Performance.t element array;
  dynamics : Dynamic.t element array;
  durations : duration element array;
  registers : register element array;
  rests : duration element array;
}

let modes_of (cfg : structure_formula) =
  {
    perf_mode = cfg.performance_mode;
    dyn_mode = cfg.dynamics_mode;
    dur_relation = cfg.duration_relation_mode;
    reg_mode = cfg.register_mode;
  }

(* Resolves one layer's chords with the right density mode, placed in time.
   Each parameter continues its selection cycle from the previous layer if
   it draws from the same group, and restarts otherwise (see
   [continue_or_restart]). *)
let resolve_layer ~variant ~layer_idx ~n_events ~variant_n_events ~hierarchy
    (cfg : structure_formula) (continuing : continuing_state)
    (input : layer_input) =
  let restart param principle ~last_arr ~arr state =
    continue_or_restart_debug ~variant ~layer:layer_idx ~param ~principle
      ~n:variant_n_events ~last_arr ~arr state
  in
  (* This order (register first, instrument last) is the order these were
     always drawn in. It matters: a restart can consume random numbers. *)
  let reg_state =
    restart PReg cfg.register_principle ~last_arr:continuing.reg_last_arr
      ~arr:input.registers continuing.reg_state
  in
  let dur_state =
    restart PDur cfg.duration_principle ~last_arr:continuing.dur_last_arr
      ~arr:input.durations continuing.dur_state
  in
  let dyn_state =
    restart PDyn cfg.dynamics_principle ~last_arr:continuing.dyn_last_arr
      ~arr:input.dynamics continuing.dyn_state
  in
  let perf_state =
    restart PPer cfg.performance_principle ~last_arr:continuing.perf_last_arr
      ~arr:input.performances continuing.perf_state
  in
  let ed_state =
    restart PEnt cfg.entrydelay_principle ~last_arr:continuing.ed_last_arr
      ~arr:input.entrydelays continuing.ed_state
  in
  let instr_state =
    restart PIns cfg.instrument_principle ~last_arr:continuing.instr_last_arr
      ~arr:input.instruments continuing.instr_state
  in
  let states0 =
    {
      continuing with
      instr_state;
      ed_state;
      perf_state;
      dyn_state;
      dur_state;
      reg_state;
      instr_arr = Array.map value_from_element input.instruments;
      instr_last_arr = input.instruments;
      ed_last_arr = input.entrydelays;
      perf_last_arr = input.performances;
      dyn_last_arr = input.dynamics;
      dur_last_arr = input.durations;
      reg_last_arr = input.registers;
    }
  in
  let modes = modes_of cfg and layer = layer_idx in
  let groups, states =
    match cfg.density with
    | InstrumentDensity ->
        resolve_layer_instrument_density ~variant ~layer ~n_events ~hierarchy
          ~modes states0
    | Autonomous { low; high; selection_principle } ->
        resolve_layer_autonomous ~variant ~layer ~n_events ~hierarchy ~modes
          ~low ~high ~selection_principle states0
    | ChordDensity ->
        resolve_layer_chord_density ~variant ~layer ~n_events ~hierarchy ~modes
          states0
  in
  (states, timed_groups_of ~layer_idx groups)

(* ---- union = common-harmony (EMR-3 6.2's "s=1"): merge every layer's
   groups into one true-chronological timeline and run HARMONY exactly once
   across it, instead of once per layer. ---- *)

(* Tie-break for simultaneous cross-layer entries (unspecified by the
   manual): sort by [(time, layer index, within-layer sequence number)]
   lexicographically - an explicit, total comparator, not a reliance on
   sort-stability behavior. *)
let compare_common_harmony_groups a b =
  match Float.compare a.start_time b.start_time with
  | 0 -> (
      match compare a.layer_idx b.layer_idx with
      | 0 -> compare a.layer_seq b.layer_seq
      | c -> c)
  | c -> c

(* Merges every layer's groups into one chronological sequence and resolves
   HARMONY once across it, so one continuous row/interval-matrix walk crosses
   layer boundaries in true time order. Within a group, its instrument picks
   are resolved in their original order. *)
let resolve_common_harmony_merged (per_layer_groups : timed_group list list)
    (continuing : continuing_state) : timed_group list * continuing_state =
  let merged =
    per_layer_groups |> List.concat |> List.sort compare_common_harmony_groups
  in
  let resolve_group_harmony states group =
    let states, protos =
      List.fold_left_map resolve_harmony states group.protos
    in
    (states, { group with protos })
  in
  let states, merged =
    List.fold_left_map resolve_group_harmony continuing merged
  in
  (merged, states)

(* Restores each layer's own order (re-grouping on [layer_idx], sorting each
   by [layer_seq]) and converts every group to its final [entry]. *)
let split_by_layer ~n_layers ~variant (merged : timed_group list) :
    entry list list =
  let arr = Array.make n_layers [] in
  List.iter (fun g -> arr.(g.layer_idx) <- g :: arr.(g.layer_idx)) merged;
  arr
  |> Array.map (fun groups ->
      groups
      |> List.sort (fun a b -> compare a.layer_seq b.layer_seq)
      |> List.map (entry_of_timed_group ~variant))
  |> Array.to_list

(* TENDENCY's window schedule is scoped to one variant by definition (EMR-3
   p.47: its "number of results" is the total for "the given variant") -
   unlike every other principle, which only resets at a new variant group,
   it resets at the start of every variant. Every other field passes
   through untouched, continuing exactly as it already does across layers. *)
let start_new_variant ~variant ~variant_n_events (continuing : continuing_state)
    =
  let reset_if_tendency ~param state arr =
    match state with
    | STendency (TendencyState { spec; _ }) ->
        Debug_log.emit (fun () ->
            Debug_log.VariantTendencyReset { variant; param });
        STendency
          (tendency_init ~count:variant_n_events
             (Array.map value_from_element arr)
             spec)
    | _ -> state
  in
  {
    continuing with
    instr_state =
      reset_if_tendency ~param:Debug_log.PIns continuing.instr_state
        continuing.instr_last_arr;
    ed_state =
      reset_if_tendency ~param:Debug_log.PEnt continuing.ed_state
        continuing.ed_last_arr;
    perf_state =
      reset_if_tendency ~param:Debug_log.PPer continuing.perf_state
        continuing.perf_last_arr;
    dyn_state =
      reset_if_tendency ~param:Debug_log.PDyn continuing.dyn_state
        continuing.dyn_last_arr;
    dur_state =
      reset_if_tendency ~param:Debug_log.PDur continuing.dur_state
        continuing.dur_last_arr;
    reg_state =
      reset_if_tendency ~param:Debug_log.PReg continuing.reg_state
        continuing.reg_last_arr;
    rest_state =
      reset_if_tendency ~param:Debug_log.PRest continuing.rest_state
        continuing.rest_last_arr;
    (* CHORD's order-of-chords is the one [har_state_t] case with a real
       [sel_state] of its own (ROW/INTERVAL are each their own bespoke
       stream, untouched by any of this) - the table itself never changes
       across layers, so only its [Tendency] window schedule (if that's the
       chosen order) needs the same per-variant reset as every other
       parameter's own [Tendency]-mode field above. *)
    har_state =
      (match continuing.har_state with
      | HarChord hc ->
          HarChord
            {
              hc with
              order_state =
                reset_if_tendency ~param:Debug_log.PChordOrder hc.order_state
                  (elements_of_array hc.table);
            }
      | (HarRow _ | HarInterval _) as other -> other);
  }

(* Splits each parameter's ensemble for one variant into layers: one layer
   per group without union; with union a single layer holding every group.
   EMR-3 p.130-132: an uncombined parameter draws a fresh group per layer. *)
let layer_inputs (cfg : structure_formula) ~instruments ~entrydelays
    ~performances ~dynamics ~durations ~registers ~rests =
  let split ensemble =
    Array.of_list
      (match cfg.union with
      | Union -> [ ensemble_values_union ensemble ]
      | NoUnionPerLayer | NoUnionCommonHarmony ->
          ensemble_values_no_union ensemble)
  in
  let instruments = split instruments
  and entrydelays = split entrydelays
  and performances = split performances
  and dynamics = split dynamics
  and durations = split durations
  and registers = split registers
  and rests = split rests in
  List.init (Array.length instruments) (fun i ->
      {
        instruments = instruments.(i);
        entrydelays = entrydelays.(i);
        performances = performances.(i);
        dynamics = dynamics.(i);
        durations = durations.(i);
        registers = registers.(i);
        rests = rests.(i);
      })

(* One variant: every layer resolved, its rests inserted, and harmony
   resolved - per layer, or once across all layers under
   union = common-harmony. *)
let generate_variant ~variant (cfg : structure_formula)
    (layers : layer_input list) (continuing : continuing_state) =
  (* The number of events is estimated from the entry delays. TENDENCY's
     window schedule is sized from the whole variant's count (EMR-3 p.47: "N
     = number of time-points in variant"). Without union, each layer's own
     count is estimated again just before it is resolved. For a TENDENCY
     entry-delay order the estimate is sampled (see [expected_value]), so
     every estimate consumes random numbers and the two can differ slightly. *)
  let estimate input =
    calculate_number_of_events cfg.variant_duration cfg.entrydelay_principle
      input.entrydelays
  in
  let variant_n_events, layer_n_events =
    match (cfg.union, layers) with
    | Union, [ input ] ->
        let n = estimate input in
        (n, fun _ -> n)
    | _ ->
        ( List.fold_left (fun acc input -> acc + estimate input) 0 layers,
          estimate )
  in
  let continuing = start_new_variant ~variant ~variant_n_events continuing in
  let common_harmony = cfg.union = NoUnionCommonHarmony in
  (* Under common harmony, every layer is resolved without HARMONY, which is
     resolved afterwards across all layers at once. *)
  let hierarchy =
    if common_harmony then List.filter (fun e -> e <> Har) cfg.hierarchy
    else cfg.hierarchy
  in
  let layers = List.mapi (fun layer_idx input -> (layer_idx, input)) layers in
  let resolve continuing (layer_idx, input) =
    let n_events = layer_n_events input in
    Printf.printf "estimated events: %d\n" n_events;
    resolve_layer ~variant ~layer_idx ~n_events ~variant_n_events ~hierarchy cfg
      continuing input
  in
  let add_rests continuing ((layer_idx, input), groups) =
    insert_rests ~variant ~cfg ~layer_idx ~rest_arr:input.rests continuing
      groups
  in
  if common_harmony then
    (* REST runs after every layer is resolved but before HARMONY: "REST at
       last place but one, HARMONY last". *)
    let continuing, resolved = List.fold_left_map resolve continuing layers in
    let continuing, rested =
      List.fold_left_map add_rests continuing (List.combine layers resolved)
    in
    let merged, continuing = resolve_common_harmony_merged rested continuing in
    (split_by_layer ~n_layers:(List.length layers) ~variant merged, continuing)
  else
    let resolve_with_rests continuing layer =
      let continuing, groups = resolve continuing layer in
      add_rests continuing (layer, groups)
    in
    let continuing, rested =
      List.fold_left_map resolve_with_rests continuing layers
    in
    (List.map (List.map (entry_of_timed_group ~variant)) rested, continuing)

let build_score cfg =
  Random.init cfg.seed;
  let instr_to_string (Instrument { instrument = InstrumentName n; _ }) = n in
  let ed_to_string (Entrydelay f) = Printf.sprintf "%.3f" f in
  let dur_to_string (Duration f) = Printf.sprintf "%.3f" f in
  let reg_to_string = function
    | PercussionRegister -> "percussion"
    | PitchRegister { low; high } ->
        let fmt { octave = Octave o; step = Step s } =
          Printf.sprintf "%d%02d" o s
        in
        Printf.sprintf "%s-%s" (fmt low) (fmt high)
  in
  (* EMR-3 p.130-132 (Fig. 10-2): an uncombined parameter's group selection
     "only occurs 'per layer'" - one fresh group per layer, not one group for
     the whole variant. With union, there is only ever one resulting layer,
     so the two coincide. *)
  let uncombined_group_count =
    match cfg.union with
    | Union -> 1
    | NoUnionPerLayer | NoUnionCommonHarmony -> cfg.number_of_instrument_groups
  in
  (* An uncombined parameter's ensemble is drawn *once*, for the whole run,
     requesting [cfg.n_variants] times as many groups as one variant needs -
     not once per variant - since [construct_ensemble] starts a fresh
     selection cycle every time it's called (EMR-3 6.2/9.8: "the selection
     cycle runs through all variants of a variant group"; calling it again
     per variant would restart exactly the cycle this is meant to keep
     continuous). [slice_ensemble] then splits that one continuous draw back
     into each variant's own share. A combined parameter has no cycle of its
     own to protect this way - it's a pure function of however many groups
     instrument picked for that variant - so it's simply reconstructed fresh
     per variant from that variant's own instrument slice, below. *)
  let slice_ensemble ~groups_per_variant ensemble =
    match ensemble with
    | SingleGroup g -> Array.init cfg.n_variants (fun _ -> SingleGroup g)
    | Ensemble groups ->
        chunk (repeat_n groups_per_variant cfg.n_variants) (List.to_seq groups)
        |> Seq.map (fun s -> Ensemble (List.of_seq s))
        |> Array.of_seq
  in
  let instr_ensembles =
    construct_ensemble ~label:"instrument" ~to_string:instr_to_string
      cfg.instr_list cfg.instr_table EnsembleGroupSeries
      (cfg.n_variants * cfg.number_of_instrument_groups)
    |> slice_ensemble ~groups_per_variant:cfg.number_of_instrument_groups
  in
  (* Returns a per-variant ensemble getter for one schematic parameter,
     unifying the two cases above behind one interface. *)
  let ensemble_for ~label ~to_string parlist table combination =
    match combination with
    | Combination ->
        fun v ->
          construct_ensemble_combination ~label ~to_string parlist table
            instr_ensembles.(v)
    | NoCombination sel ->
        let sliced =
          construct_ensemble ~label ~to_string parlist table sel
            (cfg.n_variants * uncombined_group_count)
          |> slice_ensemble ~groups_per_variant:uncombined_group_count
        in
        fun v -> sliced.(v)
  in
  let ed_ensemble_for =
    ensemble_for ~label:"entrydelay" ~to_string:ed_to_string cfg.ed_list
      cfg.ed_table cfg.entrydelay_combination
  in
  let perf_ensemble_for =
    ensemble_for ~label:"performance" ~to_string:Performance.to_string
      cfg.perf_list cfg.performance_table cfg.performance_combination
  in
  let dyn_ensemble_for =
    ensemble_for ~label:"dynamics" ~to_string:Dynamic.to_string cfg.dyn_list
      cfg.dynamics_table cfg.dynamics_combination
  in
  let dur_ensemble_for =
    ensemble_for ~label:"duration" ~to_string:dur_to_string cfg.dur_list
      cfg.dur_table cfg.duration_combination
  in
  let reg_ensemble_for =
    ensemble_for ~label:"register" ~to_string:reg_to_string cfg.reg_list
      cfg.register_table cfg.register_combination
  in
  (* [ensemble_for]'s [NoCombination] branch calls [construct_ensemble]
     EAGERLY (not deferred per-variant). When REST is off, [rest_list]/
     [rest_table] are deliberately empty (see [Structure_formula.Parse]'s
     REST parsing) - calling [construct_ensemble] on a zero-row table to
     select [cfg.n_variants * uncombined_group_count] (always >= 1) groups
     from it would very likely crash, even though the result is never read.
     This guard sidesteps [construct_ensemble] entirely in that case -
     [ensemble_values_no_union] still needs one (empty) group per layer,
     matching [uncombined_group_count], so every zip/combine against the
     other per-layer arrays stays aligned regardless of REST's own mode. *)
  let rest_ensemble_for =
    match cfg.rest_mode with
    | RestOff ->
        fun _ ->
          Ensemble
            (List.init uncombined_group_count (fun i ->
                 IndexedEnsembleGroup { index = i; group = EnsembleGroup [||] }))
    | RestBeforeSoundEntry _ | RestBeforeGeneralEntry _ ->
        ensemble_for ~label:"rest" ~to_string:dur_to_string cfg.rest_list
          cfg.rest_table cfg.rest_combination
  in
  let continuing0 = initial_continuing_state ~tr:cfg.tr cfg.harmony in
  (* One [generate_variant] call per variant, [continuing] threaded from the
     last variant into the next exactly as it is threaded from layer to
     layer within one - the fresh start EMR-3 grants only belongs to a
     genuinely new variant *group* (a new seed), never to a variant within
     this one run. *)
  let (_ : continuing_state), variants =
    List.fold_left_map
      (fun continuing v ->
        let layers =
          layer_inputs cfg ~instruments:instr_ensembles.(v)
            ~entrydelays:(ed_ensemble_for v) ~performances:(perf_ensemble_for v)
            ~dynamics:(dyn_ensemble_for v) ~durations:(dur_ensemble_for v)
            ~registers:(reg_ensemble_for v) ~rests:(rest_ensemble_for v)
        in
        let layers, continuing =
          generate_variant ~variant:v cfg layers continuing
        in
        (continuing, layers))
      continuing0
      (List.init cfg.n_variants (fun v -> v))
  in
  variants

(* How many notes, across every variant/layer generated this run, hit
   HARMONY's INTERVAL principle "INTERVAL RESTRICTIONS TOO STRICT" fallback
   ([harmony_matrix_ok = false] - see [interval_next]/[note_problems]).
   Always 0 for ROW/CHORD, which never set this flag false. Surfaced as a
   run-level diagnostic (`--json`'s [render_json] in bin/main_sexp.ml) so the
   composer sees it without reading the generated score's inline "#
   IMPOSSIBLE" comments - a fact about *this run*, not about the formula's
   static shape, so it necessarily comes from an actual generation rather
   than [Structure_formula]'s own validation. *)
let count_interval_restrictions_too_strict (variants : entry list list list) =
  variants |> List.concat |> List.concat
  |> List.concat_map (fun (e : entry) -> e.notes)
  |> List.filter (fun (n : note) -> not n.diagnostics.harmony_matrix_ok)
  |> List.length
