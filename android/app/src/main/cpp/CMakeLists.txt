cmake_minimum_required(VERSION 3.22.1)
project("nams_spatial_dsp" LANGUAGES CXX)

add_library(nams_spatial_dsp SHARED spatial_dsp.cpp)

target_compile_features(nams_spatial_dsp PRIVATE cxx_std_17)
target_compile_options(nams_spatial_dsp PRIVATE
    -O3
    -fno-math-errno
    -fno-trapping-math
    -fno-exceptions
    -fno-rtti
    -fvisibility=hidden
)
