package follow

import (
	"encoding/base64"
	"time"

	"island/follow/pb"
)

// Served is a service a machine declares (lib/island/model/served.dart).
type Served struct {
	Address string
	Name    string
	URL     string
}

// Located is what home's directory says (the Located record in
// lib/follow/directory.dart). The maps and slices from home are nil when the
// directory came through the edge, and non-nil, maybe empty, when from home.
type Located struct {
	Endpoints     map[string]string
	Hub           *string
	HubName       *string
	Candidates    map[string][]string
	Starts        map[string]string
	HubCandidates []string
	HubListedAt   time.Time
	HomeHeard     map[string]int64
	Services      []Served
	LogDrain      *pb.LogDrain
	RosterVersion uint64
	RosterDigest  []byte
	At            time.Time
}

const DirectoryFreshFor = 5 * time.Minute

// LocatedFrom reads a parsed directory whose signature the caller checked;
// nil when it was issued more than five minutes from now either way.
func LocatedFrom(listed *pb.Directory, at *Deployment, now time.Time, fromHome bool) *Located {
	issued := time.Unix(listed.GetIssuedUnix(), 0)
	if now.Sub(issued).Abs() > DirectoryFreshFor {
		return nil
	}
	located := &Located{
		Endpoints:     map[string]string{},
		LogDrain:      listed.GetLogDrain(),
		RosterVersion: listed.GetRosterVersion(),
		RosterDigest:  listed.GetRosterDigest(),
		At:            now,
	}
	if hub := EndpointFrom(listed.GetHubHost(), int(listed.GetHubPort())); hub != "" {
		located.Hub = &hub
	}
	if name := listed.GetHubName(); name != "" {
		located.HubName = &name
	}
	for _, seen := range listed.GetSeen() {
		if endpoint := EndpointFrom(seen.GetHost(), int(seen.GetPort())); endpoint != "" {
			located.Endpoints[seen.GetPublicKey()] = endpoint
		}
	}
	if !fromHome {
		return located
	}
	accepted := func(candidates []*pb.Candidate) []string {
		var endpoints []string
		for _, candidate := range candidates {
			if endpoint := EndpointFrom(candidate.GetHost(), int(candidate.GetPort())); endpoint != "" {
				endpoints = append(endpoints, endpoint)
			}
		}
		return Accepted(at.Subnet(), endpoints)
	}
	located.Candidates = map[string][]string{}
	located.Starts = map[string]string{}
	for _, seen := range listed.GetSeen() {
		located.Candidates[seen.GetPublicKey()] = accepted(seen.GetCandidates())
		located.Starts[seen.GetPublicKey()] = base64.StdEncoding.EncodeToString(seen.GetStart())
	}
	located.HubCandidates = accepted(listed.GetHubCandidates())
	located.HubListedAt = issued
	located.HomeHeard = map[string]int64{}
	for _, heard := range listed.GetHeard() {
		located.HomeHeard[heard.GetPublicKey()] = heard.GetHandshakeUnix() * 1000
	}
	located.Services = []Served{}
	for _, service := range listed.GetServices() {
		located.Services = append(located.Services, Served{Address: service.GetAddress(), Name: service.GetName(), URL: service.GetUrl()})
	}
	return located
}
