(* Public-package-only American/Bermudan consumer for #120 qualification.

   It is compiled both inside Dune (ordinary three-platform suite) and outside
   it against an isolated installed source archive (candidate artifact tool).
   Each line is an exact-word record of one public outcome: binary64 results as
   IEEE-754 bit patterns, integer work counts and explicit failure classes.

   The committed expected record is a replay/portability control. It is not an
   independent accuracy witness: numerical accuracy is owned by the frozen
   reference campaigns in docs/american-qualification.md. Small grids keep the
   bytecode run short; they are not recommended production configurations. *)
open Morphiq_risk
module A = Early_exercise.Bsm
module C = A.Certified
module I = A.Implied_volatility
module W = A.Piecewise
module B = Batch.American
module P = Planner.American

let ok = function Ok x -> x | Error _ -> failwith "unexpected setup refusal"
let vol x = ok (Vol.lognormal x)
let word x = Printf.sprintf "%016Lx" (Int64.bits_of_float x)
let emit fields = print_endline (String.concat "\t" fields)
let side_name = function Side.Call -> "call" | Side.Put -> "put"

let event_side = function
  | A.Regular -> "regular"
  | A.Before_cash -> "before"
  | A.After_cash -> "after"

let failure = function
  | A.Resource_limit r -> "resource:" ^ r
  | A.Cancelled -> "cancelled"
  | A.Arithmetic_unresolved r -> "arithmetic:" ^ r
  | A.Unrepresentable -> "unrepresentable"
  | A.Nonconvergence { step; row; residual } ->
      Printf.sprintf "nonconvergence:%d:%d:%s" step row (word residual)
  | A.Accuracy_not_demonstrated r ->
      "accuracy:" ^ word r.observed_sum ^ ":" ^ word r.boundary_half_spread

let pair (a, b) = word a ^ "," ^ word b

let refinement = function
  | None -> "-"
  | Some (r : A.refinement) ->
      String.concat ","
        [
          pair r.space_changes;
          pair r.time_changes;
          pair r.domain_changes;
          (match r.event_changes with None -> "-" | Some e -> pair e);
          word r.boundary_half_spread;
          word r.observed_sum;
        ]

let work (w : A.work) =
  Printf.sprintf "%d,%d,%d,%d,%d,%s,%d,%d,%d" w.steps w.policy_solves
    w.row_visits w.largest_grid w.final_nodes (word w.final_upper_stock)
    w.finest_steps_per_slab w.domain_expansions w.switched_rows

let diagnostic f = function
  | A.Not_requested -> "not-requested"
  | A.Unavailable r -> "unavailable:" ^ r
  | A.Available x -> f x

let region_kind = function
  | A.Estimated_exercise -> "E"
  | A.Estimated_continuation -> "C"
  | A.Unresolved -> "U"

let regions rs =
  String.concat ";"
    (List.map
       (fun (r : A.region) ->
         region_kind r.kind ^ ":" ^ word r.lower_stock ^ ":"
         ^ word r.upper_stock)
       rs)

let premium (p : A.premium) =
  String.concat ","
    [
      word p.value;
      word p.european_value;
      word p.european_absolute_error;
      word p.subtraction_indicator;
    ]

let mapping = function
  | None -> "-"
  | Some (m : A.mapping) ->
      Printf.sprintf "%d,%s,%s" m.event_applications
        (word m.maximum_cell_width)
        (word m.arithmetic_indicator)

let estimate (e : A.estimated_price) =
  [
    "estimated";
    word e.value;
    e.method_name;
    word e.requested_tolerance;
    refinement e.refinement;
    mapping e.mapping;
    word e.maximum_residual;
    word e.maximum_roundoff_indicator;
    word e.boundary_arithmetic_indicator;
    work e.work;
    diagnostic regions e.exercise_regions;
    diagnostic premium e.early_exercise_premium;
  ]

