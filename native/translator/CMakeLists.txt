cmake_minimum_required(VERSION 3.18)
project(netme_translator CXX)
add_library(netme_translator SHARED translator.cpp)
target_compile_features(netme_translator PRIVATE cxx_std_17)
# Sempre rápido: sem otimização, uma fala levaria segundos.
target_compile_options(netme_translator PRIVATE -O3 -ffast-math -fvisibility=hidden)
target_link_options(netme_translator PRIVATE -Wl,-z,max-page-size=16384 -Wl,--gc-sections)
