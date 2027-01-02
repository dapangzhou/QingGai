#!/bin/bash
# Offline only. The app entry point and live rewrite path are disabled in these builds.
set -euo pipefail
cd "$(dirname "$0")"
base=${TMPDIR:-/tmp}
tmp="$(mktemp -d "${base%/}/QingGai-tests.XXXXXXXX")"
trap 'rm -rf "$tmp"' EXIT
flags=(-swift-version 5 -target arm64-apple-macosx14.0 -D QINGGAI_TEST
       -parse-as-library -whole-module-optimization -Onone)
core=(Sources/{Engine,Context,Policy,Audit,Services,ModelAPI,V4Core}.swift)
ui=("${core[@]}" Sources/{Composer,Motion,Placement,Ribbon,Mist,Panel}.swift)
shots="$tmp/shots"
if [[ -n "${QINGGAI_TEST_OUTPUT:-}" ]]; then
    shots="$QINGGAI_TEST_OUTPUT"
    # Never overwrite a previous run or leave files in a shared directory.
    mkdir -m 700 "$shots"
    echo "Screenshots: $shots"
fi

run_test() {
    local suite="$1"
    shift
    echo "==> $suite"
    local binary="$tmp/$suite"
    swiftc "${flags[@]}" "$@" "Tests/$suite.swift" -o "$binary"
    local dir="$shots/$suite"
    case "$suite" in
        PlacementChecks)
            local domain="local.qinggai.dragtests.$(uuidgen)"
            "$binary" "$domain"
            "$binary" "$domain" --read
            ;;
        InteractionChecks|DeckChecks|Views|StudioChecks|WorkbenchChecks)
            mkdir -p "$dir"
            "$binary" "$dir"
            ;;
        *) "$binary" ;;
    esac
}

run_group() {
    case "$1" in
        check)
            run_test ServiceChecks "${core[@]}"
            run_test Checks "${core[@]}"
            run_test ContextChecks "${core[@]}" Sources/{Composer,Transcript}.swift
            run_test UpgradeChecks "${core[@]}"
            run_test V4Checks "${core[@]}"
            run_test RevisionChecks "${core[@]}"
            run_test AnswerBoundaryChecks "${core[@]}"
            run_test IntentChecks "${core[@]}"
            run_test GuardrailChecks "${core[@]}"
            run_test HardConditionChecks "${core[@]}"
            run_test FinalDecisionChecks "${core[@]}"
            run_test ScopeChecks "${core[@]}"
            run_test PathChecks "${core[@]}"
            run_test EquivalenceChecks "${core[@]}"
            run_test ComparisonChecks "${core[@]}" Sources/Comparison.swift
            run_test StreamChecks "${core[@]}"
            ;;
        quality) run_test QualityChecks "${core[@]}" ;;
        focus) run_test FocusChecks "${core[@]}" ;;
        semantic) run_test SemanticChecks "${core[@]}" ;;
        replay) run_test SemanticReplay "${core[@]}"; run_test V4ReplayChecks "${core[@]}" ;;
        mist) run_test MistChecks "${ui[@]}" ;;
        placement) run_test PlacementChecks "${ui[@]}" ;;
        interaction) run_test InteractionChecks "${ui[@]}" Sources/Playground.swift ;;
        deck) run_test WriteChecks Sources/*.swift; run_test DestinationChecks Sources/*.swift; run_test DeckChecks Sources/*.swift ;;
        views) run_test Views Sources/*.swift; run_test StudioChecks Sources/*.swift; run_test ConfirmationChecks Sources/*.swift
            run_test RecordSearchChecks Sources/*.swift
            run_test ReuseChecks Sources/*.swift
            run_test PreviewActionChecks Sources/*.swift
            run_test WorkbenchChecks Sources/*.swift ;;
        sheet) run_test SheetChecks Sources/*.swift ;;
        lab)
            echo "==> MotionLab"
            swiftc "${flags[@]}" 动画实验室/Sources/*.swift 动画实验室/Tests/*.swift -o "$tmp/MotionLab"
            "$tmp/MotionLab" --verify
            ;;
        core) for group in check quality focus semantic replay; do run_group "$group"; done ;;
        ui) for group in mist placement interaction deck views; do run_group "$group"; done ;;
        all) run_group core; run_group ui; run_group lab ;;
        *) echo "Usage: bash test.sh [all|core|ui|lab|check|quality|focus|semantic|replay|mist|placement|interaction|deck|views|sheet]" >&2; exit 2 ;;
    esac
}
run_group "${1:-all}"