let price_record id = function
  | Ok e -> emit (id :: estimate e)
  | Error f -> emit [ id; "unavailable"; failure f ]

let admission_record id = function
  | Ok _ -> emit [ id; "admitted" ]
  | Error (A.Invalid_input reason) -> emit [ id; "invalid_input"; reason ]

let limits =
  A.
    {
      max_nodes = 8192;
      max_steps = 131072;
      max_policy_solves = 1048576;
      max_row_visits = 200000000;
      max_workspace_bytes = 8388608;
      policy_iterations = 64;
    }

let configuration ?(limits = limits) ?(tolerance = 1.) () =
  ok
    (A.configure ~tolerance ~space_cells:64 ~time_steps:64 ~domain_expansions:2
       ~limits)

let pricing = configuration ()

(* The inverse divides whole-request limits across its maximum price calls; a
   coarse grid with a wide refinement target keeps the record short. *)
let inverse_pricing =
  ok
    (A.configure ~tolerance:100. ~space_cells:32 ~time_steps:32
       ~domain_expansions:2 ~limits)

let inverse_settings =
  ok
    (A.Implied_volatility.configure ~pricing:inverse_pricing ~lower:(vol 0.05)
       ~upper:(vol 0.6) ~width:0.05 ~max_evaluations:64)

let inputs ?(spot = 100.) ?(strike = 100.) ?(rate = 0.05)
    ?(dividend_yield = 0.02) ?(time_to_expiry = 1.) ?(opens_at = 0.)
    ?(sigma = 0.2) () =
  A.
    {
      spot;
      strike;
      rate;
      dividend_yield;
      time_to_expiry;
      opens_at;
      volatility = vol sigma;
    }

let regular_cash dividends =
  A.
    {
      valuation_side = Regular;
      opening_side = Regular;
      expiry_side = Regular;
      dividends;
    }

let price ?cancel ?(premium = false) ?(regions = false)
    ?(configuration = pricing) id admitted side =
  price_record
    (id ^ ":" ^ side_name side)
    (A.price ?cancel ~premium ~exercise_regions:regions configuration admitted
       side)

(* Constant-coefficient American exercise across signs, regimes and sides. *)
let constant () =
  let base = ok (A.admit (inputs ())) in
  price ~premium:true ~regions:true "constant-atm" base Side.Put;
  price ~premium:true ~regions:true "constant-atm" base Side.Call;
  price ~regions:true "negative-rates-double-boundary"
    (ok (A.admit (inputs ~rate:(-0.01) ~dividend_yield:(-0.02) ())))
    Side.Put;
  price "short-maturity"
    (ok (A.admit (inputs ~time_to_expiry:(1. /. 365.) ())))
    Side.Put;
  price "zero-volatility" (ok (A.admit (inputs ~sigma:0. ()))) Side.Put;
  price "near-zero-volatility" (ok (A.admit (inputs ~sigma:1e-4 ()))) Side.Put;
  price "deep-tail" (ok (A.admit (inputs ~strike:40. ()))) Side.Put;
  price "zero-spot" (ok (A.admit (inputs ~spot:0. ()))) Side.Put;
  price "zero-rate-yield"
    (ok (A.admit (inputs ~rate:0. ~dividend_yield:0. ())))
    Side.Call;
  price "forward-start" (ok (A.admit (inputs ~opens_at:0.5 ()))) Side.Put

