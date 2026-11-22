#!/usr/bin/env python3
"""Execute the production Linux native build block with fault-injected tools.

No shared toolchain/source mutation. This exercises rejection/publication control,
not real native compilation, provenance verification, or GTK runtime conformance.
Requires Lean and the parent's CLI oleans (LEAN_PATH).
"""
import os
from pathlib import Path
import subprocess
import tempfile

REPO = Path(__file__).resolve().parents[3]
SOURCE = REPO / 'packages/lakeport-cli/src/LakeportCli/DesktopPackager.lean'
TASK = Path('/home/ubuntu/.cache/lakeport/tasks/pre-release-unfreeze/native-fallback')
LEAN = Path(os.environ.get('LEAN_BIN', '/home/ubuntu/shm-offload-20261110/lakeport-contract-toolchain-ubuntu/lean-4.35.0-linux/bin/lean'))


def main():
    TASK.mkdir(parents=True, exist_ok=True)
    source = SOURCE.read_text()
    for forbidden in ('renderBuiltInLinuxRunnerC', 'builtin_c11_runner', 'libgtk-3', 'LAKEPORT_STRICT'):
        assert forbidden not in source, forbidden
    linux = source.split('def packageLinux ', 1)[1].split('def packageWindows ', 1)[0]
    block = linux[linux.index('    let ep0 :='):linux.index('    -- Stage bundle.lpcss')]
    with tempfile.TemporaryDirectory(prefix='negative-', dir=TASK) as d:
        root = Path(d)
        tools = root / 'tools'
        tools.mkdir()
        compiler = tools / 'cc'
        compiler.write_text('''#!/usr/bin/env python3
import os, pathlib, sys
args = sys.argv[1:]
out = pathlib.Path(args[args.index('-o') + 1])
if out.name == os.environ.get('FAIL_OUTPUT'):
    out.write_text('partial linker/compiler output')
    print('injected failure: ' + out.name, file=sys.stderr)
    sys.exit(23)
out.write_text('injected successful output')
''')
        compiler.chmod(0o755)
        pkg = tools / 'pkg-config'
        pkg.write_text('#!/bin/sh\nif [ "$FAIL_PKG" = 1 ]; then echo missing-gtk4 >&2; exit 19; fi\n')
        pkg.chmod(0o755)
        # Keep all production branches intact; substitute only the compiler path.
        block = block.replace('"/usr/bin/cc"', '"' + str(compiler) + '"')
        harness = root / 'Probe.lean'
        harness.write_text('''import LakeportCli.Types
import Lean.Data.Json
open LakeportCli
namespace Toolchain
def repoDir : System.FilePath := "'''+str(root)+'''"
def hostDir := repoDir / "host"
def leanTcDir := repoDir / "lean"
def libLeanDir := leanTcDir / "lib/lean"
def copyFileVerified (src dst : System.FilePath) : IO Unit := do
  IO.FS.writeBinFile dst (← IO.FS.readBinFile src)
end Toolchain
def cStringEscape (s : String) := s
def runCmdChecked (cmd : String) (args : Array String) (_ : System.FilePath) : IO String := do
  let r ← IO.Process.output {cmd, args}
  if r.exitCode != 0 then throw <| IO.userError r.stderr
  pure r.stdout
structure Spec where
  hostEpoch : Array Nat := #[42,1,1]
  bundleId : String := "test"
  plugins : Array PluginConfig := #[]
  release : Bool := false
  outPath : System.FilePath
def main : IO Unit := do
  let root := Toolchain.repoDir
  let spec : Spec := {outPath := root / "published", plugins := if (← IO.getEnv "WITH_PLUGIN") == some "1" then #[{id := "probe", pkgRoot := root, linuxC := #["plugin.c"], linuxInitSymbols := #["register_probe"]}] else #[]}
  let workDir := root / "work"
  let objDir := workDir
  let tmpDir := workDir
  let rootInit := "initialize_Test"
  let slug := "test"
  let displayTitle := "Test"
  let closureArchive := root / "closure.a"
  let genObjs : Array String := #[]
'''+block+'''  IO.FS.writeFile (root / "receipt") "published"
''')
        host = root / 'packages/lakeport-desktop/linux/lakeport_linux_host.c'
        host.parent.mkdir(parents=True)
        (root / 'work').mkdir()
        (root / 'plugin.c').write_text('')
        base = dict(os.environ, TMPDIR=str(root), PATH=str(tools)+':'+os.environ['PATH'])
        base.setdefault('LEAN_PATH', '/home/ubuntu/.cache/lakeport/tasks/pre-release-unfreeze/cli-build/olean')
        cases = [('source', False, '', True), ('pkg', False, '', False), ('pkg-plugin', True, '', False),
                 ('shim', False, 'lp2_shim_nopie.o', False), ('host', False, 'host_0.o', False),
                 ('link-zero-plugins', False, 'lakeport-native', False),
                 ('plugin', True, 'plugin_0.o', False), ('autolink', True, 'lakeport_plugin_autolink.o', False),
                 ('link-plugin', True, 'lakeport-native', False), ('success', False, '', False)]
        for name, plugin, fail, missing_source in cases:
            if host.exists(): host.unlink()
            if not missing_source: host.write_text('')
            for artifact in ('published', 'receipt'):
                (root / artifact).unlink(missing_ok=True)
            env = dict(base, WITH_PLUGIN=str(int(plugin)), FAIL_OUTPUT=fail, FAIL_PKG=str(int(name.startswith('pkg'))))
            result = subprocess.run([str(LEAN), '--run', str(harness)], env=env, capture_output=True, text=True)
            success = name == 'success'
            assert (result.returncode == 0) == success, (name, result.stdout, result.stderr)
            for artifact in ('published', 'receipt'):
                assert (root / artifact).exists() == success, (name, artifact)
            if not success:
                assert 'Linux native host build failed' in result.stdout + result.stderr, (name, result.stdout, result.stderr)
            print('PASS', name)


if __name__ == '__main__':
    main()
