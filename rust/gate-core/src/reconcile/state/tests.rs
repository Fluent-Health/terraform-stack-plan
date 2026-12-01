// state_test.go: Go checks that each variant implements the GateState interface;
// here the enum makes that structural, so the tests build each variant.
use super::*;

#[test]
fn gate_state_variants() {
    let lease = Lease {
        requester: "sa0".into(),
    };
    let gs = [
        GateState::NotClassified,
        GateState::Clean,
        GateState::Pending(Pending {
            lease: lease.clone(),
            ..Pending::default()
        }),
        GateState::Satisfied(Satisfied {
            lease,
            ..Satisfied::default()
        }),
        GateState::Blocked(Blocked {
            targets: vec![],
            lease: Lease::default(),
            by: Blocker::new(BlockReason::Denied),
        }),
    ];
    assert_eq!(gs.len(), 5);
}

#[test]
fn target_carries_observed_grant_state() {
    let tg = Target {
        class: "iam".into(),
        target: "proj-a".into(),
        grant_name: "g1".into(),
        grant: GrantState::Active,
    };
    assert_eq!(tg.grant, GrantState::Active);
}

#[test]
fn run_live_matches_go() {
    let live = |phase: &str| {
        Run {
            phase: RunPhase::parse(phase),
            ..Run::default()
        }
        .live()
    };
    assert!(live("queued"));
    assert!(live("started"));
    for phase in ["", "start_failed", "superseded", "completed", "paused"] {
        assert!(!live(phase), "{phase:?} should not be live");
    }
    // A run with no phase at all is Go's zero value: not live.
    let run: Run = serde_json::from_str(r#"{"ExecutionID":"e1"}"#).unwrap();
    assert_eq!(run.phase, RunPhase::Unset);
    assert!(!run.live());
}

#[test]
fn run_phase_round_trips() {
    for raw in [
        "",
        "queued",
        "started",
        "start_failed",
        "superseded",
        "completed",
        "paused",
    ] {
        let json = serde_json::to_string(raw).unwrap();
        let phase: RunPhase = serde_json::from_str(&json).unwrap();
        assert_eq!(phase.as_str(), raw);
        assert_eq!(serde_json::to_string(&phase).unwrap(), json);
    }
    assert!(matches!(RunPhase::parse("paused"), RunPhase::Other(_)));
    assert_eq!(RunPhase::parse(""), RunPhase::Unset);
}