(* Liquidator cash dividends, large payments and coincident event sides. *)
let cash () =
  let one = regular_cash [| A.{ time = 0.5; amount = 3. } |] in
  let constant = inputs ~dividend_yield:0. () in
  let admitted = ok (A.admit_cash constant one) in
  price "cash-one" admitted Side.Call;
  price "cash-one" admitted Side.Put;
  price "cash-large"
    (ok
       (A.admit_cash constant
          (regular_cash [| A.{ time = 0.25; amount = 150. } |])))
    Side.Put;
  price "cash-zero-amount"
    (ok
       (A.admit_cash constant
          (regular_cash [| A.{ time = 0.5; amount = 0. } |])))
    Side.Call;
  let valuation_date =
    A.
      {
        valuation_side = Before_cash;
        opening_side = Before_cash;
        expiry_side = Regular;
        dividends =
          [| { time = 0.; amount = 2. }; { time = 0.75; amount = 2. } |];
      }
  in
  price "cash-valuation-date"
    (ok (A.admit_cash constant valuation_date))
    Side.Call;
  admission_record "cash-missing-side"
    (A.admit_cash constant (regular_cash [| A.{ time = 0.; amount = 1. } |]));
  admission_record "cash-unsorted"
    (A.admit_cash constant
       (regular_cash
          [| A.{ time = 0.5; amount = 1. }; A.{ time = 0.25; amount = 1. } |]))

(* Finite exercise rights, including both sides of one cash date. *)
let bermudan () =
  let base = inputs () in
  let quarterly =
    Array.map
      (fun time -> A.{ time; side = Regular })
      [| 0.; 0.25; 0.5; 0.75; 1. |]
  in
  let admitted = ok (A.admit_bermudan base quarterly) in
  price "bermudan-quarterly" admitted Side.Put;
  price "bermudan-quarterly" admitted Side.Call;
  let cash = regular_cash [| A.{ time = 0.5; amount = 2. } |] in
  let coincident =
    A.
      [|
        { time = 0.; side = Regular };
        { time = 0.5; side = Before_cash };
        { time = 0.5; side = After_cash };
        { time = 1.; side = Regular };
      |]
  in
  price "bermudan-coincident-cash"
    (ok (A.admit_bermudan ~cash (inputs ~dividend_yield:0. ()) coincident))
    Side.Call;
  let terminal = A.[| { time = 1.; side = Regular } |] in
  let terminal_inputs = inputs ~opens_at:1. () in
  price "bermudan-terminal-only"
    (ok (A.admit_bermudan terminal_inputs terminal))
    Side.Put;
  admission_record "bermudan-duplicate"
    (A.admit_bermudan base
       A.
         [|
           { time = 0.; side = Regular };
           { time = 0.; side = Regular };
           { time = 1.; side = Regular };
         |]);
  admission_record "bermudan-missing-expiry"
    (A.admit_bermudan base A.[| { time = 0.; side = Regular } |]);
  match ok (A.admit_bermudan base quarterly) |> A.exercise_schedule with
  | Some s ->
      emit
        [
          "bermudan-schedule-copy";
          String.concat ";"
            (Array.to_list
               (Array.map
                  (fun (e : A.exercise_instant) ->
                    word e.time ^ ":" ^ event_side e.side)
                  s));
        ]
  | None -> failwith "Bermudan schedule missing"

(* Piecewise right-continuous coefficients with original-knot identity. *)
let piecewise () =
  let rate =
    ok (W.Rate.create ~horizon:1. ~initial:0.03 ~changes:[| (0.5, 0.06) |])
  and yield =
    ok (W.Yield.create ~horizon:1. ~initial:0.01 ~changes:[| (0.25, 0.02) |])
  and volatility =
    ok
      (W.Volatility.create ~horizon:1. ~initial:(vol 0.25)
         ~changes:[| (0.75, vol 0.15) |])
  in
  let inputs =
    W.
      {
        spot = 100.;
        strike = 100.;
        rate;
        dividend_yield = yield;
        time_to_expiry = 1.;
        opens_at = 0.;
        volatility;
      }
  in
  let admitted = ok (W.admit inputs) in
  List.iter
    (fun side ->
      price_record
        ("piecewise:" ^ side_name side)
        (W.price pricing admitted side))
    [ Side.Put; Side.Call ];
  let cash = regular_cash [| A.{ time = 0.5; amount = 2. } |] in
  price_record "piecewise-cash-knot:put"
    (W.price pricing (ok (W.admit_cash inputs cash)) Side.Put);
  admission_record "piecewise-horizon-mismatch"
    (W.admit
       {
         inputs with
         rate = ok (W.Rate.create ~horizon:2. ~initial:0.03 ~changes:[||]);
       });
  emit
    [
      "piecewise-knot-copy";
      String.concat ";"
        (Array.to_list
           (Array.map
              (fun (t, r) -> word t ^ ":" ^ word r)
              (W.Rate.changes rate)));
    ]

