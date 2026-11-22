"""Extract actual host admission segments; avoid an independent hand-written control-flow copy."""
import pathlib, sys
root, output = map(pathlib.Path, sys.argv[1:])
parts=[]
for platform, path in [('linux','linux/lakeport_linux_host.c'),('windows','windows/lakeport_windows_host.cpp')]:
    text=(root/'packages/lakeport-desktop'/path).read_text()
    split=text.index('        LpLpstSplit split;')
    start=text.rfind('        char err[256]',0,split)
    apply=text.index('lp_mirror_apply_lpst(&app->mirror,&patch)',split)
    end=text.index('lp_lpst_patch_free(&patch);',apply)+len('lp_lpst_patch_free(&patch);')
    segment=text[start:end]
    assert segment.count('lp_lpst_decode_patch(')==1
    assert segment.index('lp_lpst_decode_patch(')<segment.index('lp_snapshot_decode(')<segment.index('app->epoch =')<segment.index('lp_mirror_apply_op(')
    parts.append(f'static bool admit_{platform}(TestHost *app,uint8_t *pub_copy,size_t pub_len,uint8_t *held_copy,size_t held_len) {{\n'+segment+'\n lp_reply2_free(&reply);free(pub_copy);return true;\n}\n')
output.write_text(''.join(parts))
