#include <jni.h>

struct go_string { const char *str; long n; };
extern int wgSetEdge(struct go_string edge);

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
