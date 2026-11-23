extern void lakeport_external_ctor_effect(void);
int lakeport_ctor_marker = 0;
__attribute__((constructor)) static void lakeport_ctor_fixture(void) {
    lakeport_ctor_marker = 1;
    lakeport_external_ctor_effect();
}
