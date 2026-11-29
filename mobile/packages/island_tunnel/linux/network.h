#ifndef ISLAND_TUNNEL_NETWORK_H_
#define ISLAND_TUNNEL_NETWORK_H_

#include <flutter_linux/flutter_linux.h>

#include <string>
#include <vector>

namespace island {

std::vector<std::string> addresses();

void watch_network(FlBinaryMessenger* messenger, FlMethodCodec* codec);

}

#endif
