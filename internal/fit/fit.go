// Package fit deterministically reduces a model.Report so its rendered size
// fits a byte budget, degrading the largest attribute diffs first, then
// falling back through a report-level terminal cascade.
package fit

import (
	"fmt"

	"github.com/Fluent-Health/terraform-stack-plan/internal/model"
	"github.com/Fluent-Health/terraform-stack-plan/internal/render"
)

// Fit mutates r in place. budget <= 0 disables reduction. It returns whether
// the rendered report fits within budget. r must be in model.ModeFull on entry.
func Fit(r *model.Report, budget int) (fits bool) {
	if budget <= 0 {
		return true
	}
	// Phase 1: per-attribute largest-first degradation. Render once, then keep
	// the size current from the one resource row each step changes: rendering
	// the whole report after every step made this quadratic in the plan size.
	n := size(r)
	for {
		for n > budget {
			s, c, f := largestDegradable(r)
			if f == nil {
				break // everything minimal; fall to cascade
			}
			if !s.Counts.AnyChange() { // stack not rendered, size unchanged
				f.Selected++
				continue
			}
			before := render.ResourceBytes(*c, r.DetailsOpen)
			f.Selected++
			n += render.ResourceBytes(*c, r.DetailsOpen) - before
		}
		// One full render, so the result never rests on the running total. If
		// the total drifted, keep shrinking from the true size rather than
		// dropping to the cascade while attributes could still be degraded.
		actual := size(r)
		if actual == n {
			break
		}
		n = actual
	}
	if n <= budget {
		return true
	}

	// Phase 2: terminal cascade. Capture the pre-cascade size for the "needs"
	// figure before mode changes shrink the rendered output.
	need := n

	r.Mode = model.ModeSummaryOnly
	r.Notice = "⚠️ Per-stack detail omitted to fit GitHub's size limit (see CI logs / artifact)."
	if size(r) <= budget {
		return true
	}

	r.Mode = model.ModeMinimal
	r.Notice = fmt.Sprintf("⚠️ Per-stack table omitted: report needs ~%s, budget %s.", humanBytes(need), humanBytes(budget))
	// Best-effort floor: emit minimal regardless of whether it fits.
	return size(r) <= budget
}

// humanBytes formats a byte count as "N B" under 1KB, else "N KB".
func humanBytes(n int) string {
	if n < 1024 {
		return fmt.Sprintf("%d B", n)
	}
	return fmt.Sprintf("%d KB", n/1024)
}

// size renders r and returns its byte length.
func size(r *model.Report) int { return len(render.Render(*r)) }

// largestDegradable returns the not-yet-minimal block field with the largest
// current variant, with the stack and change that hold it. Leaf-only fields
// are skipped. Iteration is in (stack, change, field) order and ties keep the
// earliest, so selection is deterministic.
func largestDegradable(r *model.Report) (*model.Stack, *model.Change, *model.Field) {
	var bestS *model.Stack
	var bestC *model.Change
	var best *model.Field
	bestBytes := -1
	for si := range r.Stacks {
		for ci := range r.Stacks[si].Changes {
			fields := r.Stacks[si].Changes[ci].Fields
			for fi := range fields {
				f := &fields[fi]
				if !f.IsBlock() || f.AtLast() {
					continue
				}
				if bb := f.Sel().Bytes; bb > bestBytes {
					bestS, bestC, best = &r.Stacks[si], &r.Stacks[si].Changes[ci], f
					bestBytes = bb
				}
			}
		}
	}
	return bestS, bestC, best
}
