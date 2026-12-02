/* Compiler CLI support. Saved assembly is used by bitc, never a C compiler. */
#ifdef _WIN32
#define BITABI __attribute__((sysv_abi))
#else
#define BITABI
#endif
extern void *malloc(__SIZE_TYPE__);
extern void free(void *);
#ifdef _WIN32
__declspec(dllimport) unsigned long GetModuleFileNameW(void*,unsigned short*,unsigned long);
__declspec(dllimport) int WideCharToMultiByte(unsigned,int,const unsigned short*,int,char*,int,void*,void*);
__declspec(dllimport) int MultiByteToWideChar(unsigned,int,const char*,int,unsigned short*,int);
__declspec(dllimport) int CreateProcessW(void*,unsigned short*,void*,void*,int,unsigned long,void*,void*,void*,void*);
__declspec(dllimport) int CloseHandle(void*);
extern int _isatty(int),_write(int,const void*,unsigned),_open(const char*,int,...),_close(int),_unlink(const char*);
#define OPEN(p) _open(p,0x0501,0600)
#define CLOSE _close
#define UNLINK _unlink
#else
extern int isatty(int),open(const char*,int,...),close(int),unlink(const char*);
extern long write(int,const void*,unsigned long),readlink(const char*,char*,unsigned long);
extern int fork(void),setsid(void),dup2(int,int),execv(const char*,char *const*),waitpid(int,int*,int);
extern void _exit(int);
#ifdef __APPLE__
extern int _NSGetExecutablePath(char*,unsigned*);
#define OPEN(p) open(p,0x0a01,0600)
#else
#define OPEN(p) open(p,0x00c1,0600)
#endif
#define CLOSE close
#define UNLINK unlink
#endif
long long BITABI bit_cli_tty(void) {
#ifdef _WIN32
 return _isatty(1)!=0;
#else
 return isatty(1)!=0;
#endif
}
void BITABI bit_cli_notice(const char *s) {
 unsigned n=0;while(s[n])n++;
#ifdef _WIN32
 _write(2,s,n);
#else
 write(2,s,n);
#endif
}
char *BITABI bit_cli_self(void) {
 char *s=malloc(65536); if(!s)return 0; s[0]=0;
#ifdef _WIN32
 unsigned short *w=malloc(65536); if(!w){free(s);return 0;}
 unsigned long n=GetModuleFileNameW(0,w,32768);
 if(!n||n>=32768||!WideCharToMultiByte(65001,0,w,-1,s,65536,0,0))s[0]=0;
 free(w);
#elif defined(__APPLE__)
 unsigned n=65536;if(_NSGetExecutablePath(s,&n))s[0]=0;
#else
 long n=readlink("/proc/self/exe",s,65535);if(n<0)s[0]=0;else s[n]=0;
#endif
 return s;
}
long long BITABI bit_cli_background(const char *self,const char *marker) {
 int fd=OPEN(marker); if(fd<0)return -1;CLOSE(fd);
#ifdef _WIN32
 unsigned short *cmd=malloc(131072); if(!cmd){UNLINK(marker);return -1;}
 char *line=malloc(65536); if(!line){free(cmd);UNLINK(marker);return -1;}
 unsigned i=0,j=0;line[i++]='"';while(self[j]&&i<30000)line[i++]=self[j++];line[i++]='"';
 const char *flag=" --internal-update-check \"";j=0;while(flag[j])line[i++]=flag[j++];
 j=0;while(marker[j]&&i<65000)line[i++]=marker[j++];line[i++]='"';line[i]=0;
 unsigned long long startup[13]={0},process[3]={0};startup[0]=104;
 int ok=MultiByteToWideChar(65001,0,line,-1,cmd,65536)&&CreateProcessW(0,cmd,0,0,0,0x08000000,0,0,startup,process);
 if(ok){CloseHandle((void*)process[0]);CloseHandle((void*)process[1]);}else UNLINK(marker);
 free(line);free(cmd);return ok?0:-1;
#else
 int pid=fork();if(pid<0){UNLINK(marker);return -1;}
 if(pid==0){if(setsid()<0)_exit(1);int child=fork();if(child<0){UNLINK(marker);_exit(1);}if(child>0)_exit(0);
 int sink=open("/dev/null",2);if(sink<0)_exit(1);dup2(sink,0);dup2(sink,1);dup2(sink,2);if(sink>2)close(sink);
 char *const argv[]={(char*)self,"--internal-update-check",(char*)marker,0};execv(self,argv);UNLINK(marker);_exit(127);}
 int status=0;waitpid(pid,&status,0);
 return 0;
#endif
}
