# Used by build.sh for the arm64 device build. Keep unresolved symbols fatal.
lib="$kit/lib"
runtime_flags=(-DTLOU_PS4RECOMP=1 -I"$kit/include"
    -Xlinker -force_load -Xlinker "$lib/libPS4Recomp.a"
    "$lib/libgcn_recompiler.a" "$lib"/libspirv-cross-*.a
    "$lib/libavformat.a" "$lib/libavcodec.a" "$lib/libswresample.a" "$lib/libswscale.a"
    "$lib/libavutil.a" "$lib/libfreetype.a" -lz
    -framework MetalFX -framework CoreHaptics -framework AudioToolbox -framework AVFoundation
    -framework AVFAudio -framework ImageIO -framework VideoToolbox -framework CoreMedia
    -framework CoreVideo -framework CoreText -framework CoreFoundation -framework Security)
