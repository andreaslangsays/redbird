#pragma once
#include <array>

namespace redbird::original_controls {
// Reconstructed from initializer0x100046b0, table0x10054550. The original
// channel/send law is ~0.37 dB per seven-bit step, NOT x*x.
// Compile-time preparation avoids runtime initialization, pow/exp and locks.
inline constexpr std::array<float,128> mixer_level = [] {
    std::array<float,128> values{};
    values[127]=1;
    for(int i=126;i>0;--i)values[i]=float(double(values[i+1])*(1-double(1.f/24)));
    return values;
}();
}
