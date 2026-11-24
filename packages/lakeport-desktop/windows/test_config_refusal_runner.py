"""Controller fixtures only: synthetic executables, no Windows/SSH/native run."""
import copy
import importlib.util
import json
import re
import shlex
from pathlib import Path
import signal
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import Mock, patch

sys.path.insert(0, str(Path(__file__).resolve().parent))
from host_source_pins import required_source_paths, source_pins, WINDOWS_FILES, WINDOWS_HOST_FILES, LINUX_C_FILES
spec=importlib.util.spec_from_file_location('refusal_runner',Path(__file__).with_name('run_windows_config_refusals.py'))
runner=importlib.util.module_from_spec(spec);spec.loader.exec_module(runner)


class ConfigRefusalRunnerTests(unittest.TestCase):
    def setUp(self):
        self.temp=tempfile.TemporaryDirectory(prefix='windows-refusal-fixture-', dir='/home/ubuntu/.cache/lakeport/tasks');self.root=Path(self.temp.name)
        self.base=self.root/'builds';self.remote=self.base/'chat-owned';self.package=self.remote/'dist/windows'
        self.package.mkdir(parents=True)
        self.metadata=self.package/'lakeport-app.json';self.metadata.write_text('{"fixture":"original"}')
        self.exe=self.package/'lakeport-chat.exe'
        self.write_exe()
        self.repo=self.root/'repo';pins={}
        for name in ['lakeport-desktop/linux/fixture.h', 'lakeport-host/native/fixture.h',
                     'lakeport-host/native/fixture.c', 'lakeport-host/native/dev/fixture.h',
                     'lakeport-host/native/dev/fixture.c', 'lakeport-desktop/windows/runtime/crt-min/string.h']:
            p=self.repo/'packages'/name;p.parent.mkdir(parents=True,exist_ok=True);p.write_text('// synthetic source, never compiled\n')
        for p in required_source_paths(self.repo):
            p.parent.mkdir(parents=True,exist_ok=True);p.write_text('// synthetic source, never compiled\n');pins[str(p)]=runner.digest(p)
        self.receipt={'schema':'lakeport.windows-desktop-receipt/1','builder':'packages/lakeport-desktop/windows/build_windows_app.sh',
                      'app_name':'lakeport-chat','host_mode':'lakeport_windows_host_d2d','remote_host':'windows-dev','dev_module_enabled':False,'mode':'debug',
                      'remote_dir':str(self.remote),'out_path':str(self.exe),'executable_sha256':runner.digest(self.exe),
                      'outputs':{'lakeport_app_json_sha256':runner.digest(self.metadata)},'inputs':{'host_source_pins':pins}}

    def tearDown(self): self.temp.cleanup()

    def write_exe(self, mode='correct'):
        # A Python process double exercises controller branches, never a PE app.
        self.exe.write_text('''#!/usr/bin/env python3
import sys,time
from pathlib import Path
mode='''+repr(mode)+'''
if '--screenshot' in sys.argv and 'valid.png' in sys.argv and mode!='all-refuse':
 Path('valid.png').write_bytes(b'\\x89PNG\\r\\n\\x1a\\nfixture')
 raise SystemExit(0)
if mode=='hang': time.sleep(10)
if mode=='wrong-exit': raise SystemExit(0)
if mode=='unexpected-image': Path('unused.png').write_bytes(b'unexpected')
print('fatal: fixture refusal',file=sys.stderr)
raise SystemExit(2)
''');self.exe.chmod(0o700)

    def output(self):
        return '\n'.join(['BASELINE_PNG_SHA256 '+'a'*64,'PASS baseline_png',
                          *['PASS case='+name+' rc=2' for name in runner.CASE_IDS],
                          'PASS_ALL_WINDOWS_CONFIG_REFUSALS count=15'])+'\n'

    def test_receipt_checks_current_source_local_exe_and_remote_scope(self):
        self.assertEqual(runner.validate_receipt(self.receipt,str(self.base),self.repo),(str(self.base),str(self.remote)))
        for key,value in [('schema','unknown'),('remote_host','other-host'),('dev_module_enabled',True),('mode','unknown'),
                          ('executable_sha256','0'*64),('remote_dir',str(self.base/'..'/'elsewhere')),('remote_dir','/')]:
            bad=copy.deepcopy(self.receipt);bad[key]=value
            with self.subTest(key=key),self.assertRaises(ValueError):runner.validate_receipt(bad,str(self.base),self.repo)
        source=next(iter(self.receipt['inputs']['host_source_pins']));Path(source).write_text('// changed\n')
        with self.assertRaisesRegex(ValueError,'source mismatch'):runner.validate_receipt(self.receipt,str(self.base),self.repo)

    def test_complete_positive_and_all_cases_are_required(self):
        good=self.output();self.assertTrue(runner.completed(0,good))
        for bad in [good.replace('PASS baseline_png\n',''),good.replace('PASS case=unknown rc=2\n',''),
                    good+'PASS case=unknown rc=2\n',good.replace('BASELINE_PNG_SHA256 '+'a'*64,'BASELINE_PNG_SHA256 bad'),
                    good+'PASS_ALL_WINDOWS_CONFIG_REFUSALS count=15\n']:
            self.assertFalse(runner.completed(0,bad))
        self.assertFalse(runner.completed(124,good))

    def test_source_coverage_omission_alias_and_added_staged_header_refuse(self):
        missing=copy.deepcopy(self.receipt)
        name=str(self.repo/'packages/lakeport-desktop/windows/render_d2d.cpp')
        missing['inputs']['host_source_pins'].pop(name)
        with self.assertRaisesRegex(ValueError,'resident source pins missing'):
            runner.validate_receipt(missing,str(self.base),self.repo)
        alias=copy.deepcopy(self.receipt)
        alias['inputs']['host_source_pins']['/other/checkout/packages/lakeport-desktop/windows/render_d2d.cpp']=self.receipt['inputs']['host_source_pins'][name]
        with self.assertRaisesRegex(ValueError,'duplicate mapped'):
            runner.validate_receipt(alias,str(self.base),self.repo)
        (self.repo/'packages/lakeport-desktop/linux/new-staged-header.h').write_text('// newly staged input\n')
        with self.assertRaisesRegex(ValueError,'resident source pins missing'):
            runner.validate_receipt(self.receipt,str(self.base),self.repo)

    def test_producer_requires_same_coverage_before_receipt_publication(self):
        stage=self.root/'stage'
        for p in required_source_paths(self.repo):
            rel=p.relative_to(self.repo/'packages')
            if str(rel).startswith('lakeport-desktop/windows/runtime/'):
                rel=Path('runtime')/p.relative_to(self.repo/'packages/lakeport-desktop/windows/runtime')
            dest=stage/rel;dest.parent.mkdir(parents=True,exist_ok=True);dest.write_bytes(p.read_bytes())
        windows=self.repo/'packages/lakeport-desktop/windows'
        pins=source_pins(stage,self.repo,windows)
        self.assertEqual(set(pins),{str(p.resolve()) for p in required_source_paths(self.repo)})
        (stage/'lakeport-desktop/windows/render_d2d.cpp').unlink()
        with self.assertRaisesRegex(ValueError,'resident source pins missing'):
            source_pins(stage,self.repo,windows)

    def test_required_fixed_source_contract_matches_production_staging_lists(self):
        source=Path(__file__).with_name('build_windows_app.sh').read_text()
        groups=[shlex.split(group.replace('\\\n',' ')) for group in re.findall(r'for f in (.*?); do',source,re.S)]
        for expected in [WINDOWS_FILES, WINDOWS_HOST_FILES, LINUX_C_FILES]:
            self.assertIn(list(expected),groups)

    def run_script_fixture(self, mode='correct'):
        self.write_exe(mode);self.receipt['executable_sha256']=runner.digest(self.exe)
        script=runner.make_script(self.receipt,str(self.base),str(self.remote))
        # Controller tests replace host-memory admission and shorten only their
        # synthetic hanging-child deadline. This is not a resource/native pass.
        script=script.replace('if ($2 < 5242880)','if ($2 < 0)')
        if mode=='hang':script=script.replace('--kill-after=5s 5s','--kill-after=1s 0.2s')
        syntax=subprocess.run(['bash','-n'],input=script,text=True,capture_output=True);self.assertEqual(syntax.returncode,0,syntax.stderr)
        before=self.metadata.read_bytes()
        result=subprocess.run(['bash','-c',script],stdin=subprocess.DEVNULL,stdout=subprocess.PIPE,stderr=subprocess.STDOUT,text=True,timeout=10)
        self.assertEqual(self.metadata.read_bytes(),before)
        self.assertEqual(list(self.remote.glob('.config-refusals.*')),[])
        self.assertFalse((self.package/'valid.png').exists())
        return result

    def test_owned_copy_success_keeps_source_package_unchanged(self):
        result=self.run_script_fixture();self.assertEqual(result.returncode,0,result.stdout)
        self.assertTrue(runner.completed(result.returncode,result.stdout))

    def test_always_refusing_wrong_exit_hang_and_late_image_do_not_pass(self):
        for mode in ['all-refuse','wrong-exit','hang','unexpected-image']:
            with self.subTest(mode=mode):
                result=self.run_script_fixture(mode);self.assertFalse(runner.completed(result.returncode,result.stdout))

    def test_transport_has_null_stdin_deadlines_and_kills_only_owned_group(self):
        child=Mock(pid=12345);child.wait.side_effect=[subprocess.TimeoutExpired('ssh',1),subprocess.TimeoutExpired('ssh',1),0]
        with patch.object(runner.subprocess,'Popen',return_value=child) as launch,patch.object(runner.os,'killpg') as kill:
            self.assertEqual(runner.run_ssh('echo fixture',self.root/'transport.log'),124)
        args,kw=launch.call_args
        self.assertIn('-n',args[0]);self.assertTrue(kw['start_new_session']);self.assertEqual(kw['stdin'],subprocess.DEVNULL)
        self.assertTrue(args[0][-1].startswith('timeout --kill-after=5s 210s bash -c '))
        self.assertEqual(kill.call_args_list,[unittest.mock.call(12345,signal.SIGTERM),unittest.mock.call(12345,signal.SIGKILL)])

    def test_invalid_receipt_or_output_never_reaches_ssh(self):
        receipt_path=self.root/'receipt.json';receipt_path.write_text(json.dumps(self.receipt))
        existing=self.root/'existing';existing.mkdir()
        with patch.object(runner,'TASK_ROOT',self.root),patch.object(runner,'run_ssh') as ssh:
            for output in [existing,self.root/'escape'/'new']:
                if output!=existing:output.parent.symlink_to('/dev/shm')
                with self.assertRaises(ValueError):runner.main([str(receipt_path),str(output),'--remote-base',str(self.base),'--source-root',str(self.repo)])
            ssh.assert_not_called()


if __name__=='__main__':unittest.main()