let certified_error = function
  | C.Invalid_accuracy -> "invalid_accuracy"
  | C.Unsupported_capability C.Cash_specification -> "unsupported:cash"
  | C.Unsupported_capability C.General_stopping -> "unsupported:general"
  | C.Arithmetic_unresolved -> "arithmetic_unresolved"
  | C.Accuracy_exceeded -> "accuracy_exceeded"
  | C.Cancelled -> "cancelled"

let reduction = function
  | C.Expiry -> "expiry"
  | C.Terminal_only -> "terminal_only"
  | C.No_early_exercise_call -> "no_early_exercise_call"

let certified_record id = function
  | Ok (p : C.price) ->
      emit
        [
          id;
          "certified";
          word p.value;
          word p.absolute_error;
          reduction p.reduction;
        ]
  | Error e -> emit [ id; "refused"; certified_error e ]

(* Exact-model reductions and their explicit capability refusals. *)
let certified () =
  let max_error = ok (C.absolute_error_limit 1e-9) in
  let certify ?cancel ?(max_error = max_error) id admitted side =
    certified_record id (C.price ?cancel admitted side ~max_error)
  in
  certify "certified-zero-yield-call"
    (ok (A.admit (inputs ~dividend_yield:0. ())))
    Side.Call;
  certify "certified-expiry"
    (ok (A.admit (inputs ~time_to_expiry:0. ())))
    Side.Put;
  certify "certified-terminal-bermudan"
    (ok
       (A.admit_bermudan (inputs ~opens_at:1. ())
          A.[| { time = 1.; side = Regular } |]))
    Side.Put;
  certify "certified-general-put" (ok (A.admit (inputs ()))) Side.Put;
  certify "certified-cash-record"
    (ok (A.admit_cash (inputs ~dividend_yield:0. ()) (regular_cash [||])))
    Side.Call;
  certify "certified-exact-zero-limit"
    ~max_error:(ok (C.absolute_error_limit 0.))
    (ok (A.admit (inputs ~dividend_yield:0. ())))
    Side.Call;
  certify "certified-cancelled"
    ~cancel:(fun () -> true)
    (ok (A.admit (inputs ~dividend_yield:0. ())))
    Side.Call;
  emit
    [
      "certified-invalid-limit";
      (match C.absolute_error_limit Float.nan with
      | Ok _ -> "accepted"
      | Error e -> certified_error e);
    ]

let greek_name = function
  | A.Delta -> "delta"
  | A.Gamma -> "gamma"
  | A.Vega -> "vega"
  | A.Rho -> "rho"
  | A.Theta -> "theta"

let greek_diagnostics (d : A.greek_diagnostics) =
  String.concat ","
    [
      refinement d.derivative_refinement;
      (match d.bump_changes with None -> "-" | Some b -> pair b);
      word d.stencil_change;
      word d.arithmetic_indicator;
      word d.amplified_price_indicator;
    ]

let greek_outcome = function
  | A.Greek_estimate g ->
      [
        "estimate"; word g.value; g.method_name; greek_diagnostics g.diagnostics;
      ]
  | A.Greek_unavailable reason -> [ "unavailable"; reason ]
  | A.Greek_failure f -> [ "failure"; failure f ]
  | A.Greek_accuracy_not_demonstrated d ->
      [ "accuracy_not_demonstrated"; greek_diagnostics d ]

