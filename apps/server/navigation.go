package main

import (
	"fmt"
	"math"
)

// navigation is the compiled, server-owned movement boundary for one map. It
// mirrors the map layout primitives validated by the content compiler.
type navigation struct {
	CharacterRadiusM float64      `json:"character_radius_m"`
	ReturnXZ         [2]float64   `json:"return_xz"`
	SafeZone         [][2]float64 `json:"safe_zone"`
	WalkableAreas    []navArea    `json:"walkable_areas"`
	Blockers         []navBlocker `json:"blockers"`
}

type navArea struct {
	Kind     string       `json:"kind"`
	PointsXZ [][2]float64 `json:"points_xz"`
	WidthM   float64      `json:"width_m,omitempty"`
}

type navBlocker struct {
	Kind     string     `json:"kind"`
	CenterXZ [2]float64 `json:"center_xz"`
	RadiusM  float64    `json:"radius_m,omitempty"`
	SizeXZ   [2]float64 `json:"size_xz,omitempty"`
}

type circle struct {
	x, z, r float64
}

func pointInPolygon(x, z float64, polygon [][2]float64) bool {
	inside := false
	for i := range polygon {
		a := polygon[i]
		b := polygon[(i+1)%len(polygon)]
		if (a[1] > z) != (b[1] > z) {
			cross := a[0] + (z-a[1])*(b[0]-a[0])/(b[1]-a[1])
			if x < cross {
				inside = !inside
			}
		}
	}
	return inside
}

func pointSegmentDistance(px, pz, ax, az, bx, bz float64) float64 {
	dx, dz := bx-ax, bz-az
	lengthSq := dx*dx + dz*dz
	if lengthSq <= 1e-12 {
		return math.Hypot(px-ax, pz-az)
	}
	t := ((px-ax)*dx + (pz-az)*dz) / lengthSq
	t = min(1, max(0, t))
	return math.Hypot(px-(ax+dx*t), pz-(az+dz*t))
}

func polylineDistance(x, z float64, points [][2]float64) float64 {
	best := math.Inf(1)
	for i := range len(points) - 1 {
		best = min(best, pointSegmentDistance(x, z, points[i][0], points[i][1], points[i+1][0], points[i+1][1]))
	}
	return best
}

func polygonEdgeDistance(x, z float64, polygon [][2]float64) float64 {
	best := math.Inf(1)
	for i := range polygon {
		a := polygon[i]
		b := polygon[(i+1)%len(polygon)]
		best = min(best, pointSegmentDistance(x, z, a[0], a[1], b[0], b[1]))
	}
	return best
}

// inWalkable requires the character centre to keep its body radius clear of
// area edges. Corridor endpoints keep the same radius cap as their sides.
func (n *navigation) inWalkable(x, z float64) bool {
	radius := n.CharacterRadiusM
	for _, area := range n.WalkableAreas {
		switch area.Kind {
		case "polygon":
			if pointInPolygon(x, z, area.PointsXZ) && polygonEdgeDistance(x, z, area.PointsXZ) >= radius-1e-9 {
				return true
			}
		case "corridor":
			if len(area.PointsXZ) >= 2 && polylineDistance(x, z, area.PointsXZ) <= area.WidthM*0.5-radius+1e-9 {
				return true
			}
		}
	}
	return false
}

func (n *navigation) inSafeZone(x, z float64) bool {
	return pointInPolygon(x, z, n.SafeZone)
}

func blockerDistance(x, z float64, blocker navBlocker) float64 {
	if blocker.Kind == "circle" {
		return math.Hypot(x-blocker.CenterXZ[0], z-blocker.CenterXZ[1]) - blocker.RadiusM
	}
	dx := max(math.Abs(x-blocker.CenterXZ[0])-blocker.SizeXZ[0]*0.5, 0)
	dz := max(math.Abs(z-blocker.CenterXZ[1])-blocker.SizeXZ[1]*0.5, 0)
	return math.Hypot(dx, dz)
}

func (n *navigation) canStand(x, z float64, extra []circle) bool {
	if !n.inWalkable(x, z) {
		return false
	}
	radius := n.CharacterRadiusM
	for _, blocker := range n.Blockers {
		if blockerDistance(x, z, blocker) <= radius-1e-9 {
			return false
		}
	}
	for _, other := range extra {
		if math.Hypot(x-other.x, z-other.z) < other.r-1e-9 {
			return false
		}
	}
	return true
}

// resolveStep moves from a known-valid position with axis sliding. Returning
// the old position when both axes are blocked keeps callers on valid ground.
func (n *navigation) resolveStep(x, z, dx, dz float64, extra []circle) (float64, float64) {
	if n == nil {
		return x + dx, z + dz
	}
	if n.canStand(x+dx, z+dz, extra) {
		return x + dx, z + dz
	}
	if dx != 0 && n.canStand(x+dx, z, extra) {
		return x + dx, z
	}
	if dz != 0 && n.canStand(x, z+dz, extra) {
		return x, z + dz
	}
	return x, z
}

func (n *navigation) validate() error {
	if n == nil {
		return nil
	}
	if n.CharacterRadiusM <= 0 || math.IsNaN(n.CharacterRadiusM) || math.IsInf(n.CharacterRadiusM, 0) {
		return fmt.Errorf("navigation needs a positive character radius")
	}
	if len(n.WalkableAreas) == 0 || len(n.Blockers) == 0 {
		return fmt.Errorf("navigation lacks walkable areas or blockers")
	}
	if !n.inWalkable(n.ReturnXZ[0], n.ReturnXZ[1]) || !n.canStand(n.ReturnXZ[0], n.ReturnXZ[1], nil) {
		return fmt.Errorf("navigation return point is blocked")
	}
	if n.inSafeZone(n.ReturnXZ[0], n.ReturnXZ[1]) == false {
		return fmt.Errorf("navigation return point must lie inside the safe zone")
	}
	for _, area := range n.WalkableAreas {
		if area.Kind == "corridor" && area.WidthM <= n.CharacterRadiusM*2 {
			return fmt.Errorf("corridor is narrower than the character")
		}
		if len(area.PointsXZ) < 2 {
			return fmt.Errorf("walkable area needs at least two points")
		}
	}
	return nil
}
