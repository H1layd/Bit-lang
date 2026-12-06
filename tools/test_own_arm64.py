#!/usr/bin/env python3
from pathlib import Path
import re,struct,subprocess
import argparse
from compiler_assembly import emit
parser=argparse.ArgumentParser(description="Compare emitted ARM64 encodings with LLVM's integrated assembler")
parser.add_argument('--compiler',type=Path,default=Path(__file__).resolve().parent.parent/'bitc')
parser.add_argument('--assembly',type=Path,nargs='+')
args=parser.parse_args()
root=Path(__file__).resolve().parent.parent
(root/'build').mkdir(exist_ok=True)
r=subprocess.run([str(args.compiler.resolve()),'build',str(root/'tools/own_arm64_probe.bit'),'-o',str(root/'build/own-arm64-probe')],capture_output=True,text=True)
assert r.returncode==0,r.stdout+r.stderr
cmds={}
assemblies=args.assembly or [emit(args.compiler, 'macos', 'arm64', root/'build/bootstrap-asm/bitc_arm64.s')]
for f in assemblies:
 for x in f.read_text().splitlines():
  x=x.strip().split('//')[0].split(';')[0].strip();x=re.sub(r'^[\w.]+:\s*','',x)
  if not re.match(r'^[a-z][a-z0-9.]*\s|^ret$',x):continue
  x=re.sub(r'\s+',' ',x);op=x.split()[0];ours=x;oracle=x
  if op in ['b','bl'] or op.startswith('b.'):
   ours=op+' #0';oracle=op+' .'
  elif op in ['cbz','cbnz','tbz','tbnz']:
   ours=x.rsplit(',',1)[0]+', #0';oracle=x.rsplit(',',1)[0]+', .'
  elif op in ['adr','adrp']:
   ours=x.split(',',1)[0]+', #0';oracle=x.split(',',1)[0]+(', _target@PAGE' if op=='adrp' else ', .')
  else:
   ours=re.sub(r'[\w.$]+@(?:GOT)?PAGEOFF', '#0',x);oracle=ours
  cmds[ours]=oracle
for cmd in ['fmin d0, d0, d1','fmax d0, d0, d1','fmin s3, s4, s5','fmax s3, s4, s5','rev x0, x0','rev w2, w3','rev32 x5, x6','rev16 x8, x9','fcvt s0, d0','fcvt d0, s0']:
 cmds[cmd]=cmd
for cmd in ['ldrsb w10, [x19, x9]','ldrsb x0, [x1, #3]','ldrsb w2, [x3, #-1]', 'sturb w12, [x9, #-1]','ldurb w0, [x1, #255]','sturh w2, [x3, #-255]','ldurh w4, [sp, #254]','mov.16b v0, v31','sshll.2d v31, v3, #0','bfi x3, x4, #20, #31',
            'bfxil w3, w5, #3, #20','ubfx x7, x9, #30, #12','ubfiz w4, w6, #7, #11',
            'ror w3, w4, #7','ror x3, x4, #13','extr x5, x4, x5, #1','extr w1, w2, w3, #9','sbfx x7, x7, #0, #1','sbfx w2, w3, #4, #9','umaddl x6, w7, w20, x6','smaddl x1, w2, w3, x4',
            'smull x4, w5, w6','umull x9, w10, w11','ldpsw x3, x4, [sp, #-256]',
            'ldpsw x3, x4, [sp, #252]!','ldpsw x3, x4, [sp], #4',
            'fcsel s3, s4, s5, le','fcsel d3, d4, d5, gt','fmov d31, #1.0','fmov s7, #-0.125',
            'scvtf d1, d2','ucvtf s3, s4']:
 cmds[cmd]=cmd
pairs=sorted(cmds.items());(root/'build/arm-commands.txt').write_text('\n'.join(x for x,_ in pairs)+'\n')
(root/'build/arm-reference.s').write_text('.text\n'+ '\n'.join(x for _,x in pairs)+'\n')
r=subprocess.run(['clang','-target','arm64-apple-macos13','-c',root/'build/arm-reference.s','-o',root/'build/arm-reference.o'],capture_output=True,text=True)
assert r.returncode==0,r.stderr[:3000]
b=(root/'build/arm-reference.o').read_bytes();at=32;text=None
for _ in range(struct.unpack_from('<I',b,16)[0]):
 kind,size=struct.unpack_from('<II',b,at)
 if kind==25:
  for i in range(struct.unpack_from('<I',b,at+64)[0]):
   p=at+72+i*80
   if b[p:p+16].rstrip(b'\0')==b'__text':
    n,off=struct.unpack_from('<QI',b,p+40);text=b[off:off+n]
 at+=size
assert len(text)==4*len(pairs),(len(text),len(pairs))
r=subprocess.run([root/'build/own-arm64-probe','--file',root/'build/arm-commands.txt'],capture_output=True,text=True)
lines=r.stdout.splitlines();bad=[]
for i,(cmd,oracle) in enumerate(pairs):
 if i>=len(lines):break
 if lines[i].startswith('ERROR:'):bad.append(lines[i]);break
 ours=int(lines[i],16);ref=struct.unpack_from('<I',text,i*4)[0]
 if ours!=ref:bad.append(f'{cmd}: own {ours:08x}, LLVM {ref:08x}')
print('commands',len(pairs),'outputs',len(lines),'return',r.returncode,'differences',len(bad))
print('\n'.join(bad[:30]));(root/'build/arm-comparison.txt').write_text('\n'.join(bad))
assert r.returncode==0 and len(lines)==len(pairs) and not bad
invalid=['mov.16b x0, x1','sshll.2d v0, v1, #1','bfi x0, x1, #63, #2','ubfx w0, w1, #0, #0','smull w0, w1, w2','ldpsw w0, w1, [sp]','fcsel x0, x1, x2, eq','fmov d0, #0.0','unknown x0, x1','add x0, x0, #4097','ldp x0, x1, [sp, #1]', 'lsl x0, x0, #64','orr x0, x0, #0','b #3','cbz x0, #3','tbz x0, #64, #0','br w0','fcmp d0, #1.0','fmov x0, x1']
for cmd in invalid:
 result=subprocess.run([root/'build/own-arm64-probe',cmd],capture_output=True,text=True)
 assert result.returncode!=0,(cmd,result.stdout)
print(str(len(invalid))+' invalid ARM64 forms rejected')