let greeks_record id = function
  | Error f -> emit [ id; "failure"; failure f ]
  | Ok (g : A.estimated_greeks) ->
      emit ((id ^ ":base") :: estimate g.price);
      List.iter
        (fun (q, outcome) ->
          emit ((id ^ ":" ^ greek_name q) :: greek_outcome outcome))
        g.greeks;
      List.iter
        (fun (p : A.perturbation_price) ->
          emit
            [
              id ^ ":perturbation:" ^ greek_name p.quantity;
              word p.shift;
              word p.price.value;
            ])
        g.perturbation_prices

let all_greeks =
  ok
    (A.configure_greeks
       [
         ok (A.request_greek ~tolerance:0.5 A.Delta);
         ok (A.request_greek ~tolerance:0.5 A.Gamma);
         ok (A.request_greek ~bump:0.0078125 ~tolerance:5. A.Vega);
         ok (A.request_greek ~bump:0.0078125 ~tolerance:5. A.Rho);
         ok (A.request_greek ~tolerance:0.5 A.Theta);
       ])

let greeks () =
  greeks_record "greeks-constant-put"
    (A.greeks pricing all_greeks (ok (A.admit (inputs ()))) Side.Put);
  greeks_record "greeks-cash-call"
    (A.greeks pricing all_greeks
       (ok
          (A.admit_cash
             (inputs ~dividend_yield:0. ())
             (regular_cash [| A.{ time = 0.5; amount = 3. } |])))
       Side.Call);
  emit
    [
      "greek-request-rejections";
      (match A.request_greek ~bump:0.01 ~tolerance:1. A.Delta with
      | Ok _ -> "accepted"
      | Error e -> e);
      (match A.request_greek ~tolerance:1. A.Vega with
      | Ok _ -> "accepted"
      | Error e -> e);
      (match A.configure_greeks [] with Ok _ -> "accepted" | Error e -> e);
    ]

let inverse_error = function
  | I.Invalid_quote -> "invalid_quote"
  | I.Invalid_configuration r -> "invalid_configuration:" ^ r
  | I.Unsupported_cash_put -> "unsupported_cash_put"
  | I.No_solution I.Below_immediate_payoff -> "no_solution:below_payoff"
  | I.No_solution I.Above_global_cap -> "no_solution:above_cap"
  | I.No_solution I.Incompatible_constant_price -> "no_solution:constant"
  | I.Non_identifiable I.Expiry -> "non_identifiable:expiry"
  | I.Non_identifiable I.Absorbing_stock -> "non_identifiable:absorbing"
  | I.Non_identifiable I.Zero_strike -> "non_identifiable:zero_strike"
  | I.Estimated_outside_search_range I.Below -> "outside:below"
  | I.Estimated_outside_search_range I.Above -> "outside:above"
  | I.Price_uncertainty_or_plateau -> "uncertainty_or_plateau"
  | I.Inconsistent_prices -> "inconsistent_prices"
  | I.Pricing_failed f -> "pricing_failed:" ^ failure f
  | I.Evaluation_limit -> "evaluation_limit"
  | I.Unrepresentable_progress -> "unrepresentable_progress"
  | I.Cancelled -> "cancelled"

let observation (o : I.observation) =
  word (Vol.to_float o.volatility)
  ^ ":" ^ word o.price.value ^ ":"
  ^ word o.uncertainty_indicator

let inverse_record id = function
  | Ok (i : I.estimated_interval) ->
      emit
        [
          id;
          "estimated";
          observation i.lower;
          observation i.upper;
          word i.requested_width;
          string_of_int i.evaluations;
        ]
  | Error e -> emit [ id; "refused"; inverse_error e ]

