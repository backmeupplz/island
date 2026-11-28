#include <jni.h>

struct go_string { const char *str; long n; };
extern int wgSetEdge(struct go_string edge);
extern int wgSetDns(struct go_string resolver, struct go_string servers);

JNIEXPORT jint JNICALL Java_org_purplenoodlesoop_island_island_1tunnel_Island_wgSetEdge(JNIEnv *env, jclass c, jstring edge)
{
	const char *edge_str = (*env)->GetStringUTFChars(env, edge, 0);
	size_t edge_len = (*env)->GetStringUTFLength(env, edge);
	int ret = wgSetEdge((struct go_string){
		.str = edge_str,
		.n = edge_len
	});
	(*env)->ReleaseStringUTFChars(env, edge, edge_str);
	return ret;
}

JNIEXPORT jint JNICALL Java_org_purplenoodlesoop_island_island_1tunnel_Island_wgSetDns(JNIEnv *env, jclass c, jstring resolver, jstring servers)
{
	const char *resolver_str = (*env)->GetStringUTFChars(env, resolver, 0);
	size_t resolver_len = (*env)->GetStringUTFLength(env, resolver);
	const char *servers_str = (*env)->GetStringUTFChars(env, servers, 0);
	size_t servers_len = (*env)->GetStringUTFLength(env, servers);
	int ret = wgSetDns((struct go_string){
		.str = resolver_str,
		.n = resolver_len
	}, (struct go_string){
		.str = servers_str,
		.n = servers_len
	});
	(*env)->ReleaseStringUTFChars(env, servers, servers_str);
	(*env)->ReleaseStringUTFChars(env, resolver, resolver_str);
	return ret;
}
