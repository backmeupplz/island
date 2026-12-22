// The follower that keeps an iOS member on its island, built into libwg-go
// from ios/WireGuardGo (follow_ios.go).
#ifndef ISLAND_FOLLOW_H
#define ISLAND_FOLLOW_H

enum {
    IslandHostKeep = 0,     // first: key, second: value or NULL to delete
    IslandHostApply = 1,    // first: wg-quick configuration, second: the edge's island address
    IslandHostStatus = 2,   // first: the home screen's status, as JSON
    IslandHostLog = 3,      // first: category, second: message
    IslandHostLogError = 4, // first: category, second: message
    IslandHostKept = 5,     // answers the kept entries as a JSON object, malloc'd; the follower frees it
};

// Returns NULL for every kind but IslandHostKept.
typedef char *(*island_host_fn)(void *context, int kind, const char *first, const char *second);

extern void islandFollowStart(const char *kept, island_host_fn host, void *context);
extern void islandFollowStop(void);
extern void islandFollowReload(void);
extern void islandFollowApplied(void);
extern void islandFollowApplyFailed(const char *why);
extern void islandFollowHeard(const char *runtime);
extern void islandFollowWake(void);
extern void islandFollowNetwork(const char *sites);
extern char *islandFollowStatus(void);
extern char *islandFollowKept(void);

#endif