let inverse () =
  let settings = inverse_settings in
  let admitted = ok (A.admit (inputs ())) in
  let quote x = ok (I.quote x) in
  let solve ?cancel id admitted side q =
    inverse_record id (I.solve ?cancel settings admitted side (quote q))
  in
  solve "iv-constant-put" admitted Side.Put 7.;
  solve "iv-constant-call" admitted Side.Call 9.;
  solve "iv-below-payoff" (ok (A.admit (inputs ~strike:150. ()))) Side.Put 10.;
  solve "iv-cash-put"
    (ok
       (A.admit_cash
          (inputs ~dividend_yield:0. ())
          (regular_cash [| A.{ time = 0.5; amount = 3. } |])))
    Side.Put 7.;
  solve "iv-cancelled" ~cancel:(fun () -> true) admitted Side.Put 7.;
  emit
    [
      "iv-invalid-quote";
      (match I.quote (-1.) with
      | Ok _ -> "accepted"
      | Error e -> inverse_error e);
    ]

(* Explicit refusal classes: resources, cancellation and admission. *)
let failures () =
  let admitted = ok (A.admit (inputs ())) in
  price "resource-steps"
    ~configuration:(configuration ~limits:{ limits with max_steps = 8 } ())
    admitted Side.Put;
  price "resource-workspace"
    ~configuration:
      (configuration ~limits:{ limits with max_workspace_bytes = 1024 } ())
    admitted Side.Put;
  price "strict-refinement"
    ~configuration:(configuration ~tolerance:1e-12 ())
    admitted Side.Put;
  price "cancelled" ~cancel:(fun () -> true) admitted Side.Put;
  admission_record "negative-spot" (A.admit (inputs ~spot:(-1.) ()));
  admission_record "nan-rate" (A.admit (inputs ~rate:Float.nan ()));
  admission_record "opening-after-expiry" (A.admit (inputs ~opens_at:2. ()));
  emit
    [
      "invalid-configuration";
      (match
         A.configure ~tolerance:0. ~space_cells:32 ~time_steps:32
           ~domain_expansions:2 ~limits
       with
      | Ok _ -> "accepted"
      | Error e -> e);
    ]

let batch_error = function
  | B.Pricing f -> "pricing:" ^ failure f
  | B.Certification e -> "certification:" ^ certified_error e
  | B.Inverse e -> "inverse:" ^ inverse_error e

let batch_outcome (B.Outcome (operation, result)) =
  match (operation, result) with
  | B.Price _, Ok e -> String.concat "|" ("price" :: estimate e)
  | B.Greeks _, Ok g ->
      String.concat "|"
        ("greeks" :: word g.price.value
        :: List.map
             (fun (q, o) ->
               greek_name q ^ "=" ^ String.concat "/" (greek_outcome o))
             g.greeks)
  | B.Implied _, Ok i ->
      String.concat "|"
        [
          "implied";
          observation i.lower;
          observation i.upper;
          string_of_int i.evaluations;
        ]
  | B.Certified_price _, Ok (c : C.price) ->
      String.concat "|" [ "certified"; word c.value; word c.absolute_error ]
  | _, Error e -> "error|" ^ batch_error e

let batch_rows label rows =
  Array.iter
    (fun (row : B.row) ->
      emit (label :: row.id :: List.map batch_outcome row.outcomes))
    rows

let delta_only =
  ok (A.configure_greeks [ ok (A.request_greek ~tolerance:0.5 A.Delta) ])

