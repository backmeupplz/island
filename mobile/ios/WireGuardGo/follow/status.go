package follow

// Restart is how the tunnel's restart stands; RetryAt is in milliseconds
// since the epoch.
type Restart struct {
	Attempt  int
	Starting bool
	RetryAt  int64
}

func orNil(text string) any {
	if text == "" {
		return nil
	}
	return text
}

func pointerOrNil(text *string) any {
	if text == nil {
		return nil
	}
	return *text
}

// Message is the status the app shows, the map PlanMessage.message builds in
// lib/island/model/status.dart.
func (p Plan) Message(failure, pairing *string, restart Restart) map[string]any {
	homeHeard := map[string]any{}
	for key, at := range p.HomeHeard {
		homeHeard[key] = at
	}
	services := []any{}
	for _, service := range p.Services {
		services = append(services, map[string]any{"address": service.Address, "name": service.Name, "url": service.URL})
	}
	mine := Addresses(p.Locals)
	fellows := []any{}
	for _, fellow := range p.Neighbours {
		reach := fellow.Reach()
		reachable := true
		if reach != "" && endpointLan(reach) {
			reachable = Reaches(mine, reach)
		} else if reach != "" {
			reachable = Carries(mine, reach)
		}
		fellows = append(fellows, map[string]any{
			"name":      fellow.Name,
			"address":   fellow.Address,
			"publicKey": fellow.PublicKey,
			"direct":    p.Direct[fellow.PublicKey],
			"online":    p.ListedFresh && p.Listed[fellow.PublicKey],
			"endpoint":  orNil(reach),
			"heard":     p.Heard[fellow.PublicKey],
			"machine":   fellow.Machine,
			"paired":    WireGuardKey(fellow.PresharedKey),
			"reachable": reachable,
		})
	}
	return map[string]any{
		"address":   p.Address,
		"hub":       orNil(p.HubReach()),
		"hubName":   orNil(p.HubName),
		"hubHeard":  p.Heard[p.Hub.PublicKey],
		"home":      p.HubFresh,
		"seen":      p.HubSeen,
		"edge":      orNil(p.Edge.Endpoint),
		"edgeHeard": p.Heard[p.Edge.PublicKey],
		"failure":   pointerOrNil(failure),
		"pairing":   pointerOrNil(pairing),
		"starting":  restart.Starting,
		"attempt":   restart.Attempt,
		"retryAt":   restart.RetryAt,
		"homeHeard": homeHeard,
		"services":  services,
		"fellows":   fellows,
	}
}
