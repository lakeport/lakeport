/* Exact opaque colours from authored hex and legacy encoded-sRGB interpolation. */
static void run_matrix(void) {
    begin_case("full-hd", "fullhd", 1920, 1080, 1, 0, 0);
    probe("first", 0, 0, 0xff123456u);
    probe("middle", 960, 540, 0xff123456u);
    probe("last", 1919, 1079, 0xff123456u);
    end_case();
    begin_case("maximum-dpr2", "dpr2", 1024, 1024, 2, 0, 0);
    probe("first", 0, 0, 0xffff0000u);
    probe("middle", 1024, 1024, 0xff7f0080u);
    probe("last", 2047, 2047, 0xff0000ffu);
    end_case();
}