let batch () =
  let constant = ok (A.admit (inputs ())) in
  let zero_yield = ok (A.admit (inputs ~dividend_yield:0. ())) in
  let piecewise =
    ok
      (W.admit
         W.
           {
             spot = 100.;
             strike = 95.;
             rate = ok (Rate.create ~horizon:1. ~initial:0.04 ~changes:[||]);
             dividend_yield =
               ok (Yield.create ~horizon:1. ~initial:0.01 ~changes:[||]);
             time_to_expiry = 1.;
             opens_at = 0.;
             volatility =
               ok
                 (Volatility.create ~horizon:1. ~initial:(vol 0.2)
                    ~changes:[| (0.5, vol 0.3) |]);
           })
  in
  let estimate =
    B.Output (B.Price { pricing; premium = false; exercise_regions = false })
  in
  let settings = inverse_settings in
  let requests =
    [|
      B.Request
        {
          id = "constant-put";
          model = B.Constant constant;
          side = Side.Put;
          outputs =
            [
              estimate;
              B.Output (B.Greeks (pricing, delta_only));
              B.Output (B.Implied (settings, ok (I.quote 7.)));
              B.Output (B.Certified_price (ok (C.absolute_error_limit 1e-9)));
            ];
        };
      B.Request
        {
          id = "zero-yield-call";
          model = B.Constant zero_yield;
          side = Side.Call;
          outputs =
            [
              estimate;
              B.Output (B.Certified_price (ok (C.absolute_error_limit 1e-9)));
            ];
        };
      B.Request
        {
          id = "piecewise-put";
          model = B.Piecewise piecewise;
          side = Side.Put;
          outputs = [ estimate ];
        };
    |]
  in
  let batch_limits =
    B.
      {
        max_requests = 3;
        max_outputs = 7;
        max_solver_workspace_bytes = limits.max_workspace_bytes;
      }
  in
  let compiled = ok (B.compile ~limits:batch_limits requests) in
  requests.(0) <- requests.(2);
  emit [ "batch-length"; string_of_int (B.length compiled) ];
  let first = B.execute compiled in
  batch_rows "batch" first;
  emit
    [
      "batch-reexecution-identical";
      string_of_bool
        (Array.for_all2
           (fun (a : B.row) (b : B.row) ->
             a.id = b.id
             && List.map batch_outcome a.outcomes
                = List.map batch_outcome b.outcomes)
           first (B.execute compiled));
    ];
  batch_rows "batch-cancelled" (B.execute ~cancel:(fun () -> true) compiled);
  emit
    [
      "batch-duplicate-id";
      (match
         B.compile ~limits:batch_limits [| requests.(1); requests.(1) |]
       with
      | Ok _ -> "accepted"
      | Error e -> e);
    ];
  emit
    [
      "batch-output-limit";
      (match
         B.compile
           ~limits:{ batch_limits with max_outputs = 1 }
           [| requests.(1) |]
       with
      | Ok _ -> "accepted"
      | Error e -> e);
    ]

let planner_error = function
  | P.Post_expiry -> "post_expiry"
  | P.Admission (A.Invalid_input r) -> "admission:" ^ r
  | P.Volatility r -> "volatility:" ^ Refusal.to_string r
  | P.Scalar e -> "scalar:" ^ batch_error e

let planner_outcome (P.Outcome (operation, result)) =
  match result with
  | Ok x -> batch_outcome (B.Outcome (operation, Ok x))
  | Error e -> "error|" ^ planner_error e

let planner_row (r : P.row) =
  String.concat "\t"
    ([
       string_of_int r.scenario_id;
       string_of_int r.instrument_index;
       r.instrument_id;
       r.factor_id;
       r.currency;
       word r.quantity;
     ]
    @ List.map planner_outcome r.outcomes)

let stop = function
  | Planner.Complete -> "complete"
  | Planner.Cancelled -> "cancelled"
  | Planner.Sink_failure r -> "sink_failure:" ^ r
  | Planner.Worker_failure r -> "worker_failure:" ^ r

