#!/usr/bin/env python3
"""Native images on all targets with build helper programs absent from PATH."""
import argparse, os, platform, shutil, struct, subprocess, sys, tempfile
from pathlib import Path
ROOT=Path(__file__).resolve().parent.parent

def main():
    p=argparse.ArgumentParser(description=__doc__);p.add_argument('--compiler',type=Path,default=ROOT/'bitc');p.add_argument('--baseline-compiler',type=Path);a=p.parse_args();compiler=a.compiler.resolve()
    with tempfile.TemporaryDirectory(prefix='bit native build ') as tmp:
        work=Path(tmp);empty=work/'no tools';empty.mkdir();source=work/'source with spaces.bit'
        source.write_text('host { print("native image"); }\n');env=dict(os.environ,PATH=str(empty),BIT_LINKER='own',BIT_NO_UPDATE_CHECK='1')
        def run(*cmd):return subprocess.run([str(x) for x in cmd],cwd=work,env=env,capture_output=True,timeout=120)
        for osname,arch in [('macos','arm64'),('macos','x86_64'),('linux','x86_64'),('windows','x86_64')]:
            target=work/(osname+'-'+arch+('.exe' if osname=='windows' else ''))
            cmd=[compiler,'build',source,'--os',osname,'--arch',arch,'-o',target]
            r=run(*cmd);assert r.returncode==0,(cmd,r.stdout,r.stderr)
            data=target.read_bytes()
            if osname=='linux':assert data[:6]==b'\x7fELF\x02\x01'
            elif osname=='macos':assert data[:4]==b'\xcf\xfa\xed\xfe'
            else:
                assert data[:2]==b'MZ';pe=struct.unpack_from('<I',data,60)[0];assert data[pe:pe+6]==b'PE\0\0d\x86'
                # Relocation directory must describe actual mapped data, even without DIR64 fixups.
                rva,size=struct.unpack_from('<II',data,pe+24+112+5*8);assert rva and size>=8
            r=run(*cmd);assert r.returncode==0 and target.read_bytes()==data,'nondeterministic build'
            if a.baseline_compiler:
                baseline=work/('baseline-'+target.name)
                r=run(a.baseline_compiler.resolve(),*cmd[1:-1],baseline)
                assert r.returncode==0 and baseline.read_bytes()==data,('native encoder changed bytes',osname,arch,r.stdout,r.stderr)
            host={'Darwin':'macos','Linux':'linux','Windows':'windows'}[platform.system()]
            if osname==host and (arch==platform.machine() or osname!='macos' or platform.machine()=='arm64'):
                r=run(target);assert (r.returncode,r.stdout.replace(b'\r\n',b'\n'),r.stderr)==(0,b'native image\n',b''),(osname,arch,r)
            print('native build:',osname,arch,'deterministic, no external helpers')
        # The optional window/font modules must also assemble without an SDK or
        # helper programs in an installed user's PATH. No GUI is opened in CI.
        ui_compiler=Path(subprocess.run([sys.executable,str(ROOT/'tools'/'ui_compiler.py'),'--compiler',str(compiler)],capture_output=True,text=True,check=True).stdout.strip())
        gui=work/'native-ui.bit'
        gui.write_text('host { window w=ui_window("native UI",64,64); WindowFrame f=w >> poll; num h=ui_font_height("sans",18); do(w >> close); }\n')
        for osname,arch in [('macos','arm64'),('macos','x86_64'),('windows','x86_64')]:
            target=work/('ui-'+osname+'-'+arch+('.exe' if osname=='windows' else ''))
            command=[ui_compiler,'build',gui,'--os',osname,'--arch',arch,'-o',target]
            result=run(*command);assert result.returncode==0,(command,result.stdout,result.stderr)
            before=target.read_bytes();result=run(*command)
            assert result.returncode==0 and target.read_bytes()==before,('UI build changed bytes',osname,arch)
            print('native UI build:',osname,arch,'deterministic, no external helpers')
        # Exercise the opt-in system bridge too: a plain hello image cannot
        # detect an accidental helper dependency in this assembly path.
        system_source=work/'native system.bit'
        program='''fn check(bool ok) { if not ok { do(term >> fail("native system check")); } }
host {
    bytes data=random >> bytes(32), key=random >> bytes(32), iv=random >> bytes(16);
    string hx=data >> hex, b64=data >> b64;
    bytes from_hex=hx >> unhex, from_b64=b64 >> unb64;
    do(check((from_hex >> hex)==hx and (from_b64 >> hex)==hx));
    bytes cipher=data >> aes256_ctr(key,iv), plain=cipher >> aes256_ctr(key,iv);
    do(check((plain >> hex)==hx));
    bytes source="$CODE" >> unhex, code=mem >> jit(16);
    for i in 0:(source >> sz)-1 { if i>=0 and i<code >> sz { do(code >> set(i,source >> get(i,0))); } }
    do(code >> seal);do(check((code >> call)==42));
    do(check((os >> call("$PID"))==(term >> pid)));
    do(data >> free);do(key >> free);do(iv >> free);do(from_hex >> free);do(from_b64 >> free);
    do(cipher >> free);do(plain >> free);do(source >> free);do(code >> free);
    print("native system primitives");
}
'''
        for osname,arch in [('macos','arm64'),('macos','x86_64'),('linux','x86_64'),('windows','x86_64')]:
            machine_code='40058052c0035fd6' if arch=='arm64' else 'b82a000000c3'
            pid={'macos':'libSystem.B.dylib!getpid','linux':'libc.so.6!getpid','windows':'kernel32.dll!GetCurrentProcessId'}[osname]
            system_source.write_text(program.replace('$CODE',machine_code).replace('$PID',pid))
            target=work/('system-'+osname+'-'+arch+('.exe' if osname=='windows' else ''))
            command=[compiler,'build',system_source,'--os',osname,'--arch',arch,'-o',target]
            result=run(*command);assert result.returncode==0,(command,result.stdout,result.stderr)
            before=target.read_bytes();result=run(*command)
            assert result.returncode==0 and target.read_bytes()==before,('system build changed bytes',osname,arch)
            if osname==host and (arch==platform.machine() or osname!='macos' or platform.machine()=='arm64'):
                result=run(target)
                assert (result.returncode,result.stdout.replace(b'\r\n',b'\n'),result.stderr)==(0,b'native system primitives\n',b''),(osname,arch,result)
            print('native system build:',osname,arch,'deterministic, no external helpers')
        assert not list(work.glob('*.bitc.*')),'temporary output directories leaked'
if __name__=='__main__':main()