let planner () =
  let price =
    B.Output (B.Price { pricing; premium = false; exercise_regions = false })
  in
  let position ?(cash = None)
      ?(exercise =
        P.American
          { opening = { day = 0; side = A.Regular }; expiry_side = A.Regular })
      id side model outputs =
    P.Position
      {
        id;
        factor = "S";
        currency = "USD";
        quantity = -2.;
        strike = 100.;
        expiry_day = 365;
        side;
        model;
        exercise;
        cash;
        outputs;
      }
  in
  let constant =
    P.Constant { rate = 0.05; dividend_yield = 0.02; volatility = vol 0.2 }
  in
  let portfolio =
    [|
      position "american-put" Side.Put constant [ price ];
      position "cash-call" Side.Call
        (P.Constant { rate = 0.05; dividend_yield = 0.; volatility = vol 0.2 })
        ~cash:(Some P.[| { day = 180; amount = 3. } |])
        [ price ];
      position "bermudan-put" Side.Put constant
        ~exercise:
          (P.Bermudan
             P.
               [|
                 { day = 0; side = A.Regular };
                 { day = 182; side = A.Regular };
                 { day = 365; side = A.Regular };
               |])
        [ price ];
      position "piecewise-put" Side.Put
        (P.Piecewise
           {
             rate = { initial = 0.04; changes = [| (182, 0.05) |] };
             dividend_yield = { initial = 0.01; changes = [||] };
             volatility = { initial = vol 0.2; changes = [| (91, vol 0.25) |] };
           })
        [ price ];
    |]
  in
  let point ?(shocks = []) offset_days = Scenario.{ offset_days; shocks } in
  let scenarios =
    ok
      (Scenario.paired
         [|
           point 0;
           point 30
             ~shocks:
               [
                 Scenario.{ factor = "S"; field = Spot; adjustment = Scale 1.1 };
               ];
           point 400;
         |])
  in
  let limits =
    P.
      {
        max_instruments = 8;
        max_market_factors = 2;
        max_scenarios = 4;
        max_calculations = 64;
        tile_rows = 2;
        max_workers = 2;
        max_buffered_results = 8;
        max_solver_workspace_bytes = limits.max_workspace_bytes;
        max_schedule_events = 16;
      }
  in
  let plan =
    ok
      (P.compile ~snapshot_id:"installed-american" ~base_day:0
         ~day_count:Planner.Actual_365_fixed ~cash_at_valuation:P.Before_payment
         ~portfolio
         ~market:P.[| { name = "S"; spot = 100. } |]
         ~scenarios ~limits)
  in
  let x = P.explain plan in
  emit
    [
      "planner-explain";
      string_of_int x.instruments;
      string_of_int x.scenarios;
      string_of_int x.calculations;
      string_of_int x.tiles;
      string_of_int x.buffered_results;
      x.convention;
    ];
  let run ?(cancel_after = -1) workers =
    let c = Planner.cancellation () and rows = ref [] and finished = ref "-" in
    let completion =
      P.execute plan ~workers ~cancellation:c ~sink:(function
        | P.Row r ->
            rows := planner_row r :: !rows;
            if List.length !rows = cancel_after then Planner.cancel c;
            Ok ()
        | P.Finished f ->
            finished := stop f.stop;
            Ok ())
    in
    ( List.rev !rows,
      Printf.sprintf "%s,%d,%d,%s" (stop completion.stop)
        completion.rows_committed completion.calculations_committed !finished )
  in
  let serial, serial_completion = run 1 in
  let parallel, parallel_completion = run 2 in
  List.iter (fun r -> emit [ "planner-row"; r ]) serial;
  emit [ "planner-serial"; serial_completion ];
  emit
    [
      "planner-workers-identical";
      string_of_bool
        (serial = parallel && serial_completion = parallel_completion);
    ];
  let tiles =
    List.concat
      (List.init x.tiles (fun i ->
           Array.to_list
             (Array.map planner_row (ok (P.evaluate_tile plan (P.tile plan i))))))
  in
  emit [ "planner-tiles-identical"; string_of_bool (tiles = serial) ];
  let prefix, cancelled = run ~cancel_after:3 1 in
  emit [ "planner-cancelled"; string_of_int (List.length prefix); cancelled ];
  emit
    [
      "planner-cancelled-prefix";
      string_of_bool
        (prefix = List.filteri (fun i _ -> i < List.length prefix) serial);
    ]

let () =
  emit [ "installed-american"; "v1"; Morphiq_risk.version ];
  constant ();
  cash ();
  bermudan ();
  piecewise ();
  certified ();
  greeks ();
  inverse ();
  failures ();
  batch ();
  planner ()
